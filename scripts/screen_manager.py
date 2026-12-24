#!/usr/bin/env python3
"""Universal Touch-to-Wake and Auto-Off Screen Manager for ez-wall-display."""

import errno
import glob
import json
import os
import select
import signal
import struct
import sys
import threading
import time
import urllib.error
import urllib.request

CONFIG_FILE = "/etc/ez-wall-display/config.env"
BITS_PER_LONG = struct.calcsize("P") * 8
EV_KEY = 0x01
EV_REL = 0x02
EV_ABS = 0x03
BTN_LEFT = 0x110
BTN_TOUCH = 0x14A
RESCAN_INTERVAL = 5.0
HA_POLL_INTERVAL = 2.0
WAKE_GRACE_SECONDS = 3.5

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


def read_text(path):
    try:
        with open(path, "r", encoding="utf-8") as f:
            return f.read().strip()
    except OSError:
        return ""


def has_capability_bit(cap_hex, bit):
    if not cap_hex:
        return False
    words = cap_hex.split()
    word_idx = bit // BITS_PER_LONG
    bit_idx = bit % BITS_PER_LONG
    if word_idx >= len(words):
        return False
    try:
        word_val = int(words[-(word_idx + 1)], 16)
    except ValueError:
        return False
    return bool(word_val & (1 << bit_idx))


def is_pointer_or_touch(event_path):
    name = os.path.basename(event_path)
    cap_dir = os.path.join("/sys/class/input", name, "device", "capabilities")
    ev_cap = read_text(os.path.join(cap_dir, "ev"))
    key_cap = read_text(os.path.join(cap_dir, "key"))
    if not ev_cap or not key_cap:
        return False
    is_touch = has_capability_bit(ev_cap, EV_ABS) and has_capability_bit(key_cap, BTN_TOUCH)
    is_mouse = has_capability_bit(ev_cap, EV_REL) and has_capability_bit(key_cap, BTN_LEFT)
    if is_touch or is_mouse:
        return True
    # Some touchscreens report EV_KEY + BTN_TOUCH without setting EV_ABS cleanly
    return has_capability_bit(ev_cap, EV_KEY) and has_capability_bit(key_cap, BTN_TOUCH)


def discover_input_devices():
    found = []
    for path in sorted(glob.glob("/dev/input/event*")):
        if is_pointer_or_touch(path):
            found.append(path)
    return found


def build_browser_id_variants(browser_id):
    if not browser_id:
        return []
    raw = browser_id.strip()
    variants = []
    for candidate in (
        raw,
        raw.replace("_", "-"),
        raw.replace("-", "_"),
        f"browser_mod_{raw.replace('-', '_')}" if not raw.startswith("browser_mod_") else raw,
    ):
        if candidate and candidate not in variants:
            variants.append(candidate)
    return variants


