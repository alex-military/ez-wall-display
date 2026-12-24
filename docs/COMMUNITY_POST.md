# Community Post Draft (Reddit `r/homeassistant` / HA Community Forum)

## Suggested Title
**I turned my old Orange Pi wall display image into a 1-command universal Home Assistant kiosk installer (`ez-wall-display`)**

---

## Post Body

Hey everyone!

A while back I shared a ready-to-flash Armbian image specifically for the **Orange Pi Zero 2W** to build a cheap, always-on Home Assistant wall display instead of spending hundreds on a commercial tablet.

Maintaining a single-board `.img` quickly got frustrating—so I rebuilt the whole setup into a clean, universal, **one-command installer** that works on **Orange Pi, Raspberry Pi, and x86 mini PCs** running Debian, Ubuntu, Armbian, or Raspberry Pi OS:

👉 **GitHub:** https://github.com/alex-military/ez-wall-display

### One-line install
```bash
curl -sSL https://raw.githubusercontent.com/alex-military/ez-wall-display/main/install.sh | sudo bash
```

### What it sets up automatically
- **Sway (Wayland) + Chromium kiosk** running under an unprivileged `display` user with auto-login, hidden cursor, dark mode, and full color emoji support
- **Universal Touch-to-Wake & Auto-Off (`ez-wall-screen.service`)** — pure-Python daemon that auto-detects touchscreens/pointers under `/dev/input/event*` (survives USB re-enumeration!), wakes on touch, respects remote wake-ups from HA automations (and still turns off after your timeout if nobody touches the screen!), and auto-closes lingering Browser Mod popups before turning off
- **Zero-YAML MQTT Auto-Discovery (`ez-wall-mqtt.service`)** — automatically adds CPU, RAM, Disk, Temperature, and Uptime sensors plus safe **Reboot** and **Shutdown** buttons to Home Assistant (with LWT availability and automatic re-discovery on HA restart)
- **Optional silent boot + Home Assistant splash logo (Plymouth)** — automatically detects and configures Armbian (`armbianEnv.txt`), Raspberry Pi OS (`cmdline.txt`), or GRUB (x86)
- **Quality-of-life fixes baked in** — WirePlumber HDMI audio anti-suspend (no clipped first 2 seconds of TTS alerts!) and NetworkManager Wi-Fi powersave disabled for rock-solid mesh roaming
- **Built-in management tools** — `sudo ez-wall-reconfigure` to tweak settings anytime and `sudo ez-wall-uninstall` to cleanly remove everything

### Tested / Target hardware
Built and battle-tested on an **Orange Pi Zero 2W** (Allwinner H618, 14" HDMI touchscreen) and designed to work seamlessly on Raspberry Pi 3/4/5/Zero 2 W and Debian/Ubuntu mini PCs.

Feedback, bug reports on different boards, and PRs are very welcome! Let me know what hardware you try it on.
