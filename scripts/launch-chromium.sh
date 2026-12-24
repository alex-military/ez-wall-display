#!/bin/bash
set -u

CONFIG_FILE="/etc/ez-wall-display/config.env"
if [ -r "$CONFIG_FILE" ]; then
    # shellcheck disable=SC1090
    source "$CONFIG_FILE"
fi

HA_URL="${HA_URL:-http://homeassistant.local:8123}"
HA_URL="${HA_URL%/}"
HA_DASHBOARD_PATH="${HA_DASHBOARD_PATH:-}"
if [ -n "$HA_DASHBOARD_PATH" ] && [[ "$HA_DASHBOARD_PATH" != /* ]]; then
    HA_DASHBOARD_PATH="/$HA_DASHBOARD_PATH"
fi
TARGET_URL="${HA_URL}${HA_DASHBOARD_PATH}"

# Ensure HDMI audio sink is set as default if PipeWire tools are available
if command -v pw-dump >/dev/null 2>&1 && command -v wpctl >/dev/null 2>&1 && command -v python3 >/dev/null 2>&1; then
    HDMI_ID="$(python3 - <<'PY' 2>/dev/null || true
import json, subprocess
try:
    data = json.loads(subprocess.check_output(["pw-dump"], timeout=3))
    sinks = [
        o for o in data
        if o.get("type") == "PipeWire:Interface:Node"
        and o.get("info", {}).get("props", {}).get("media.class") == "Audio/Sink"
    ]
    hdmi = next(
        (
            s for s in sinks
            if any(
                k in (
                    (s.get("info", {}).get("props", {}).get("node.name") or "") + " " +
                    (s.get("info", {}).get("props", {}).get("node.description") or "")
                ).lower()
                for k in ("hdmi", "ahub", "displayport")
            )
        ),
        None,
    )
    if hdmi:
        print(hdmi["id"])
except Exception:
    pass
PY
)"
    if [ -n "$HDMI_ID" ]; then
        wpctl set-default "$HDMI_ID" >/dev/null 2>&1 || true
    fi
fi

# Wait briefly for Home Assistant to become reachable after boot (max 15s)
if command -v curl >/dev/null 2>&1; then
    for _ in $(seq 1 15); do
        if curl -fsS -o /dev/null --max-time 2 "$HA_URL" 2>/dev/null; then
            break
        fi
        sleep 1
    done
fi

# Detect Chromium binary name across Debian / Ubuntu / Armbian / Raspberry Pi OS
if command -v chromium >/dev/null 2>&1; then
    CHROME_BIN="chromium"
elif command -v chromium-browser >/dev/null 2>&1; then
    CHROME_BIN="chromium-browser"
else
    echo "Error: chromium binary not found." >&2
    exit 1
fi

exec "$CHROME_BIN" \
    --autoplay-policy=no-user-gesture-required \
    --kiosk \
    --ozone-platform=wayland \
    --enable-features=UseOzonePlatform,WebUIDarkMode \
    --force-dark-mode \
    --enable-gpu-rasterization \
    --enable-zero-copy \
    --ignore-gpu-blocklist \
    --disable-infobars \
    --disable-session-crashed-bubble \
    --disable-restore-session-state \
    --disable-translate \
    --disable-features=Translate,InfiniteSessionRestore,Vulkan \
    --no-first-run \
    --noerrdialogs \
    --check-for-update-interval=31536000 \
    "$TARGET_URL"
