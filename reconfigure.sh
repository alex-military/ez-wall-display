#!/bin/bash
set -euo pipefail

# =============================================================================
# ez-wall-display - Interactive Reconfiguration Utility
# =============================================================================

INSTALL_DIR="/opt/ez-wall-display"
CONFIG_FILE="/etc/ez-wall-display/config.env"
DISPLAY_USER="display"

if [ "$(id -u)" -ne 0 ]; then
    echo "Please run as root: sudo ez-wall-reconfigure" >&2
    exit 1
fi

if [ ! -f "$CONFIG_FILE" ]; then
    echo "Error: ${CONFIG_FILE} not found. Run install.sh first." >&2
    exit 1
fi

# shellcheck disable=SC1090
source "$CONFIG_FILE"

prompt() {
    local text="$1"
    local default="${2:-}"
    local result=""
    read -r -p "${text} [${default}]: " result </dev/tty
    echo "${result:-$default}"
}

prompt_secret() {
    local text="$1"
    local default="${2:-}"
    local result=""
    if [ -n "$default" ]; then
        read -r -s -p "${text} [leave blank to keep existing]: " result </dev/tty
        echo "" >&2
        echo "${result:-$default}"
    else
        read -r -s -p "${text}: " result </dev/tty
        echo "" >&2
        echo "$result"
    fi
}

prompt_yn() {
    local text="$1"
    local default="${2:-Y}"
    local reply=""
    if [[ "$default" =~ ^[Yy]$ ]]; then
        read -r -p "${text} [Y/n]: " reply </dev/tty
        reply="${reply:-Y}"
    else
        read -r -p "${text} [y/N]: " reply </dev/tty
        reply="${reply:-N}"
    fi
    [[ "$reply" =~ ^[Yy]$ ]]
}

write_env_line() {
    local key="$1"
    local val="$2"
    local escaped="${val//\'/\'\\\'\'}"
    printf "%s='%s'\n" "$key" "$escaped"
}

sanitize_slug() {
    echo "$1" | tr '[:upper:]' '[:lower:]' | sed -E 's/[^a-z0-9_]+/_/g; s/^_+|_+$//g'
}

echo "=== ez-wall-display Reconfiguration ==="
echo ""

