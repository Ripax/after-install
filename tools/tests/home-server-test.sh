#!/usr/bin/env bash
set -euo pipefail

script=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)/bash/bin/home_server
temp=$(mktemp -d)
trap 'rm -rf -- "$temp"' EXIT
mkdir -p "$temp/bin" "$temp/run/systemd/system"
export TEST_ROOT=$temp

sed -e "s|/etc/systemd/logind.conf.d|$temp/etc/systemd/logind.conf.d|g" \
    -e "s|/etc/os-release|$temp/os-release|g" \
    -e "s|/run/systemd/system|$temp/run/systemd/system|g" \
    -e 's/\$EUID -ne 0/0 -ne 0/' \
    "$script" > "$temp/script"
if grep -Eq '(^CONFIG="/etc/|mkdir -p /etc/|\[\[ ! -d /run/systemd/system|\[\[ -r /etc/os-release|\. /etc/os-release)' "$temp/script"; then
    echo 'Fixture still references a live system path.' >&2
    exit 1
fi

cat > "$temp/bin/systemctl" <<'EOF'
#!/bin/bash
printf 'systemctl %s\n' "$*" >> "$TEST_ROOT/calls"
case "$*" in
    'show --property=Version --value') [[ ${MOCK_MANAGER_ERROR:-0} == 0 ]] ;;
    'show --property=LoadState --value systemd-logind.service')
        [[ ${MOCK_SHOW_ERROR:-0} == 0 ]] || exit 1
        if [[ -e $TEST_ROOT/installed ]]; then printf 'loaded\n'; else printf '%s\n' "${MOCK_LOAD:-loaded}"; fi ;;
    'show --property=ActiveState --value systemd-logind.service') printf '%s\n' "${MOCK_ACTIVE:-active}" ;;
    'start systemd-logind.service') [[ ${MOCK_START_FAIL:-0} == 0 ]] && touch "$TEST_ROOT/started" ;;
    'is-active --quiet systemd-logind.service') [[ -e $TEST_ROOT/started && ${MOCK_ACTIVE_FAIL:-0} == 0 ]] ;;
    'enable --now '*) [[ ${MOCK_SERVICE_FAIL:-0} == 0 ]] ;;
    'is-active '*) printf '%s\n' "${MOCK_SERVICE_ACTIVE:-active}"; [[ ${MOCK_SERVICE_ACTIVE:-active} == active ]] ;;
    'is-enabled '*) printf '%s\n' "${MOCK_SERVICE_ENABLED:-enabled}"; [[ ${MOCK_SERVICE_ENABLED:-enabled} == enabled ]] ;;
    'mask '*|'unmask '*) printf 'mock-state\n' ;;
    *) exit 99 ;;
esac
EOF
cat > "$temp/bin/pacman" <<'EOF'
#!/bin/bash
printf 'pacman %s\n' "$*" >> "$TEST_ROOT/calls"
case "$*" in
    '-Qq') [[ ${MOCK_DB_FAIL:-0} == 0 ]] ;;
    '-Qq systemd') [[ ${MOCK_PACKAGE:-installed} == installed ]] ;;
    '-S --needed -- systemd')
        [[ ${MOCK_INSTALL_FAIL:-0} == 0 ]] || exit 1
        touch "$TEST_ROOT/installed"
        if [[ ${MOCK_INSTALL_SYSTEMCTL:-0} == 1 ]]; then /bin/ln -s systemctl-mock "$TEST_ROOT/bin/systemctl"; fi ;;
    '-Qq '*)
        package=$2
        [[ ,${MOCK_APPS_INSTALLED:-}, == *",$package,"* || -e $TEST_ROOT/app-packages/$package ]] ;;
    '-Si -- '*) [[ $3 != "${MOCK_UNAVAILABLE:-prowlarr}" ]] ;;
    '-S --needed -- '*)
        [[ $4 != "${MOCK_APP_INSTALL_FAIL:-none}" ]] || exit 1
        [[ $4 == "${MOCK_APP_VERIFY_FAIL:-none}" ]] || touch "$TEST_ROOT/app-packages/$4" ;;
    *) exit 99 ;;
