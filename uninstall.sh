#!/bin/bash
set -euo pipefail

# =============================================================================
# ez-wall-display - Clean Uninstaller
# =============================================================================

INSTALL_DIR="/opt/ez-wall-display"
CONFIG_DIR="/etc/ez-wall-display"
DISPLAY_USER="display"

if [ "$(id -u)" -ne 0 ]; then
    echo "Please run as root: sudo ez-wall-uninstall" >&2
    exit 1
fi

prompt_yn() {
    local text="$1"
    local default="${2:-N}"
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

echo "=== ez-wall-display Uninstaller ==="
echo ""
if ! prompt_yn "Stop services and remove ez-wall-display from this device?" "N"; then
    echo "Cancelled."
    exit 0
fi

# Stop and remove systemd services
for svc in ez-wall-screen.service ez-wall-mqtt.service; do
    if systemctl list-unit-files "$svc" >/dev/null 2>&1; then
        systemctl disable --now "$svc" >/dev/null 2>&1 || true
    fi
    rm -f "/etc/systemd/system/${svc}"
done

# Remove tty1 autologin override
rm -f /etc/systemd/system/getty@tty1.service.d/override.conf
rmdir /etc/systemd/system/getty@tty1.service.d 2>/dev/null || true

systemctl daemon-reload

# Remove sudoers rule, helper binaries, Wi-Fi override, install & config dirs
rm -f /etc/sudoers.d/ez-wall-display
rm -f /etc/NetworkManager/conf.d/99-ez-wall-wifi-powersave-off.conf
rm -f /usr/local/bin/ez-wall-power \
      /usr/local/bin/ez-wall-reconfigure \
      /usr/local/bin/ez-wall-uninstall
rm -rf "$INSTALL_DIR" "$CONFIG_DIR"

# Optionally remove Plymouth theme & restore bootloader backups
if [ -d /usr/share/plymouth/themes/ha-splash ]; then
    if prompt_yn "Remove Plymouth 'ha-splash' boot theme and restore bootloader backup (if found)?" "N"; then
        rm -rf /usr/share/plymouth/themes/ha-splash
        for f in /boot/armbianEnv.txt /boot/firmware/cmdline.txt /boot/cmdline.txt /etc/default/grub; do
            if [ -f "${f}.ez-wall.bak" ]; then
                mv "${f}.ez-wall.bak" "$f"
                echo "Restored ${f} from backup."
            fi
        done
        if command -v plymouth-set-default-theme >/dev/null 2>&1; then
            plymouth-set-default-theme -R details || true
        fi
        if command -v update-grub >/dev/null 2>&1 && [ -f /etc/default/grub ]; then
            update-grub || true
        fi
    fi
fi

# Optionally remove display user kiosk configs
if id "$DISPLAY_USER" >/dev/null 2>&1; then
    if prompt_yn "Remove kiosk configs (~/.config/sway, ~/.config/wireplumber, ~/.bash_profile) for '${DISPLAY_USER}'?" "N"; then
        DISPLAY_HOME="$(getent passwd "$DISPLAY_USER" | cut -d: -f6)"
        rm -rf "${DISPLAY_HOME}/.config/sway" "${DISPLAY_HOME}/.config/wireplumber/wireplumber.conf.d/51-disable-suspend.conf"
        rm -f "${DISPLAY_HOME}/.bash_profile" "${DISPLAY_HOME}/.hushlogin"
    fi
fi

sync
echo ""
echo "ez-wall-display has been removed. Reboot recommended."
