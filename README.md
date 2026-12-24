# ez-wall-display

![Platform](https://img.shields.io/badge/platform-ARM64%20%7C%20x86__64-blue)
![OS](https://img.shields.io/badge/OS-Debian%20%7C%20Ubuntu%20%7C%20Armbian%20%7C%20RPi%20OS-green)
![Wayland](https://img.shields.io/badge/display-Sway%20%2B%20Chromium-orange)
![Home Assistant](https://img.shields.io/badge/Home%20Assistant-Browser%20Mod%20%2B%20MQTT%20Discovery-41BDF5)
![License](https://img.shields.io/badge/license-MIT-lightgrey)
[![GitHub Sponsors](https://img.shields.io/badge/Sponsor-GitHub-EA4AAA?logo=githubsponsors&logoColor=white)](https://github.com/sponsors/alex-military)
[![Support on Ko-fi](https://img.shields.io/badge/Ko--fi-Support%20Me-FF5E5B?logo=ko-fi&logoColor=white)](https://ko-fi.com/Z8L52A8URQ)

**Turn any Orange Pi, Raspberry Pi, or Linux mini PC into a sleek, always-on Home Assistant wall display with a single command.**

`ez-wall-display` automates a complete **Sway (Wayland) + Chromium** kiosk setup with **universal touch-to-wake**, **synced Browser Mod screen control**, **zero-YAML MQTT Auto-Discovery**, **silent Plymouth splash boot**, **PipeWire HDMI audio fixes**, and **Wi-Fi stability tweaks**.

> **Upgrading from the old image?** This repository replaces the single-board [`Orange_Pi_Wall_Display_Kiosk`](https://github.com/alex-military/Orange_Pi_Wall_Display_Kiosk) `.img` release with a clean, maintainable installer that works across ARM64 SBCs and x86_64 PCs.

```bash
curl -sSL https://raw.githubusercontent.com/alex-military/ez-wall-display/main/install.sh | sudo bash
```

<p align="center">
  <img src="assets/preview.jpg" alt="ez-wall-display running Home Assistant on a 14-inch HDMI touchscreen" width="850">
</p>

---

## Table of Contents

- [Features](#features)
- [Supported Hardware & Operating Systems](#supported-hardware--operating-systems)
- [Installation Guide](#installation-guide)
- [Browser Mod Integration & Compatibility](#browser-mod-integration--compatibility)
- [MQTT Auto-Discovery & Remote Power](#mqtt-auto-discovery--remote-power)
- [Silent Boot Splash, Audio, Wi-Fi & Rotation](#silent-boot-splash-audio-wi-fi--rotation)
- [Management Commands & Configuration](#management-commands--configuration)
- [Troubleshooting](#troubleshooting)
- [Project Structure](#project-structure)
- [Support & Donations](#support--donations)
- [License](#license)

---

## Features

| Feature | What It Does |
|---------|--------------|
| **Minimal Wayland Kiosk** | Auto-login on `tty1` under a dedicated unprivileged `display` user, fullscreen Sway with hidden cursor, forced dark mode, and full color emoji rendering (`fonts-noto-color-emoji`). |
| **Universal Touch-to-Wake & Auto-Off** | Pure-Python daemon (`ez-wall-screen.service`) auto-detects touchscreens and pointers under `/dev/input/event*` (survives USB re-enumeration!). Wakes immediately on touch, detects remote HA wake-ups, auto-closes popups, and turns the screen off after your timeout. |
| **Browser Mod Sync** | Keeps the physical display state perfectly synchronized with `light.browser_mod_<id>_screen`, whether woken by a finger, a Home Assistant automation, or a phone tap. |
| **Zero-YAML MQTT Auto-Discovery** | `ez-wall-mqtt.service` publishes Home Assistant MQTT Discovery payloads automatically—CPU, RAM, Disk, Temperature, Uptime sensors plus safe **Reboot** and **Shutdown** buttons appear under a single HA device. |
| **Silent Boot & HA Splash Logo** | Optional `ha-splash` Plymouth theme with automatic bootloader configuration for **Armbian**, **Raspberry Pi OS**, and **GRUB (x86/PC)** (original boot files are backed up before edits). |
| **HDMI Audio Fix** | Sets HDMI as default PipeWire sink and disables WirePlumber ALSA suspend (`session.suspend-timeout-seconds = 0`) so TTS alerts and notifications never clip the first ~2 seconds. |
| **Rock-Solid Wi-Fi** | Disables NetworkManager Wi-Fi power saving (`wifi.powersave = 2`) to eliminate random drops and roaming instability on mesh networks. |
| **Easy Maintenance** | Built-in `sudo ez-wall-reconfigure` and `sudo ez-wall-uninstall` commands plus restricted `sudoers` helper for safe remote power actions. |

---

## Supported Hardware & Operating Systems

Any **apt-based Linux** system able to run Wayland/Sway:

| Platform | Tested / Supported OS | Notes |
|----------|-----------------------|-------|
| **Orange Pi Zero 2W / Zero 3** | Armbian (Debian 12/13, Ubuntu 24.04+) | Primary reference hardware (Allwinner H618 + Mali-G31 Panfrost) |
| **Other Orange Pi / SBCs** | Armbian (Debian / Ubuntu) | Auto-configures `/boot/armbianEnv.txt` for Plymouth |
| **Raspberry Pi 3 / 4 / 5 / Zero 2 W** | Raspberry Pi OS (Bookworm / Trixie) | Auto-configures `/boot/firmware/cmdline.txt` or `/boot/cmdline.txt` |
| **Mini PCs, NUCs, Thin Clients** | Debian 12/13, Ubuntu 22.04/24.04+ (`x86_64`) | Auto-configures `/etc/default/grub` + `update-grub` |

> **GPU & Video Acceleration Note:** UI compositing and Chromium rasterization use Mesa GPU acceleration (`panfrost` / `vc4` / Intel / AMD). On Allwinner H618 boards (e.g., Orange Pi Zero 2W), the mainline **Cedrus VPU** is V4L2-stateless and is not wired into Debian Chromium's VA-API backend, so video streams are decoded on CPU. For smooth, low-latency camera feeds on low-power SBCs, **WebRTC / go2rtc** cards are strongly recommended.

---

## Installation Guide

### 1. Prerequisites

- A fresh Debian, Ubuntu, Armbian, or Raspberry Pi OS installation with SSH/terminal access and internet connectivity.
- A connected HDMI display (touchscreen or mouse for initial Home Assistant login).
- A running **Home Assistant** instance reachable on your LAN.
- *(Optional, recommended)* **[Browser Mod](https://github.com/thomasloven/hass-browser_mod)** installed via HACS.
- *(Optional)* **Mosquitto broker** + **MQTT integration** enabled in Home Assistant.

### 2. Run the Installer

**Option A — One-line install (recommended):**

```bash
curl -sSL https://raw.githubusercontent.com/alex-military/ez-wall-display/main/install.sh | sudo bash
```

**Option B — Clone locally and run:**

```bash
git clone https://github.com/alex-military/ez-wall-display.git
cd ez-wall-display
sudo bash install.sh
```

> The wizard always reads interactive answers from `/dev/tty`, so piping `curl | sudo bash` works reliably.

### 3. Follow the Interactive Wizard

You will be prompted for:

1. **Home Assistant URL** — e.g. `http://192.168.1.10:8123` (supports `http://` and `https://`).
2. **Default dashboard path** *(optional)* — e.g. `/lovelace/home` or blank for HA's default dashboard.
3. **Friendly device name & slug** — e.g. `Wall Display` (`wall_display`), used for MQTT Auto-Discovery and defaults.
4. **Screen rotation** — `normal` (0°), `90`, `180`, or `270` (supports portrait/vertical mounts).
5. **Browser Mod Screen Manager** *(Y/n)* — Long-Lived Access Token, Browser Mod device ID, screen entity (`light.browser_mod_<id>_screen`), and auto-off timeout in seconds (default `60`).
6. **MQTT Auto-Discovery** *(Y/n)* — Broker host/IP, port (`1883`), username/password (optional), and discovery prefix (`homeassistant`).
7. **Silent boot & Plymouth splash logo** *(Y/n)* — installs the `ha-splash` theme and configures your bootloader automatically.

No credentials are ever stored in the repository; all settings are saved locally in `/etc/ez-wall-display/config.env` (`chmod 640 root:display`).

### 4. First Boot & Login

1. Reboot when prompted (or run `sudo reboot`).
2. Wait for the splash logo and Chromium kiosk screen to appear (`launch-chromium.sh` waits up to 15s for Home Assistant to respond).
3. Attach a mouse/keyboard once, log in with your dedicated Home Assistant display user (see below), and check **Keep me logged in**.

---

## Browser Mod Integration & Compatibility

`ez-wall-display` is designed to work seamlessly with **Browser Mod 2.x+** (installed via HACS).

### Recommended Setup

1. **Create a dedicated Home Assistant user**  
   Go to **Settings → People → Users → Add User** (e.g. `Display`). Using a non-admin user is best practice for wall kiosks.
   - *(Tip: you can also use **Kiosk Mode** or Lovelace view `visible:` rules to show a lightweight tablet view exclusively to the `Display` user while keeping your full dashboard for PC/phones.)*
2. **Generate a Long-Lived Access Token**  
   Log into Home Assistant as that user (or your admin account), open **Profile → Security → Long-lived access tokens**, create a token (e.g. `Wall Display`), and paste it into the installer or `sudo ez-wall-reconfigure`.
3. **Register the Kiosk Browser in Browser Mod**  
   After logging into Home Assistant on the kiosk screen, open the **Browser Mod** panel in the HA sidebar and register the browser (give it a clean ID like `wall_display`). Confirm its screen light entity (e.g. `light.browser_mod_wall_display_screen`).
4. **Match the ID on the Display**  
   If the registered ID/entity differs from what you entered during install, run:
   ```bash
   sudo ez-wall-reconfigure
   ```
   and update `BROWSER_MOD_ID` and `SCREEN_ENTITY`. The service restarts automatically.

### How `ez-wall-screen.service` Works

Unlike older `swayidle`-only setups, `screen_manager.py` keeps everything synchronized in **both directions**:

- **Physical touch / mouse click while OFF:** immediately reads raw Linux input events from `/dev/input/event*` and calls `light.turn_on` on your Browser Mod screen entity (no browser-side hack needed).
- **Physical touch while ON:** resets the inactivity timer back to your configured timeout (default `60s`), so the display never turns off while you are using it.
- **Remote wake-up (HA automation or phone switch):** detects when the entity transitions to `on` in Home Assistant and automatically starts the same inactivity countdown—even if nobody touches the glass!
- **Clean auto-off:** when the timer expires, calls `browser_mod.close_popup` (handling both hyphenated and underscored ID variants) so no modal dialog stays lit over the black overlay, then calls `light.turn_off`.
- **USB hotplug resilience:** rescans `/dev/input/event*` every 5 seconds, surviving touchscreen reconnects and kernel event renumbering.

### Example: Welcome Popup Automation on Entry

```yaml
alias: "Wall Display - Welcome Popup"
mode: single
trigger:
  - trigger: state
    entity_id: binary_sensor.front_door_contact
    from: "off"
    to: "on"
action:
  - action: light.turn_on
    target:
      entity_id: light.browser_mod_wall_display_screen
  - delay: "00:00:02"
  - action: browser_mod.popup
    data:
      browser_id: "wall_display"
      title: "Welcome Home"
      timeout: 15000
      content:
        type: markdown
        content: "All systems normal."
```

*(Because `ez-wall-screen.service` monitors remote wake-ups, the display will automatically turn back off after your timeout if nobody interacts with it!)*

### Using Custom HTML / `iframe` Dashboards

If you embed custom HTML pages inside a Lovelace `iframe`:
- Always pass `browser_id: "<your_id>"` in `browser_mod.more_info` / `browser_mod.popup` calls so popups don't broadcast to every phone/PC in the house.
- Never trigger `light.turn_on` from a global click handler without checking `ha.hass.user.name` (otherwise tapping your phone will wake the wall display!). Let `ez-wall-screen.service` handle physical touch wake-up.
- Pause CSS/SVG animations and polling when `light.browser_mod_<id>_screen` is `off` to keep low-power SBCs cool and make wake-up instant.

---

## MQTT Auto-Discovery & Remote Power

`ez-wall-mqtt.service` connects to your MQTT broker (compatible with both **`paho-mqtt` v1 and v2**) and publishes standard **Home Assistant MQTT Auto-Discovery** configs. No YAML configuration is required!

### Prerequisites

1. Install and start **Mosquitto broker** (or any MQTT broker).
2. Enable the **MQTT integration** in **Settings → Devices & Services → MQTT**.
3. Create an MQTT user (recommended) and enter its credentials during `install.sh` or `sudo ez-wall-reconfigure`.

### Auto-Discovered Entities

A single unified device (named after your `DEVICE_NAME`, with board model auto-detected from `/proc/device-tree/model` or CPU arch) appears automatically:

| Entity | Domain | Unit / Action | Notes |
|--------|--------|---------------|-------|
| **CPU Usage** | `sensor` | `%` | Live CPU utilization |
| **RAM Usage** | `sensor` | `%` | Memory utilization |
| **CPU Temperature** | `sensor` | `°C` | Auto-detected from `/sys/class/thermal/thermal_zone*` or `psutil` |
| **Disk Usage** | `sensor` | `%` | Root filesystem usage |
| **Uptime** | `sensor` | `min` | Minutes since boot |
| **Reboot Display** | `button` | `reboot` | Calls restricted `sudo /usr/local/bin/ez-wall-power reboot` |
| **Shutdown Display** | `button` | `shutdown` | Calls restricted `sudo /usr/local/bin/ez-wall-power shutdown` |

### Reliability & MQTT Topics

- **Availability (LWT):** `ez-wall-display/<slug>/status` (`online` / `offline`, retained).
- **Telemetry JSON (every 10s):** `ez-wall-display/<slug>/state`
  ```json
  { "cpu": 18.4, "ram": 31.2, "disk": 24.0, "uptime": 142, "temp": 48.5 }
  ```
- **Commands:** `ez-wall-display/<slug>/command` (`reboot` or `shutdown`).
- **HA Restart Safe:** listens to `<discovery_prefix>/status` (`online`) and automatically re-publishes discovery configs and state whenever Home Assistant restarts.

---

## Silent Boot Splash, Audio, Wi-Fi & Rotation

### Plymouth Boot Logo (`ha-splash`)

When enabled, the installer copies `assets/ha-logo.png` and the `ha-splash` script theme to `/usr/share/plymouth/themes/ha-splash`, sets it as default (`plymouth-set-default-theme -R ha-splash`), and backs up + updates the detected bootloader:

- **Armbian:** `/boot/armbianEnv.txt` (sets `verbosity=0`, `bootlogo=true`, `console=display`, and silent `extraargs`)
- **Raspberry Pi OS:** `/boot/firmware/cmdline.txt` or `/boot/cmdline.txt`
- **x86 / Mini PC (GRUB):** `/etc/default/grub` + `update-grub`

To use your own custom logo, simply replace `/usr/share/plymouth/themes/ha-splash/ha-logo.png` and run:

```bash
sudo plymouth-set-default-theme -R ha-splash
```

### HDMI Audio (PipeWire + WirePlumber)

- Installs `pipewire`, `pipewire-pulse`, `pipewire-alsa`, and `wireplumber` (essential on Debian 13 where Chromium requires PulseAudio/ALSA emulation).
- `launch-chromium.sh` automatically selects any HDMI/DisplayPort/ahub sink as default via `wpctl`.
- Installs `~/.config/wireplumber/wireplumber.conf.d/51-disable-suspend.conf` (`session.suspend-timeout-seconds = 0`) so HDMI audio never clips the start of voice/TTS alerts.

### Wi-Fi Stability

If NetworkManager is present, installs `/etc/NetworkManager/conf.d/99-ez-wall-wifi-powersave-off.conf` (`wifi.powersave = 2`) to prevent roaming dropouts on multi-AP mesh networks.

### Screen Rotation

Set `normal` (0°), `90`, `180`, or `270` during installation or later with `sudo ez-wall-reconfigure` (updates `output * transform` in `/home/display/.config/sway/config`).

---

## Management Commands & Configuration

| Command | Description |
|---------|-------------|
| `sudo ez-wall-reconfigure` | Interactively change HA URL, dashboard path, rotation, token, Browser Mod ID, timeout, or MQTT settings. |
| `sudo ez-wall-uninstall` | Stop/disable services and cleanly remove all installed files (optionally restores bootloader backups & removes kiosk configs). |
| `sudo journalctl -u ez-wall-screen -f` | Live logs for touch-to-wake, remote wake detection, and auto-off. |
| `sudo journalctl -u ez-wall-mqtt -f` | Live logs for MQTT connection, Auto-Discovery, and power commands. |
| `cat /home/display/.cache/sway.log` | Sway compositor, PipeWire, and Chromium diagnostic output. |
| `sudo nano /etc/ez-wall-display/config.env` | Direct config file (`chmod 640 root:display`). Restart services after manual edits. |

---

## Troubleshooting

- **Touch does not wake the screen:**
  Check `sudo journalctl -u ez-wall-screen -n 30`. Confirm an input device is listed as `Monitoring input device: /dev/input/eventX`, `HA_TOKEN` is valid, and `SCREEN_ENTITY` exists in Home Assistant (no `404` or `401` errors).
- **Screen stays black or opens the wrong page:**
  Inspect `/home/display/.cache/sway.log` and verify the kiosk can reach `HA_URL` (e.g. `curl -I <HA_URL>`).
- **Wake-up feels slow on a low-power SBC:**
  Browser Mod renders a black overlay above your dashboard—heavy CSS/SVG animations (`stroke-dashoffset`, `drop-shadow`, `backdrop-filter`) keep running underneath unless paused when the screen entity is `off`. Pause animations or switch to a lighter tablet dashboard view for the `display` user.
- **No audio or first 2 seconds clipped:**
  Ensure the HDMI display is powered on before boot, and verify `~/.config/wireplumber/wireplumber.conf.d/51-disable-suspend.conf` exists. Check sinks with `wpctl status` as the `display` user.
- **SD card longevity tip:**
  Always power down cleanly using the Home Assistant **Shutdown Display** button or `sudo poweroff` instead of pulling the power cord. For 24/7 operation, use a **High Endurance** microSD card (e.g., SanDisk High Endurance or Samsung PRO Endurance).

---

## Project Structure

```text
ez-wall-display/
├── install.sh                              # Universal interactive installer
├── reconfigure.sh                          # Update settings without reinstalling
├── uninstall.sh                            # Clean uninstaller with backup restore
├── assets/
│   └── ha-logo.png                         # Default Home Assistant splash logo
├── config/
│   ├── sway.config                         # Sway kiosk template
│   ├── 51-disable-suspend.conf             # WirePlumber HDMI anti-suspend rule
│   ├── default-wifi-powersave-off.conf     # NetworkManager Wi-Fi stability fix
│   └── plymouth/
│       ├── ha-splash.plymouth              # Plymouth theme descriptor
│       └── ha-splash.script                # Centered logo splash script
├── scripts/
│   ├── launch-chromium.sh                  # PipeWire HDMI selector + Chromium launcher
│   ├── screen_manager.py                   # Universal input watcher & Browser Mod sync
│   ├── mqtt_monitor.py                     # MQTT telemetry & HA Auto-Discovery daemon
│   └── power-control.sh                    # Restricted reboot/shutdown sudo helper
├── docs/
│   ├── COMMUNITY_POST.md                   # Ready-to-post announcement draft
│   └── OLD_REPO_BANNER.md                  # Redirect notice for the archived image repo
├── .gitattributes                          # Enforces Unix LF line endings
├── .gitignore
├── LICENSE                                 # MIT
└── README.md
```

---

## Support & Donations

If `ez-wall-display` saved you time or helped you turn an old board into a clean Home Assistant wall display, consider supporting its ongoing development:

<p align="left">
  <a href="https://github.com/sponsors/alex-military" target="_blank">
    <img src="https://img.shields.io/badge/Sponsor-GitHub-30363D?style=for-the-badge&logo=GitHub-Sponsors&logoColor=EA4AAA" alt="Sponsor on GitHub" height="38">
  </a>
  &nbsp;&nbsp;
  <a href="https://ko-fi.com/Z8L52A8URQ" target="_blank">
    <img src="https://storage.ko-fi.com/cdn/kofi2.png?v=3" alt="Support on Ko-fi" height="38">
  </a>
</p>

---

## License

Released under the [MIT License](LICENSE). Contributions, board compatibility reports, and pull requests are very welcome!