esac
EOF
cat > "$temp/bin/ip" <<'EOF'
#!/bin/bash
[[ ${MOCK_NO_ADDRESS:-0} == 0 ]] || exit 0
printf '%s\n' '2: eth0    inet 192.168.1.10/24 brd 192.168.1.255 scope global eth0' '3: wlan0    inet 10.0.0.2/24 scope global wlan0'
EOF
cat > "$temp/bin/ss" <<'EOF'
#!/bin/bash
printf '%s\n' 'State Recv-Q Send-Q Local Address:Port Peer Address:Port' 'LISTEN 0 128 127.0.0.1:8080 0.0.0.0:*'
EOF
cat > "$temp/bin/nmcli" <<'EOF'
#!/bin/bash
printf 'nmcli' >> "$TEST_ROOT/calls"
printf ' <%s>' "$@" >> "$TEST_ROOT/calls"
printf '\n' >> "$TEST_ROOT/calls"
[[ ${MOCK_NM_FAIL:-0} == 0 ]]
EOF
chmod +x "$temp/bin/systemctl" "$temp/bin/pacman" "$temp/bin/ip" "$temp/bin/ss" "$temp/bin/nmcli"
cp "$temp/bin/systemctl" "$temp/bin/systemctl-mock"
for command in mkdir cat rm touch uptime; do ln -s "$(command -v "$command")" "$temp/bin/$command"; done
printf 'ID=arch\n' > "$temp/os-release"

run_case() {
    local input=$1
    shift
    : > "$temp/calls"
    /bin/rm -f "$temp/installed" "$temp/started"
    /bin/rm -rf "$temp/app-packages"
    mkdir -p "$temp/app-packages"
    printf '%b' "$input" | env PATH="$temp/bin" "$@" /bin/bash "$temp/script" > "$temp/output" 2>&1
}

assert_output() { grep -Fq -- "$1" "$temp/output" || { cat "$temp/output" >&2; exit 1; }; }
assert_call() { grep -Fq -- "$1" "$temp/calls" || { cat "$temp/calls" >&2; exit 1; }; }
assert_no_call() { ! grep -Fq -- "$1" "$temp/calls" || { cat "$temp/calls" >&2; exit 1; }; }

run_case '1\n1\n3\n2\n4\n'
assert_call 'systemctl mask sleep.target'
[[ $(grep -c '^systemctl mask ' "$temp/calls") == 2 ]]
assert_call 'systemctl unmask sleep.target'
assert_output 'HandleLidSwitch=ignore'
assert_output 'IPv4: 192.168.1.10 (eth0)'
assert_output 'IPv4: 10.0.0.2 (wlan0)'
assert_output '127.0.0.1:8080'
assert_output 'Jellyfin: http://192.168.1.10:8096/'
assert_output 'Transmission: http://10.0.0.2:9091/'
assert_output 'default candidates only, not verified endpoints'
assert_output 'smb.service                    active=active enabled=enabled'
assert_output 'transmission-daemon.service    active=active enabled=enabled'
[[ ! -e $temp/etc/systemd/logind.conf.d/99-home-server.conf ]]
assert_no_call 'pacman '
assert_no_call 'systemctl start'

run_case '5\neth0\n192.168.1.10/24\n192.168.1.1\n192.168.1.1,1.1.1.1\ny\n4\n'
assert_call 'nmcli <connection> <add> <type> <ethernet> <ifname> <eth0>'
assert_call '<connection.autoconnect> <no> <ipv4.method> <manual> <ipv4.addresses> <192.168.1.10/24>'
assert_call '<ipv4.gateway> <192.168.1.1> <ipv4.dns> <192.168.1.1,1.1.1.1>'
assert_output 'created but not activated'
assert_output 'Restore Default Mode does not remove this profile.'
assert_no_call 'nmcli <connection> <up>'
assert_no_call 'systemctl '

run_case '5\neth0\n192.168.1.10/24\n192.168.1.1\n1.1.1.1\nn\n4\n'
assert_output 'No network configuration changed.'
assert_no_call 'nmcli '

run_case '5\neth0\n192.168.1.10\n192.168.1.1\n1.1.1.1\n4\n'
assert_output 'address with prefix'
assert_no_call 'nmcli '

run_case '5\neth0\n'
assert_no_call 'nmcli '

run_case '5\neth0\n192.168.1.10/24\n192.168.1.1\n1.1.1.1\ny\n4\n' MOCK_NM_FAIL=1
assert_output 'Could not create the static profile'
assert_no_call 'nmcli <connection> <up>'

run_case '3\n4\n' MOCK_NO_ADDRESS=1
assert_output 'No active global IPv4 address found'

