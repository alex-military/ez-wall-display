#!/usr/bin/env python3
"""MQTT Telemetry & Remote Power Daemon with Home Assistant Auto-Discovery."""

import glob
import json
import os
import platform
import re
import signal
import subprocess
import sys
import threading
import time

import paho.mqtt.client as mqtt
import psutil

CONFIG_FILE = "/etc/ez-wall-display/config.env"
POWER_HELPER = "/usr/local/bin/ez-wall-power"
SW_VERSION = "1.0.0"
PUBLISH_INTERVAL = 10.0

stop_event = threading.Event()


def load_config(path):
    cfg = {}
    if not os.path.isfile(path):
        return cfg
    with open(path, "r", encoding="utf-8") as f:
        for raw in f:
            line = raw.strip()
            if not line or line.startswith("#") or "=" not in line:
                continue
            key, val = line.split("=", 1)
            key = key.strip()
            val = val.strip()
            if len(val) >= 2 and val[0] == val[-1] and val[0] in ("'", '"'):
                quote = val[0]
                val = val[1:-1]
                if quote == '"':
                    val = val.replace('\\"', '"').replace("\\\\", "\\")
                else:
                    val = val.replace("'\\''", "'")
            cfg[key] = val
    return cfg


def sanitize_slug(value):
    slug = re.sub(r"[^a-z0-9_]+", "_", value.strip().lower()).strip("_")
    return slug or "wall_display"


def detect_board_model():
    for path in ("/proc/device-tree/model", "/sys/firmware/devicetree/base/model"):
        if os.path.isfile(path):
            try:
                with open(path, "r", encoding="utf-8", errors="ignore") as f:
                    model = f.read().replace("\x00", "").strip()
                    if model:
                        return model
            except OSError:
                pass
    return f"Linux ({platform.machine()})"


def read_cpu_temperature():
    # Prefer well-known CPU/SoC thermal zones first
    preferred_types = ("cpu-thermal", "cpu_thermal", "soc-thermal", "soc_thermal", "x86_pkg_temp", "coretemp")
    zones = sorted(glob.glob("/sys/class/thermal/thermal_zone*"))
    fallback_temp = None

    for zone in zones:
        temp_path = os.path.join(zone, "temp")
        type_path = os.path.join(zone, "type")
        if not os.path.isfile(temp_path):
            continue
        try:
            with open(temp_path, "r", encoding="utf-8") as f:
                raw_val = float(f.read().strip())
            temp_c = round(raw_val / 1000.0 if raw_val > 1000 else raw_val, 1)
            ztype = ""
            if os.path.isfile(type_path):
                with open(type_path, "r", encoding="utf-8") as f:
                    ztype = f.read().strip().lower()
            if any(p in ztype for p in preferred_types):
                return temp_c
            if fallback_temp is None:
                fallback_temp = temp_c
        except (OSError, ValueError):
            continue

    if fallback_temp is not None:
        return fallback_temp

    try:
        temps = psutil.sensors_temperatures()
        if temps:
            for key in ("coretemp", "k10temp", "cpu_thermal", "soc_thermal"):
                if key in temps and temps[key]:
                    return round(temps[key][0].current, 1)
            first_group = next(iter(temps.values()))
            if first_group:
                return round(first_group[0].current, 1)
    except Exception:
        pass
    return None


def create_mqtt_client(client_id):
    if hasattr(mqtt, "CallbackAPIVersion"):
        return mqtt.Client(callback_api_version=mqtt.CallbackAPIVersion.VERSION2, client_id=client_id)
    return mqtt.Client(client_id=client_id)


