# Community Post (Reddit `r/homeassistant` / HA Community Forum)

**Image to attach:** `assets/preview.jpg` (also saved on Desktop as `ez_wall_display_preview.jpg`, with blurred family avatars)

---

## Title (choose one)

- **Option A:** `ez-wall-display`: Turn any Orange Pi, Raspberry Pi, or Linux mini PC into a Home Assistant wall display in one command
- **Option B:** I turned my old Orange Pi wall display image into a 1-command universal Home Assistant kiosk installer (`ez-wall-display`)

---

## Body

Hey everyone!

A few months ago I shared a ready-to-flash Armbian image for running an **Orange Pi Zero 2W** with a 14" HDMI touchscreen as a wall-mounted Home Assistant display, instead of spending hundreds on a commercial tablet.

Maintaining a single-board `.img` quickly turned out to be limiting, so I took everything I learned from months of 24/7 use, fixed all the little annoyances, and turned it into a **1-command universal open-source installer** that works on **Orange Pi, Raspberry Pi, and Linux mini PCs** (any Debian, Ubuntu, Armbian, or Raspberry Pi OS — both ARM64 and x86_64).

👉 **GitHub:** https://github.com/alex-military/ez-wall-display

### One-command install
On a fresh Debian / Ubuntu / Armbian / Raspberry Pi OS install:

```bash
curl -sSL https://raw.githubusercontent.com/alex-military/ez-wall-display/main/install.sh | sudo bash
```

An interactive wizard walks you through your Home Assistant URL, credentials, and optional features (no hardcoded secrets anywhere in the repo).

### What it sets up automatically
- **Lightweight Wayland Kiosk (Sway + Chromium):** auto-login on `tty1` as a dedicated unprivileged `display` user, borderless fullscreen, hidden cursor, forced dark mode, full color emoji support, and **screen rotation** (`0° / 90° / 180° / 270°`) for portrait or landscape mounts.
- **Universal Touch-to-Wake & Auto-Off synced with Browser Mod (`ez-wall-screen.service`):**
  - Pure-Python daemon that auto-detects touchscreens and pointers under `/dev/input/event*` (survives reboots and USB re-enumeration).
  - Wakes immediately on touch and resets the timer while you're using it.
  - **Detects remote wake-ups too** (e.g., an entry automation or toggling the switch from your phone) and still turns the screen back off after your timeout if nobody touches it.
  - Automatically closes lingering popups before turning the screen off, keeping the Browser Mod screen switch 100% in sync.
- **Zero-YAML MQTT Auto-Discovery (`ez-wall-mqtt.service`):**
  - Automatically registers a single unified device in Home Assistant with **CPU, RAM, Disk, Temperature, and Uptime** sensors plus safe **Reboot** and **Shutdown** buttons (with LWT online/offline availability and automatic re-discovery whenever HA restarts).
- **Optional Silent Boot + Home Assistant Splash Logo (Plymouth):**
  - Installs a centered HA logo splash theme on a pure black background and auto-configures the detected bootloader (**Armbian**, **Raspberry Pi OS**, or **GRUB x86**), backing up original boot files first.
- **Quality-of-life fixes baked in:**
  - HDMI audio via **PipeWire + WirePlumber** with suspend disabled (so TTS alerts never clip the first 2 seconds).
  - NetworkManager Wi-Fi power saving disabled to prevent drops on mesh networks.
- **Easy maintenance:** built-in `sudo ez-wall-reconfigure` to tweak settings anytime and `sudo ez-wall-uninstall` to cleanly remove everything.

### Hardware & notes
This was built and tested 24/7 on my **Orange Pi Zero 2W + 14" HDMI touchscreen** (shown in the photo) and designed to run seamlessly on Raspberry Pi 3/4/5, other Orange Pis, and old x86 mini PCs.  
*(Quick transparent note on cameras: on Allwinner H618 boards, Chromium decodes video on CPU due to missing VA-API↔Cedrus wiring—using **WebRTC / go2rtc** cards still gives smooth, low-latency streams.)*

If anyone tries it on other boards (especially Raspberry Pi or x86 mini PCs), feedback, bug reports, and PRs on GitHub are super welcome!