while true; do
    HA_URL="$(prompt "Home Assistant URL" "${HA_URL:-http://homeassistant.local:8123}")"
    HA_URL="${HA_URL%/}"
    if [[ "$HA_URL" =~ ^https?://.+ ]]; then
        break
    fi
    echo "URL must start with http:// or https://"
done

HA_DASHBOARD_PATH="$(prompt "Default dashboard path (blank for default)" "${HA_DASHBOARD_PATH:-}")"
if [ -n "$HA_DASHBOARD_PATH" ] && [[ "$HA_DASHBOARD_PATH" != /* ]]; then
    HA_DASHBOARD_PATH="/$HA_DASHBOARD_PATH"
fi

DEVICE_NAME="$(prompt "Friendly device name" "${DEVICE_NAME:-Wall Display}")"
DEVICE_SLUG="$(prompt "Device ID / slug" "${DEVICE_SLUG:-$(sanitize_slug "$DEVICE_NAME")}")"
DEVICE_SLUG="$(sanitize_slug "$DEVICE_SLUG")"

OLD_ROTATION="${SCREEN_ROTATION:-normal}"
SCREEN_ROTATION="$(prompt "Screen rotation (normal/90/180/270)" "$OLD_ROTATION")"
case "$SCREEN_ROTATION" in
    normal|90|180|270) ;;
    *) SCREEN_ROTATION="normal" ;;
esac

echo ""
SM_DEF="N"
[ "${ENABLE_SCREEN_MANAGER:-false}" = "true" ] && SM_DEF="Y"
if prompt_yn "Enable Browser Mod Screen Manager?" "$SM_DEF"; then
    ENABLE_SCREEN_MANAGER="true"
    HA_TOKEN="$(prompt_secret "Home Assistant Long-Lived Access Token" "${HA_TOKEN:-}")"
    BROWSER_MOD_ID="$(prompt "Browser Mod device ID" "${BROWSER_MOD_ID:-$DEVICE_SLUG}")"
    SCREEN_ENTITY="$(prompt "Browser Mod screen light entity" "${SCREEN_ENTITY:-light.browser_mod_${DEVICE_SLUG}_screen}")"
    while true; do
        SCREEN_TIMEOUT="$(prompt "Auto screen-off timeout in seconds" "${SCREEN_TIMEOUT:-60}")"
        if [[ "$SCREEN_TIMEOUT" =~ ^[0-9]+$ ]] && [ "$SCREEN_TIMEOUT" -ge 5 ]; then
            break
        fi
        echo "Enter a number >= 5."
    done
else
    ENABLE_SCREEN_MANAGER="false"
fi

echo ""
MQTT_DEF="N"
[ "${ENABLE_MQTT:-false}" = "true" ] && MQTT_DEF="Y"
if prompt_yn "Enable MQTT Auto-Discovery monitoring?" "$MQTT_DEF"; then
    ENABLE_MQTT="true"
    MQTT_HOST="$(prompt "MQTT Broker IP / hostname" "${MQTT_HOST:-}")"
    MQTT_PORT="$(prompt "MQTT Broker port" "${MQTT_PORT:-1883}")"
    MQTT_USER="$(prompt "MQTT Username" "${MQTT_USER:-}")"
    if [ -n "$MQTT_USER" ]; then
        MQTT_PASS="$(prompt_secret "MQTT Password" "${MQTT_PASS:-}")"
    else
        MQTT_PASS=""
    fi
    MQTT_DISCOVERY_PREFIX="$(prompt "HA MQTT discovery prefix" "${MQTT_DISCOVERY_PREFIX:-homeassistant}")"
else
    ENABLE_MQTT="false"
fi

{
    echo "# ez-wall-display configuration (updated by reconfigure.sh)"
    write_env_line "HA_URL" "$HA_URL"
    write_env_line "HA_DASHBOARD_PATH" "$HA_DASHBOARD_PATH"
    write_env_line "DEVICE_NAME" "$DEVICE_NAME"
    write_env_line "DEVICE_SLUG" "$DEVICE_SLUG"
    write_env_line "SCREEN_ROTATION" "$SCREEN_ROTATION"
    write_env_line "ENABLE_SCREEN_MANAGER" "$ENABLE_SCREEN_MANAGER"
    write_env_line "HA_TOKEN" "${HA_TOKEN:-}"
    write_env_line "BROWSER_MOD_ID" "${BROWSER_MOD_ID:-}"
    write_env_line "SCREEN_ENTITY" "${SCREEN_ENTITY:-}"
    write_env_line "SCREEN_TIMEOUT" "${SCREEN_TIMEOUT:-60}"
    write_env_line "ENABLE_MQTT" "$ENABLE_MQTT"
    write_env_line "MQTT_HOST" "${MQTT_HOST:-}"
    write_env_line "MQTT_PORT" "${MQTT_PORT:-1883}"
    write_env_line "MQTT_USER" "${MQTT_USER:-}"
    write_env_line "MQTT_PASS" "${MQTT_PASS:-}"
    write_env_line "MQTT_DISCOVERY_PREFIX" "${MQTT_DISCOVERY_PREFIX:-homeassistant}"
    write_env_line "ENABLE_PLYMOUTH" "${ENABLE_PLYMOUTH:-false}"
} > "$CONFIG_FILE"
chown root:"$DISPLAY_USER" "$CONFIG_FILE"
chmod 640 "$CONFIG_FILE"

# Update Sway rotation if changed
DISPLAY_HOME="$(getent passwd "$DISPLAY_USER" | cut -d: -f6)"
if [ "$SCREEN_ROTATION" != "$OLD_ROTATION" ] && [ -f "${INSTALL_DIR}/config/sway.config" ]; then
    sed "s/__SCREEN_ROTATION__/${SCREEN_ROTATION}/g" "${INSTALL_DIR}/config/sway.config" > "${DISPLAY_HOME}/.config/sway/config"
    chown "${DISPLAY_USER}:${DISPLAY_USER}" "${DISPLAY_HOME}/.config/sway/config"
fi

# Apply service states
if [ "$ENABLE_SCREEN_MANAGER" = "true" ]; then
    systemctl enable ez-wall-screen.service >/dev/null 2>&1 || true
    systemctl restart ez-wall-screen.service
else
    systemctl disable --now ez-wall-screen.service >/dev/null 2>&1 || true
fi

if [ "$ENABLE_MQTT" = "true" ]; then
    systemctl enable ez-wall-mqtt.service >/dev/null 2>&1 || true
    systemctl restart ez-wall-mqtt.service
else
    systemctl disable --now ez-wall-mqtt.service >/dev/null 2>&1 || true
fi

sync
echo ""
echo "Configuration saved and services updated."
echo "Note: If you changed HA URL, dashboard path, or screen rotation, run 'sudo reboot' or restart the kiosk session."