run_case '6\nn\n4\n'
assert_output 'Application installation declined'
assert_no_call 'pacman -S '
assert_no_call 'systemctl enable'

run_case '6\n'
assert_output 'Application installation declined'
assert_no_call 'pacman -S '

run_case '6\ny\n4\n' MOCK_APPS_INSTALLED=samba
assert_output 'samba: already installed'
assert_no_call 'pacman -S --needed -- samba'
assert_call 'pacman -S --needed -- jellyfin-server'
assert_call 'pacman -S --needed -- jellyfin-web'
assert_call 'pacman -S --needed -- adguardhome'
assert_call 'pacman -S --needed -- transmission-cli'
assert_output 'prowlarr: unavailable in configured repositories'
assert_output 'https://aur.archlinux.org/prowlarr.git'
assert_output 'review the PKGBUILD'
assert_output 'Some packages were not installed or verified'
assert_no_call 'systemctl enable'
assert_no_call 'nmcli '

run_case '6\ny\n4\n' MOCK_UNAVAILABLE=none MOCK_APP_INSTALL_FAIL=jellyfin-server MOCK_APP_VERIFY_FAIL=adguardhome
assert_output 'jellyfin-server: installation failed'
assert_output 'adguardhome: package state could not be verified'
assert_output 'transmission-cli: installed'
assert_output 'Some packages were not installed or verified'
assert_no_call 'systemctl enable'

run_case '6\ny\n4\n' MOCK_UNAVAILABLE=none
assert_output 'All requested packages are installed'
assert_no_call 'systemctl enable'

run_case '6\ny\n4\n' MOCK_DB_FAIL=1
assert_output 'Cannot query the pacman package database'
assert_no_call 'pacman -S '

run_case '7\n4\n' MOCK_APPS_INSTALLED=adguardhome
assert_output 'Service activation declined'
assert_no_call 'systemctl enable'

run_case '7\n4\nPRIVATE\nn\n4\n' MOCK_APPS_INSTALLED=adguardhome
assert_output 'Service activation declined'
assert_no_call 'systemctl enable'

run_case '7\n4\nPRIVATE\ny\n4\n' MOCK_APPS_INSTALLED=adguardhome
assert_call 'systemctl enable --now adguardhome.service'
assert_call 'systemctl is-active adguardhome.service'
assert_call 'systemctl is-enabled adguardhome.service'
assert_output 'adguardhome.service: active=active, enabled=enabled'
assert_output 'may conflict with an existing resolver'
assert_no_call 'nmcli '

run_case '7\n5\nPRIVATE\ny\n4\n' MOCK_APPS_INSTALLED=transmission-cli MOCK_SERVICE_FAIL=1 MOCK_SERVICE_ACTIVE=failed
assert_output 'enable/start failed; it may be partially enabled or running'
assert_output 'transmission-daemon.service: active=failed, enabled=enabled'
assert_output 'No automatic rollback was attempted'

run_case '7\n1\nPRIVATE\ny\n7\n2\nPRIVATE\ny\n7\n3\nPRIVATE\ny\n4\n' MOCK_APPS_INSTALLED=samba,jellyfin-server,prowlarr
assert_call 'systemctl enable --now smb.service'
assert_call 'systemctl enable --now jellyfin.service'
assert_call 'systemctl enable --now prowlarr.service'

run_case '7\n2\nPRIVATE\ny\n4\n' MOCK_APPS_INSTALLED=jellyfin-server MOCK_SERVICE_ENABLED=disabled
assert_output 'jellyfin.service: active=active, enabled=disabled'
assert_output 'No automatic rollback was attempted'

run_case '7\n2\nPRIVATE\ny\n4\n' MOCK_APPS_INSTALLED=jellyfin-server MOCK_MANAGER_ERROR=1
assert_output 'Cannot contact the systemd system manager'
assert_no_call 'systemctl enable'

run_case '7\n3\nPRIVATE\ny\n4\n'
assert_output 'prowlarr is not installed'
assert_no_call 'systemctl enable'

/bin/mv "$temp/bin/nmcli" "$temp/nmcli"
run_case '5\n4\n'
assert_output 'NetworkManager and nmcli are required'
assert_no_call 'nmcli '
/bin/mv "$temp/nmcli" "$temp/bin/nmcli"

