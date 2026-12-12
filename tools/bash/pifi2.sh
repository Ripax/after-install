#!/usr/bin/env bash
#This script create for auto setup Raspberry Pi 3 WiFi Router


set -eu
LC_ALL=C
export LC_ALL
umask 077

echo "This script installs packages and replaces network configuration for eth0 and wlan0."
echo "It expects Debian-style networking, hostapd, and a wired connection with local recovery access."
printf '%s' "Do you agree? [y/N] "
IFS= read -r check || exit 1
case "$check" in
    [yY] | [yY][eE][sS]) ;;
    *) echo "No changes made."; exit 1 ;;
esac

if [ "$(id -u)" != 0 ]; then
    echo "This program must be run as root. Run again as root." >&2
    exit 1
fi

for command in apt-get mktemp cp install cat rm rmdir; do
    if ! command -v "$command" >/dev/null 2>&1; then
        echo "Required command not found: $command" >&2
        exit 1
    fi
done

printf '%s' "Update the system first? [y/N] "
IFS= read -r update || exit 1
case "$update" in
    [yY] | [yY][eE][sS]) update=yes ;;
    '' | [nN] | [nN][oO]) update=no ;;
    *) echo "Invalid answer. No changes made." >&2; exit 1 ;;
esac

printf '%s' "Enter your PIFI SSID [PiFi]: "
IFS= read -r apname || exit 1
apname=${apname:-PiFi}
case "$apname" in
    *[![:print:]]*) echo "SSID must contain only printable ASCII characters." >&2; exit 1 ;;
esac
if [ "${#apname}" -gt 32 ]; then
    echo "SSID must be at most 32 bytes." >&2
    exit 1
fi

printf '%s' "Enter WiFi password (8-63 printable ASCII characters; input is visible): "
IFS= read -r appass || exit 1
case "$appass" in
    *[![:print:]]*) echo "Password must contain only printable ASCII characters." >&2; exit 1 ;;
esac
if [ "${#appass}" -lt 8 ] || [ "${#appass}" -gt 63 ]; then
    echo "Password must be 8-63 characters. No changes made." >&2
    exit 1
fi

work_dir=$(mktemp -d "${TMPDIR:-/tmp}/pifi.XXXXXXXX")
cleanup() {
    rm -f "$work_dir/hostapd.conf" "$work_dir/interfaces" "$work_dir/hostapd"
    rmdir "$work_dir"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

cat >"$work_dir/hostapd.conf" <<EOF
# WiFi access point configuration
bridge=br0
interface=wlan0
ssid=$apname
hw_mode=g
channel=6
wmm_enabled=1
macaddr_acl=0
auth_algs=1
wpa=2
wpa_passphrase=$appass
wpa_key_mgmt=WPA-PSK
rsn_pairwise=CCMP
wpa_pairwise=TKIP
EOF

cat >"$work_dir/interfaces" <<EOF
# The loopback network interface
auto lo
iface lo inet loopback
# The primary network interface
auto eth0
allow-hotplug eth0
iface eth0 inet manual
# The WiFi network interface
auto wlan0
allow-hotplug wlan0
iface wlan0 inet manual
wireless-power off
# Bridge network interface
auto br0
iface br0 inet dhcp
bridge_ports eth0 wlan0
bridge_fd 0
bridge_stp off
EOF
cat >"$work_dir/hostapd" <<EOF
RUN_DAEMON=yes
DAEMON_CONF="/etc/hostapd/hostapd.conf"
EOF
backup_dir=$(mktemp -d /etc/pifi-backup.XXXXXXXX)
echo "Backing up existing configuration to $backup_dir"
if [ -f /etc/hostapd/hostapd.conf ]; then
    cp -p /etc/hostapd/hostapd.conf "$backup_dir/hostapd.conf"
fi
if [ -f /etc/network/interfaces ]; then
    cp -p /etc/network/interfaces "$backup_dir/interfaces"
fi
if [ -f /etc/default/hostapd ]; then
    cp -p /etc/default/hostapd "$backup_dir/hostapd"
fi

if [ "$update" = yes ]; then
    echo "Updating packages..."
    apt-get update
    apt-get upgrade -y
fi
echo "Installing necessary packages..."
apt-get install -y hostapd bridge-utils

install -o root -g root -m 644 "$work_dir/interfaces" /etc/network/interfaces
install -o root -g root -m 600 "$work_dir/hostapd.conf" /etc/hostapd/hostapd.conf
install -o root -g root -m 644 "$work_dir/hostapd" /etc/default/hostapd

echo "Configuration completed. Backups are in $backup_dir."
printf '%s' "Reboot now? [y/N] "
IFS= read -r reboot_answer || exit 1
case "$reboot_answer" in
    [yY] | [yY][eE][sS]) reboot ;;
    *) echo "Reboot skipped." ;;
esac
