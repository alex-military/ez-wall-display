#!/bin/bash
set -euo pipefail

# =============================================================================
# ez-wall-display - Universal Home Assistant Wayland Kiosk Installer
# Supports: Debian / Ubuntu / Armbian / Raspberry Pi OS (ARM64 & x86_64)
# Repo:     https://github.com/alex-military/ez-wall-display
# =============================================================================

REPO_TARBALL_URL="https://github.com/alex-military/ez-wall-display/archive/refs/heads/main.tar.gz"
INSTALL_DIR="/opt/ez-wall-display"
CONFIG_DIR="/etc/ez-wall-display"
CONFIG_FILE="${CONFIG_DIR}/config.env"
DISPLAY_USER="display"
TMP_DIR=""

# Colors
if [ -t 1 ]; then
    BOLD="\033[1m"
    GREEN="\033[0;32m"
    CYAN="\033[0;36m"
    YELLOW="\033[0;33m"
    RED="\033[0;31m"
    RESET="\033[0m"
else
    BOLD="" GREEN="" CYAN="" YELLOW="" RED="" RESET=""
fi

info()    { echo -e "${CYAN}[INFO]${RESET} $*"; }
success() { echo -e "${GREEN}[OK]${RESET}   $*"; }
warn()    { echo -e "${YELLOW}[WARN]${RESET} $*"; }
error()   { echo -e "${RED}[ERR]${RESET}  $*" >&2; }

cleanup() {
    if [ -n "$TMP_DIR" ] && [ -d "$TMP_DIR" ]; then
        rm -rf "$TMP_DIR"
    fi
}
trap cleanup EXIT