run_case '1\nn\n4\n' MOCK_ACTIVE=inactive
assert_output 'installed but inactive'
assert_no_call 'systemctl start'
assert_no_call 'systemctl mask'
assert_no_call 'pacman '

run_case '1\ny\n4\n' MOCK_ACTIVE=failed
assert_call 'systemctl start systemd-logind.service'
assert_call 'systemctl is-active --quiet systemd-logind.service'
assert_call 'systemctl mask sleep.target'
assert_no_call 'systemctl enable'
assert_no_call 'systemctl restart'

run_case '1\ny\n4\n' MOCK_ACTIVE=inactive MOCK_START_FAIL=1
assert_output 'did not start successfully'
assert_no_call 'systemctl mask'

run_case '1\ny\n4\n' MOCK_ACTIVE=inactive MOCK_ACTIVE_FAIL=1
assert_output 'did not start successfully'
assert_no_call 'systemctl mask'

run_case '1\n4\n' MOCK_LOAD=masked
assert_output 'load state: masked'
assert_no_call 'pacman '
assert_no_call 'systemctl start'

run_case '1\n4\n' MOCK_ACTIVE=activating
assert_output 'state activating'
assert_no_call 'systemctl start'

run_case '1\n4\n' MOCK_SHOW_ERROR=1
assert_output 'Cannot inspect systemd-logind.service'
assert_no_call 'pacman '

run_case '1\n4\n' MOCK_LOAD=not-found MOCK_PACKAGE=installed
assert_output 'already installed'
assert_no_call 'pacman -S'

run_case '1\nn\n4\n' MOCK_LOAD=not-found MOCK_PACKAGE=missing
assert_output 'Installation declined'
assert_no_call 'pacman -S'
assert_no_call 'systemctl mask'

run_case '1\n' MOCK_LOAD=not-found MOCK_PACKAGE=missing
assert_output 'Installation declined'
assert_no_call 'pacman -S'

run_case '1\ny\n4\n' MOCK_LOAD=not-found MOCK_PACKAGE=missing
assert_call 'pacman -S --needed -- systemd'
assert_call 'systemctl mask sleep.target'
assert_output 'Package hooks may enable, start, or restart services'

run_case '1\ny\n4\n' MOCK_LOAD=not-found MOCK_PACKAGE=missing MOCK_INSTALL_FAIL=1
assert_output 'installation failed'
assert_no_call 'systemctl mask'

run_case '1\n4\n' MOCK_LOAD=not-found MOCK_DB_FAIL=1
assert_output 'Cannot query the pacman package database'
assert_no_call 'pacman -S'

printf 'ID=unknown\n' > "$temp/os-release"
run_case '6\ny\n4\n'
assert_output 'supports Arch Linux with pacman only'
assert_no_call 'pacman '
run_case '1\n4\n' MOCK_LOAD=not-found MOCK_PACKAGE=missing
assert_output 'Cannot determine a supported package installation'
assert_no_call 'pacman '
printf 'ID=arch\n' > "$temp/os-release"

/bin/rm "$temp/bin/systemctl"
run_case '1\ny\n4\n' MOCK_PACKAGE=missing MOCK_INSTALL_SYSTEMCTL=1
assert_call 'pacman -S --needed -- systemd'
assert_call 'systemctl mask sleep.target'
/bin/rm "$temp/bin/systemctl"
run_case '1\ny\n4\n' MOCK_PACKAGE=missing
assert_output 'systemctl is still unavailable after installation'
assert_no_call 'systemctl mask'
/bin/ln -s systemctl-mock "$temp/bin/systemctl"

run_case '1\n4\n' MOCK_MANAGER_ERROR=1
assert_output 'Cannot contact the systemd system manager'
assert_no_call 'pacman '
assert_no_call 'systemctl mask'

rmdir "$temp/run/systemd/system"
run_case '1\n2\n3\n4\n'
assert_output 'A running systemd system manager is required'
[[ ! -s $temp/calls ]]

run_case ''
[[ ! -s $temp/calls ]]

sed 's/\[\[ 0 -ne 0 \]\]/[[ 1 -ne 0 ]]/' "$temp/script" > "$temp/non-root-script"
if env PATH="$temp/bin" /bin/bash "$temp/non-root-script" > "$temp/output" 2>&1; then
    echo 'Non-root guard was bypassed.' >&2
    exit 1
fi
assert_output 'Run using: sudo'
echo 'Home server isolated tests passed.'