class ScreenManager:
    def __init__(self, cfg):
        self.ha_url = cfg.get("HA_URL", "").rstrip("/")
        self.ha_token = cfg.get("HA_TOKEN", "")
        self.screen_entity = cfg.get("SCREEN_ENTITY", "")
        self.browser_ids = build_browser_id_variants(cfg.get("BROWSER_MOD_ID", ""))
        try:
            self.timeout = max(5, int(cfg.get("SCREEN_TIMEOUT", "60")))
        except ValueError:
            self.timeout = 60

        self.headers = {
            "Authorization": f"Bearer {self.ha_token}",
            "Content-Type": "application/json",
        }
        self.lock = threading.Lock()
        self.screen_is_on = True
        self.last_activity = time.time()
        self.last_local_wake = 0.0
        self.last_off_attempt = 0.0

    def api_post(self, endpoint, payload, timeout=3):
        req = urllib.request.Request(
            f"{self.ha_url}{endpoint}",
            data=json.dumps(payload).encode("utf-8"),
            headers=self.headers,
            method="POST",
        )
        with urllib.request.urlopen(req, timeout=timeout):
            pass

    def api_get_state(self, entity_id, timeout=3):
        req = urllib.request.Request(
            f"{self.ha_url}/api/states/{entity_id}",
            headers=self.headers,
        )
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            return json.loads(resp.read().decode("utf-8")).get("state")

    def turn_screen_on(self):
        with self.lock:
            now = time.time()
            self.screen_is_on = True
            self.last_activity = now
            self.last_local_wake = now
        try:
            self.api_post("/api/services/light/turn_on", {"entity_id": self.screen_entity})
            print(f"[{time.strftime('%X')}] Screen ON (physical input)", flush=True)
        except Exception as exc:
            print(f"[{time.strftime('%X')}] Error turning screen on: {exc}", flush=True)

    def turn_screen_off(self):
        for bid in self.browser_ids:
            try:
                self.api_post("/api/services/browser_mod/close_popup", {"browser_id": bid}, timeout=2)
            except Exception:
                pass
        try:
            self.api_post("/api/services/light/turn_off", {"entity_id": self.screen_entity})
            with self.lock:
                self.screen_is_on = False
                self.last_off_attempt = time.time()
            print(f"[{time.strftime('%X')}] Screen OFF ({self.timeout}s inactivity)", flush=True)
        except Exception as exc:
            with self.lock:
                self.last_off_attempt = time.time()
            print(f"[{time.strftime('%X')}] Error turning screen off: {exc}", flush=True)

    def input_watcher(self):
        fds = {}  # fd -> path
        last_scan = 0.0
        denied_paths = set()

        def close_fd(fd):
            path = fds.pop(fd, None)
            try:
                os.close(fd)
            except OSError:
                pass
            if path:
                print(f"[{time.strftime('%X')}] Input device detached: {path}", flush=True)

        try:
            while not stop_event.is_set():
                now = time.time()
                if now - last_scan >= RESCAN_INTERVAL:
                    last_scan = now
                    current_paths = set(fds.values())
                    for path in discover_input_devices():
                        if path in current_paths:
                            continue
                        try:
                            fd = os.open(path, os.O_RDONLY | os.O_NONBLOCK)
                        except OSError as exc:
                            if exc.errno == errno.EACCES and path not in denied_paths:
                                denied_paths.add(path)
                                print(
                                    f"[{time.strftime('%X')}] Permission denied on {path} (is user in 'input' group?)",
                                    flush=True,
                                )
                            continue
                        fds[fd] = path
                        denied_paths.discard(path)
                        print(f"[{time.strftime('%X')}] Monitoring input device: {path}", flush=True)

                if not fds:
                    stop_event.wait(1.0)
                    continue

                try:
                    readable, _, _ = select.select(list(fds.keys()), [], [], 0.5)
                except (OSError, ValueError):
                    for fd in list(fds.keys()):
                        try:
                            os.fstat(fd)
                        except OSError:
                            close_fd(fd)
                    continue

                got_event = False
                for fd in readable:
                    try:
                        while True:
                            chunk = os.read(fd, 4096)
                            if not chunk:
                                break
                            got_event = True
                    except BlockingIOError:
                        pass
                    except OSError as exc:
                        if exc.errno not in (errno.EAGAIN, errno.EWOULDBLOCK):
                            close_fd(fd)

                if got_event:
                    with self.lock:
                        was_off = not self.screen_is_on
                        self.last_activity = time.time()
                    if was_off:
                        self.turn_screen_on()
        finally:
            for fd in list(fds.keys()):
                try:
                    os.close(fd)
                except OSError:
                    pass

    def ha_state_watcher(self):
        print(f"[{time.strftime('%X')}] Watching Home Assistant entity: {self.screen_entity}", flush=True)
        while not stop_event.is_set():
            try:
                state = self.api_get_state(self.screen_entity)
                now = time.time()
                with self.lock:
                    if state == "on" and not self.screen_is_on:
                        self.screen_is_on = True
                        self.last_activity = now
                        print(
                            f"[{time.strftime('%X')}] Remote wake detected from HA! Starting {self.timeout}s timer.",
                            flush=True,
                        )
                    elif state == "off" and (now - self.last_local_wake) >= WAKE_GRACE_SECONDS:
                        self.screen_is_on = False
            except urllib.error.HTTPError as exc:
                if exc.code == 404:
                    print(
                        f"[{time.strftime('%X')}] Entity {self.screen_entity} not found yet in Home Assistant.",
                        flush=True,
                    )
            except Exception:
                pass
            stop_event.wait(HA_POLL_INTERVAL)

    def run(self):
        if not self.ha_url or not self.ha_token or not self.screen_entity:
            print(
                "Screen manager not configured (missing HA_URL, HA_TOKEN, or SCREEN_ENTITY). "
                "Run 'sudo ez-wall-reconfigure' to configure.",
                flush=True,
            )
            while not stop_event.is_set():
                stop_event.wait(30.0)
            return

        try:
            initial = self.api_get_state(self.screen_entity)
            self.screen_is_on = (initial != "off")
        except Exception:
            self.screen_is_on = True

        print(
            f"[{time.strftime('%X')}] ez-wall-display Screen Manager started "
            f"(timeout={self.timeout}s, initial={'ON' if self.screen_is_on else 'OFF'})",
            flush=True,
        )

        t_in = threading.Thread(target=self.input_watcher, daemon=True)
        t_ha = threading.Thread(target=self.ha_state_watcher, daemon=True)
        t_in.start()
        t_ha.start()

        while not stop_event.is_set():
            stop_event.wait(1.0)
            if stop_event.is_set():
                break
            with self.lock:
                is_on = self.screen_is_on
                elapsed = time.time() - self.last_activity
                cooldown_ok = (time.time() - self.last_off_attempt) >= 5.0
            if is_on and elapsed >= self.timeout and cooldown_ok:
                self.turn_screen_off()


def handle_signal(signum, _frame):
    print(f"[{time.strftime('%X')}] Signal {signum} received, shutting down...", flush=True)
    stop_event.set()


def main():
    signal.signal(signal.SIGTERM, handle_signal)
    signal.signal(signal.SIGINT, handle_signal)
    cfg = load_config(CONFIG_FILE)
    ScreenManager(cfg).run()


if __name__ == "__main__":
    main()