prompt() {
    local text="$1"
    local default="${2:-}"
    local result=""
    if [ -n "$default" ]; then
        read -r -p "${text} [${default}]: " result </dev/tty
        echo "${result:-$default}"
    else
        read -r -p "${text}: " result </dev/tty
        echo "$result"
    fi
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

echo -e "${BOLD}${CYAN}"
cat <<'BANNER'
  _____ ______  __        __    _ _   ____  _           _
 | ____|__  / | \ \      / /_ _| | | |  _ \(_)___ _ __ | | __ _ _   _
 |  _|   / /   \ \ \ /\ / / _` | | | | | | | / __| '_ \| |/ _` | | | |
 | |___ / /_    \ \ V  V / (_| | | | | |_| | \__ \ |_) | | (_| | |_| |
 |_____/____|    \_/\_/\_/ \__,_|_|_| |____/|_|___/ .__/|_|\__,_|\__, |
                                                  |_|            |___/
BANNER
echo -e "${RESET}  Universal Home Assistant Wayland Kiosk Installer (Sway + Chromium)"
echo ""

# -----------------------------------------------------------------------------
# 1. Pre-flight checks
# -----------------------------------------------------------------------------
if [ "$(id -u)" -ne 0 ]; then
    error "Please run this installer as root (e.g. sudo bash install.sh)."
    exit 1
fi

if ! command -v apt-get >/dev/null 2>&1; then
    error "Unsupported OS: apt-get not found. This installer supports Debian, Ubuntu, Armbian, and Raspberry Pi OS."
    exit 1
fi

if [ ! -r /dev/tty ]; then
    error "No interactive terminal (/dev/tty) available for setup wizard."
    exit 1
fi

ARCH="$(dpkg --print-architecture)"
info "Detected architecture: ${ARCH}"

# Locate source directory (local git clone vs curl | sudo bash)
SCRIPT_SRC=""
if [ -n "${BASH_SOURCE[0]:-}" ] && [ -f "${BASH_SOURCE[0]}" ]; then
    CANDIDATE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    if [ -d "${CANDIDATE_DIR}/scripts" ] && [ -d "${CANDIDATE_DIR}/config" ]; then
        SCRIPT_SRC="$CANDIDATE_DIR"
    fi
fi

if [ -z "$SCRIPT_SRC" ]; then
    info "Downloading latest ez-wall-display release from GitHub..."
    TMP_DIR="$(mktemp -d)"
    if ! command -v curl >/dev/null 2>&1; then
        apt-get update -qq
        DEBIAN_FRONTEND=noninteractive apt-get install -y -qq curl ca-certificates tar
    fi
    curl -fsSL "$REPO_TARBALL_URL" -o "${TMP_DIR}/repo.tar.gz"
    tar -xzf "${TMP_DIR}/repo.tar.gz" -C "$TMP_DIR"
    SCRIPT_SRC="$(find "$TMP_DIR" -maxdepth 1 -type d -name 'ez-wall-display-*' | head -n 1)"
    if [ -z "$SCRIPT_SRC" ] || [ ! -d "${SCRIPT_SRC}/scripts" ]; then
        error "Failed to extract ez-wall-display repository archive."
        exit 1
    fi
    success "Repository downloaded."
else
    info "Using local source directory: ${SCRIPT_SRC}"
fi

# -----------------------------------------------------------------------------
# 2. Interactive setup wizard
# -----------------------------------------------------------------------------
echo ""
echo -e "${BOLD}=== Configuration Wizard ===${RESET}"
echo ""

while true; do
    HA_URL="$(prompt "Home Assistant URL (e.g. http://192.168.1.10:8123)")"
    HA_URL="${HA_URL%/}"
    if [[ "$HA_URL" =~ ^https?://.+ ]]; then
        break
    fi
    warn "URL must start with http:// or https://"
done

HA_DASHBOARD_PATH="$(prompt "Default dashboard path (optional, e.g. /lovelace/0 or blank for default)" "")"
if [ -n "$HA_DASHBOARD_PATH" ] && [[ "$HA_DASHBOARD_PATH" != /* ]]; then
    HA_DASHBOARD_PATH="/$HA_DASHBOARD_PATH"
fi

DEVICE_NAME="$(prompt "Friendly device name" "Wall Display")"
DEFAULT_SLUG="$(sanitize_slug "$DEVICE_NAME")"
DEFAULT_SLUG="${DEFAULT_SLUG:-wall_display}"
DEVICE_SLUG="$(prompt "Device ID / slug (lowercase, letters/numbers/_)" "$DEFAULT_SLUG")"
DEVICE_SLUG="$(sanitize_slug "$DEVICE_SLUG")"
DEVICE_SLUG="${DEVICE_SLUG:-wall_display}"

echo ""
echo "Screen orientation:"
echo "  1) normal (0°)"
echo "  2) 90 (90° clockwise)"
echo "  3) 180 (upside down)"
echo "  4) 270 (270° clockwise)"
ROT_CHOICE="$(prompt "Choose orientation (1-4)" "1")"
case "$ROT_CHOICE" in
    2) SCREEN_ROTATION="90" ;;
    3) SCREEN_ROTATION="180" ;;
    4) SCREEN_ROTATION="270" ;;
    *) SCREEN_ROTATION="normal" ;;
esac

# Browser Mod Screen Manager
ENABLE_SCREEN_MANAGER="false"
HA_TOKEN=""
BROWSER_MOD_ID="$DEVICE_SLUG"
SCREEN_ENTITY="light.browser_mod_${DEVICE_SLUG}_screen"
SCREEN_TIMEOUT="60"

echo ""
if prompt_yn "Enable Browser Mod Screen Manager (touch-to-wake, popup auto-close, universal auto-off)?" "Y"; then
    ENABLE_SCREEN_MANAGER="true"
    HA_TOKEN="$(prompt_secret "Home Assistant Long-Lived Access Token (Profile -> Security)")"
    BROWSER_MOD_ID="$(prompt "Browser Mod device ID (can be updated later via ez-wall-reconfigure)" "$DEVICE_SLUG")"
    CLEAN_BM_ENTITY="$(echo "$BROWSER_MOD_ID" | tr '[:upper:]' '[:lower:]' | sed -E 's/[^a-z0-9]+/_/g; s/^_+|_+$//g')"
    SCREEN_ENTITY="$(prompt "Browser Mod screen light entity" "light.browser_mod_${CLEAN_BM_ENTITY}_screen")"
    while true; do
        SCREEN_TIMEOUT="$(prompt "Auto screen-off timeout in seconds" "60")"
        if [[ "$SCREEN_TIMEOUT" =~ ^[0-9]+$ ]] && [ "$SCREEN_TIMEOUT" -ge 5 ]; then
            break
        fi
        warn "Enter a number >= 5."
    done
fi

# MQTT Auto-Discovery
ENABLE_MQTT="false"
MQTT_HOST=""
MQTT_PORT="1883"
MQTT_USER=""
MQTT_PASS=""
MQTT_DISCOVERY_PREFIX="homeassistant"

echo ""
if prompt_yn "Enable MQTT monitoring & remote reboot/shutdown (with HA Auto-Discovery)?" "Y"; then
    ENABLE_MQTT="true"
    MQTT_HOST="$(prompt "MQTT Broker IP / hostname (e.g. 192.168.1.10)")"
    MQTT_PORT="$(prompt "MQTT Broker port" "1883")"
    MQTT_USER="$(prompt "MQTT Username (blank if anonymous)" "")"
    if [ -n "$MQTT_USER" ]; then
        MQTT_PASS="$(prompt_secret "MQTT Password")"
    fi
    MQTT_DISCOVERY_PREFIX="$(prompt "HA MQTT discovery prefix" "homeassistant")"
fi

# Plymouth silent boot splash
ENABLE_PLYMOUTH="false"
echo ""
if prompt_yn "Enable silent boot & Home Assistant splash logo (Plymouth)?" "Y"; then
    ENABLE_PLYMOUTH="true"
fi

echo ""
echo -e "${BOLD}=== Summary ===${RESET}"
echo "  Home Assistant URL : ${HA_URL}${HA_DASHBOARD_PATH}"
echo "  Device             : ${DEVICE_NAME} (${DEVICE_SLUG})"
echo "  Screen Rotation    : ${SCREEN_ROTATION}"
echo "  Screen Manager     : ${ENABLE_SCREEN_MANAGER} (timeout: ${SCREEN_TIMEOUT}s, entity: ${SCREEN_ENTITY})"
echo "  MQTT Auto-Discovery: ${ENABLE_MQTT} (${MQTT_HOST:-disabled}:${MQTT_PORT})"
echo "  Plymouth Splash    : ${ENABLE_PLYMOUTH}"
echo ""
if ! prompt_yn "Proceed with installation?" "Y"; then
    warn "Installation cancelled."
    exit 0
fi

# -----------------------------------------------------------------------------
# 3. Install required packages
# -----------------------------------------------------------------------------
echo ""
info "Updating package lists..."
apt-get update

CHROME_PKG="chromium"
if ! apt-cache show chromium >/dev/null 2>&1; then
    if apt-cache show chromium-browser >/dev/null 2>&1; then
        CHROME_PKG="chromium-browser"
    else
        warn "Neither 'chromium' nor 'chromium-browser' found in APT cache; attempting 'chromium'."
    fi
fi

PACKAGES=(
    sway
    swaybg
    xwayland
    "$CHROME_PKG"
    pipewire
    pipewire-pulse
    pipewire-alsa
    wireplumber
    fonts-noto-color-emoji
    curl
    jq
    sudo
    python3
    python3-psutil
    python3-paho-mqtt
)

if [ "$ENABLE_PLYMOUTH" = "true" ]; then
    PACKAGES+=(plymouth plymouth-themes)
fi

info "Installing packages: ${PACKAGES[*]}"
DEBIAN_FRONTEND=noninteractive apt-get install -y "${PACKAGES[@]}"
success "Packages installed."

# -----------------------------------------------------------------------------
# 4. Create dedicated 'display' user & autologin
# -----------------------------------------------------------------------------
if ! id "$DISPLAY_USER" >/dev/null 2>&1; then
    info "Creating user '${DISPLAY_USER}'..."
    useradd -m -s /bin/bash "$DISPLAY_USER"
    passwd -l "$DISPLAY_USER" >/dev/null 2>&1 || true
fi

for grp in video audio input render tty; do
    if getent group "$grp" >/dev/null 2>&1; then
        usermod -aG "$grp" "$DISPLAY_USER"
    fi
done

DISPLAY_HOME="$(getent passwd "$DISPLAY_USER" | cut -d: -f6)"
touch "${DISPLAY_HOME}/.hushlogin"
chown "${DISPLAY_USER}:${DISPLAY_USER}" "${DISPLAY_HOME}/.hushlogin"

cat > "${DISPLAY_HOME}/.bash_profile" <<'EOF'
if [ -z "${WAYLAND_DISPLAY:-}" ] && [ -n "${XDG_VTNR:-}" ] && [ "$XDG_VTNR" -eq 1 ]; then
    mkdir -p "$HOME/.cache"
    export XDG_RUNTIME_DIR="/run/user/$(id -u)"
    export DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$(id -u)/bus"
    export MOZ_ENABLE_WAYLAND=1
    exec sway > "$HOME/.cache/sway.log" 2>&1
fi
EOF
chown "${DISPLAY_USER}:${DISPLAY_USER}" "${DISPLAY_HOME}/.bash_profile"

mkdir -p /etc/systemd/system/getty@tty1.service.d
cat > /etc/systemd/system/getty@tty1.service.d/override.conf <<EOF
[Service]
ExecStart=
ExecStart=-/sbin/agetty --autologin ${DISPLAY_USER} --noclear %I \$TERM
EOF
success "Configured autologin on tty1 for '${DISPLAY_USER}'."

# -----------------------------------------------------------------------------
# 5. Deploy files & configuration
# -----------------------------------------------------------------------------
info "Deploying ez-wall-display to ${INSTALL_DIR}..."
mkdir -p "${INSTALL_DIR}/scripts" "${INSTALL_DIR}/config/plymouth" "${INSTALL_DIR}/assets" "$CONFIG_DIR"

cp "${SCRIPT_SRC}/scripts/launch-chromium.sh" "${INSTALL_DIR}/scripts/"
cp "${SCRIPT_SRC}/scripts/screen_manager.py" "${INSTALL_DIR}/scripts/"
cp "${SCRIPT_SRC}/scripts/mqtt_monitor.py" "${INSTALL_DIR}/scripts/"
cp "${SCRIPT_SRC}/scripts/power-control.sh" /usr/local/bin/ez-wall-power
cp "${SCRIPT_SRC}/config/sway.config" "${INSTALL_DIR}/config/"
cp "${SCRIPT_SRC}/config/51-disable-suspend.conf" "${INSTALL_DIR}/config/"
cp "${SCRIPT_SRC}/config/default-wifi-powersave-off.conf" "${INSTALL_DIR}/config/"
cp "${SCRIPT_SRC}/config/plymouth/ha-splash.plymouth" "${INSTALL_DIR}/config/plymouth/"
cp "${SCRIPT_SRC}/config/plymouth/ha-splash.script" "${INSTALL_DIR}/config/plymouth/"
if [ -f "${SCRIPT_SRC}/assets/ha-logo.png" ]; then
    cp "${SCRIPT_SRC}/assets/ha-logo.png" "${INSTALL_DIR}/assets/"
fi
cp "${SCRIPT_SRC}/reconfigure.sh" "${INSTALL_DIR}/reconfigure.sh"
cp "${SCRIPT_SRC}/uninstall.sh" "${INSTALL_DIR}/uninstall.sh"

chmod 755 "${INSTALL_DIR}/scripts/launch-chromium.sh" \
          "${INSTALL_DIR}/scripts/screen_manager.py" \
          "${INSTALL_DIR}/scripts/mqtt_monitor.py" \
          "${INSTALL_DIR}/reconfigure.sh" \
          "${INSTALL_DIR}/uninstall.sh" \
          /usr/local/bin/ez-wall-power
chown root:root /usr/local/bin/ez-wall-power

ln -sf "${INSTALL_DIR}/reconfigure.sh" /usr/local/bin/ez-wall-reconfigure
ln -sf "${INSTALL_DIR}/uninstall.sh" /usr/local/bin/ez-wall-uninstall

# Write config.env (readable by root and display group only)
{
    echo "# ez-wall-display configuration (generated by install.sh)"
    write_env_line "HA_URL" "$HA_URL"
    write_env_line "HA_DASHBOARD_PATH" "$HA_DASHBOARD_PATH"
    write_env_line "DEVICE_NAME" "$DEVICE_NAME"
    write_env_line "DEVICE_SLUG" "$DEVICE_SLUG"
    write_env_line "SCREEN_ROTATION" "$SCREEN_ROTATION"
    write_env_line "ENABLE_SCREEN_MANAGER" "$ENABLE_SCREEN_MANAGER"
    write_env_line "HA_TOKEN" "$HA_TOKEN"
    write_env_line "BROWSER_MOD_ID" "$BROWSER_MOD_ID"
    write_env_line "SCREEN_ENTITY" "$SCREEN_ENTITY"
    write_env_line "SCREEN_TIMEOUT" "$SCREEN_TIMEOUT"
    write_env_line "ENABLE_MQTT" "$ENABLE_MQTT"
    write_env_line "MQTT_HOST" "$MQTT_HOST"
    write_env_line "MQTT_PORT" "$MQTT_PORT"
    write_env_line "MQTT_USER" "$MQTT_USER"
    write_env_line "MQTT_PASS" "$MQTT_PASS"
    write_env_line "MQTT_DISCOVERY_PREFIX" "$MQTT_DISCOVERY_PREFIX"
    write_env_line "ENABLE_PLYMOUTH" "$ENABLE_PLYMOUTH"
} > "$CONFIG_FILE"
chown root:"$DISPLAY_USER" "$CONFIG_FILE"
chmod 640 "$CONFIG_FILE"

# Sway config
mkdir -p "${DISPLAY_HOME}/.config/sway"
sed "s/__SCREEN_ROTATION__/${SCREEN_ROTATION}/g" "${INSTALL_DIR}/config/sway.config" > "${DISPLAY_HOME}/.config/sway/config"

# WirePlumber HDMI anti-suspend rule
mkdir -p "${DISPLAY_HOME}/.config/wireplumber/wireplumber.conf.d"
cp "${INSTALL_DIR}/config/51-disable-suspend.conf" "${DISPLAY_HOME}/.config/wireplumber/wireplumber.conf.d/51-disable-suspend.conf"
chown -R "${DISPLAY_USER}:${DISPLAY_USER}" "${DISPLAY_HOME}/.config"

# NetworkManager Wi-Fi powersave off (improves stability on mesh networks)
if [ -d /etc/NetworkManager/conf.d ]; then
    cp "${INSTALL_DIR}/config/default-wifi-powersave-off.conf" /etc/NetworkManager/conf.d/99-ez-wall-wifi-powersave-off.conf
    success "Disabled Wi-Fi power saving in NetworkManager."
fi

# Restricted sudoers entry for MQTT reboot/shutdown helper
SUDOERS_TMP="$(mktemp)"
echo "${DISPLAY_USER} ALL=(root) NOPASSWD: /usr/local/bin/ez-wall-power" > "$SUDOERS_TMP"
chmod 440 "$SUDOERS_TMP"
if visudo -cf "$SUDOERS_TMP" >/dev/null 2>&1; then
    mv "$SUDOERS_TMP" /etc/sudoers.d/ez-wall-display
    chmod 440 /etc/sudoers.d/ez-wall-display
    chown root:root /etc/sudoers.d/ez-wall-display
else
    rm -f "$SUDOERS_TMP"
    warn "visudo validation failed; skipping sudoers rule."
fi

# -----------------------------------------------------------------------------
# 6. Install systemd services
# -----------------------------------------------------------------------------
cat > /etc/systemd/system/ez-wall-screen.service <<EOF
[Unit]
Description=ez-wall-display Screen Manager (Touch-to-Wake & Auto-Off)
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=${DISPLAY_USER}
Group=${DISPLAY_USER}
ExecStart=/usr/bin/python3 -u ${INSTALL_DIR}/scripts/screen_manager.py
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF

cat > /etc/systemd/system/ez-wall-mqtt.service <<EOF
[Unit]
Description=ez-wall-display MQTT Telemetry & HA Auto-Discovery
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=${DISPLAY_USER}
Group=${DISPLAY_USER}
ExecStart=/usr/bin/python3 -u ${INSTALL_DIR}/scripts/mqtt_monitor.py
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload

if [ "$ENABLE_SCREEN_MANAGER" = "true" ]; then
    systemctl enable ez-wall-screen.service
    success "Enabled ez-wall-screen.service."
else
    systemctl disable ez-wall-screen.service >/dev/null 2>&1 || true
fi

if [ "$ENABLE_MQTT" = "true" ]; then
    systemctl enable ez-wall-mqtt.service
    success "Enabled ez-wall-mqtt.service."
else
    systemctl disable ez-wall-mqtt.service >/dev/null 2>&1 || true
fi

# -----------------------------------------------------------------------------
# 7. Configure Plymouth silent boot splash
# -----------------------------------------------------------------------------
configure_armbian_boot() {
    local env_file="/boot/armbianEnv.txt"
    cp "$env_file" "${env_file}.ez-wall.bak"

    # Update or append key=value cleanly
    set_kv() {
        local key="$1"
        local val="$2"
        if grep -q "^${key}=" "$env_file"; then
            sed -i "s|^${key}=.*|${key}=${val}|" "$env_file"
        else
            echo "${key}=${val}" >> "$env_file"
        fi
    }

    set_kv "verbosity" "0"
    set_kv "bootlogo" "true"
    set_kv "console" "display"
    set_kv "extraargs" "systemd.show_status=false quiet splash vt.global_cursor_default=0 loglevel=0"
    success "Configured Armbian bootloader (${env_file}). Backup saved."
}

configure_rpi_cmdline() {
    local cmd_file="$1"
    cp "$cmd_file" "${cmd_file}.ez-wall.bak"
    local line
    line="$(tr -d '\n' < "$cmd_file")"
    for param in "quiet" "splash" "plymouth.ignore-serial-consoles" "loglevel=0" "vt.global_cursor_default=0" "systemd.show_status=false"; do
        case " $line " in
            *" $param "*) ;;
            *) line="${line} ${param}" ;;
        esac
    done
    printf "%s\n" "$line" > "$cmd_file"
    success "Configured Raspberry Pi cmdline (${cmd_file}). Backup saved."
}

configure_grub() {
    local grub_file="/etc/default/grub"
    cp "$grub_file" "${grub_file}.ez-wall.bak"
    if grep -q '^GRUB_CMDLINE_LINUX_DEFAULT=' "$grub_file"; then
        local current
        current="$(grep '^GRUB_CMDLINE_LINUX_DEFAULT=' "$grub_file" | head -n 1 | cut -d= -f2- | tr -d '"')"
        for param in "quiet" "splash" "loglevel=0" "vt.global_cursor_default=0" "systemd.show_status=false"; do
            case " $current " in
                *" $param "*) ;;
                *) current="${current} ${param}" ;;
            esac
        done
        sed -i "s|^GRUB_CMDLINE_LINUX_DEFAULT=.*|GRUB_CMDLINE_LINUX_DEFAULT=\"${current}\"|" "$grub_file"
    else
        echo 'GRUB_CMDLINE_LINUX_DEFAULT="quiet splash loglevel=0 vt.global_cursor_default=0 systemd.show_status=false"' >> "$grub_file"
    fi
    if command -v update-grub >/dev/null 2>&1; then
        update-grub
    fi
    success "Configured GRUB bootloader (${grub_file}). Backup saved."
}

if [ "$ENABLE_PLYMOUTH" = "true" ]; then
    info "Installing Plymouth theme 'ha-splash'..."
    mkdir -p /usr/share/plymouth/themes/ha-splash
    cp "${INSTALL_DIR}/config/plymouth/ha-splash.plymouth" /usr/share/plymouth/themes/ha-splash/
    cp "${INSTALL_DIR}/config/plymouth/ha-splash.script" /usr/share/plymouth/themes/ha-splash/
    if [ -f "${INSTALL_DIR}/assets/ha-logo.png" ]; then
        cp "${INSTALL_DIR}/assets/ha-logo.png" /usr/share/plymouth/themes/ha-splash/
    fi

    if command -v plymouth-set-default-theme >/dev/null 2>&1; then
        plymouth-set-default-theme -R ha-splash || warn "plymouth-set-default-theme returned a warning; continuing."
    fi

    if [ -f /boot/armbianEnv.txt ]; then
        configure_armbian_boot
    elif [ -f /boot/firmware/cmdline.txt ]; then
        configure_rpi_cmdline /boot/firmware/cmdline.txt
    elif [ -f /boot/cmdline.txt ]; then
        configure_rpi_cmdline /boot/cmdline.txt
    elif [ -f /etc/default/grub ]; then
        configure_grub
    else
        warn "Could not detect bootloader config; Plymouth theme installed but boot flags were not modified."
    fi
fi

# Flush all filesystem buffers to disk (especially important on SD cards)
sync

echo ""
echo -e "${BOLD}${GREEN}==============================================================${RESET}"
echo -e "${BOLD}${GREEN}  ez-wall-display installation complete!${RESET}"
echo -e "${BOLD}${GREEN}==============================================================${RESET}"
echo ""
echo "Next steps:"
echo "  1. Reboot to start the kiosk:  sudo reboot"
echo "  2. On first boot, log into Home Assistant once with a mouse/keyboard"
echo "     (enable 'Keep me logged in' — recommended: use a dedicated non-admin HA user)."
echo "  3. If using Browser Mod, match your device ID & screen entity with:"
echo "     sudo ez-wall-reconfigure"
echo "  4. To remove everything cleanly later:"
echo "     sudo ez-wall-uninstall"
echo ""

if prompt_yn "Reboot now?" "Y"; then
    info "Rebooting..."
    sync
    reboot
fi