class MqttMonitor:
    def __init__(self, cfg):
        self.host = cfg.get("MQTT_HOST", "").strip()
        try:
            self.port = int(cfg.get("MQTT_PORT", "1883"))
        except ValueError:
            self.port = 1883
        self.username = cfg.get("MQTT_USER", "")
        self.password = cfg.get("MQTT_PASS", "")
        self.discovery_prefix = cfg.get("MQTT_DISCOVERY_PREFIX", "homeassistant").strip("/") or "homeassistant"
        self.device_name = cfg.get("DEVICE_NAME", "").strip() or "Wall Display"
        self.slug = sanitize_slug(cfg.get("DEVICE_SLUG", "") or self.device_name)
        self.model = detect_board_model()
        self.has_temp = read_cpu_temperature() is not None

        self.base_topic = f"ez-wall-display/{self.slug}"
        self.state_topic = f"{self.base_topic}/state"
        self.status_topic = f"{self.base_topic}/status"
        self.cmd_topic = f"{self.base_topic}/command"
        self.ha_birth_topic = f"{self.discovery_prefix}/status"

        self.device_info = {
            "identifiers": [f"ez_wall_display_{self.slug}"],
            "name": self.device_name,
            "manufacturer": "ez-wall-display",
            "model": self.model,
            "sw_version": SW_VERSION,
        }

        self.client = create_mqtt_client(f"ez_wall_display_{self.slug}")
        if self.username:
            self.client.username_pw_set(self.username, self.password)
        self.client.will_set(self.status_topic, payload="offline", qos=1, retain=True)
        self.client.reconnect_delay_set(min_delay=2, max_delay=60)
        self.client.on_connect = self.on_connect
        self.client.on_message = self.on_message
        self.client.on_disconnect = self.on_disconnect

    def publish_discovery(self):
        sensors = [
            {
                "id": "cpu",
                "name": "CPU Usage",
                "unit": "%",
                "icon": "mdi:cpu-64-bit",
                "state_class": "measurement",
                "template": "{{ value_json.cpu }}",
            },
            {
                "id": "ram",
                "name": "RAM Usage",
                "unit": "%",
                "icon": "mdi:memory",
                "state_class": "measurement",
                "template": "{{ value_json.ram }}",
            },
            {
                "id": "disk",
                "name": "Disk Usage",
                "unit": "%",
                "icon": "mdi:harddisk",
                "state_class": "measurement",
                "template": "{{ value_json.disk }}",
            },
            {
                "id": "uptime",
                "name": "Uptime",
                "unit": "min",
                "device_class": "duration",
                "state_class": "total_increasing",
                "icon": "mdi:clock-outline",
                "template": "{{ value_json.uptime }}",
            },
        ]
        if self.has_temp:
            sensors.append(
                {
                    "id": "temp",
                    "name": "CPU Temperature",
                    "unit": "°C",
                    "device_class": "temperature",
                    "state_class": "measurement",
                    "icon": "mdi:thermometer",
                    "template": "{{ value_json.temp }}",
                }
            )

        for s in sensors:
            unique_id = f"ez_wall_display_{self.slug}_{s['id']}"
            topic = f"{self.discovery_prefix}/sensor/{unique_id}/config"
            payload = {
                "name": s["name"],
                "unique_id": unique_id,
                "state_topic": self.state_topic,
                "availability_topic": self.status_topic,
                "value_template": s["template"],
                "unit_of_measurement": s["unit"],
                "icon": s["icon"],
                "state_class": s["state_class"],
                "device": self.device_info,
            }
            if "device_class" in s:
                payload["device_class"] = s["device_class"]
            self.client.publish(topic, json.dumps(payload), qos=1, retain=True)

        buttons = [
            {
                "id": "reboot",
                "name": "Reboot Display",
                "payload_press": "reboot",
                "device_class": "restart",
                "icon": "mdi:restart",
            },
            {
                "id": "shutdown",
                "name": "Shutdown Display",
                "payload_press": "shutdown",
                "icon": "mdi:power",
            },
        ]
        for b in buttons:
            unique_id = f"ez_wall_display_{self.slug}_{b['id']}"
            topic = f"{self.discovery_prefix}/button/{unique_id}/config"
            payload = {
                "name": b["name"],
                "unique_id": unique_id,
                "command_topic": self.cmd_topic,
                "availability_topic": self.status_topic,
                "payload_press": b["payload_press"],
                "entity_category": "config",
                "icon": b["icon"],
                "device": self.device_info,
            }
            if "device_class" in b:
                payload["device_class"] = b["device_class"]
            self.client.publish(topic, json.dumps(payload), qos=1, retain=True)

        print(f"[{time.strftime('%X')}] Published Home Assistant MQTT Auto-Discovery for '{self.device_name}'", flush=True)

    def publish_state(self):
        payload = {
            "cpu": round(psutil.cpu_percent(interval=None), 1),
            "ram": round(psutil.virtual_memory().percent, 1),
            "disk": round(psutil.disk_usage("/").percent, 1),
            "uptime": int((time.time() - psutil.boot_time()) // 60),
        }
        temp = read_cpu_temperature()
        if temp is not None:
            payload["temp"] = temp
            if not self.has_temp:
                self.has_temp = True
                self.publish_discovery()
        self.client.publish(self.state_topic, json.dumps(payload), qos=0, retain=False)

    def on_connect(self, client, _userdata, _flags, reason_code, _properties=None):
        code = int(reason_code) if hasattr(reason_code, "__int__") else getattr(reason_code, "value", reason_code)
        if code == 0:
            print(f"[{time.strftime('%X')}] Connected to MQTT broker {self.host}:{self.port}", flush=True)
            client.subscribe(self.cmd_topic, qos=1)
            client.subscribe(self.ha_birth_topic, qos=0)
            client.publish(self.status_topic, payload="online", qos=1, retain=True)
            self.publish_discovery()
            self.publish_state()
        else:
            print(f"[{time.strftime('%X')}] MQTT connection failed (code={reason_code})", flush=True)

    def on_disconnect(self, _client, _userdata, _disconnect_flags=None, reason_code=None, _properties=None):
        if not stop_event.is_set():
            print(f"[{time.strftime('%X')}] Disconnected from MQTT broker (reason={reason_code}), reconnecting...", flush=True)

    def on_message(self, _client, _userdata, msg):
        payload = msg.payload.decode("utf-8", errors="ignore").strip().lower()
        if msg.topic == self.ha_birth_topic:
            if payload == "online":
                print(f"[{time.strftime('%X')}] Home Assistant online detected; republishing discovery...", flush=True)
                self.publish_discovery()
                self.publish_state()
            return

        if msg.topic == self.cmd_topic:
            if payload in ("reboot", "shutdown"):
                print(f"[{time.strftime('%X')}] Received remote command: {payload}", flush=True)
                subprocess.run(["sudo", POWER_HELPER, payload], check=False)
            else:
                print(f"[{time.strftime('%X')}] Ignoring unknown command: {payload}", flush=True)

    def run(self):
        if not self.host:
            print("MQTT_HOST not configured. Run 'sudo ez-wall-reconfigure' to enable MQTT monitoring.", flush=True)
            while not stop_event.is_set():
                stop_event.wait(30.0)
            return

        psutil.cpu_percent(interval=None)  # prime CPU measurement
        while not stop_event.is_set():
            try:
                self.client.connect(self.host, self.port, keepalive=60)
                break
            except Exception as exc:
                print(f"[{time.strftime('%X')}] Could not connect to MQTT broker ({exc}), retrying in 10s...", flush=True)
                stop_event.wait(10.0)

        if stop_event.is_set():
            return

        self.client.loop_start()
        try:
            while not stop_event.is_set():
                stop_event.wait(PUBLISH_INTERVAL)
                if stop_event.is_set():
                    break
                if self.client.is_connected():
                    self.publish_state()
        finally:
            try:
                self.client.publish(self.status_topic, payload="offline", qos=1, retain=True)
                time.sleep(0.2)
            except Exception:
                pass
            self.client.loop_stop()
            self.client.disconnect()


def handle_signal(signum, _frame):
    print(f"[{time.strftime('%X')}] Signal {signum} received, shutting down...", flush=True)
    stop_event.set()


def main():
    signal.signal(signal.SIGTERM, handle_signal)
    signal.signal(signal.SIGINT, handle_signal)
    cfg = load_config(CONFIG_FILE)
    MqttMonitor(cfg).run()


if __name__ == "__main__":
    main()
