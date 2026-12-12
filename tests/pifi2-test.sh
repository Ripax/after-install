#!/bin/sh
set -eu

script_dir=$(unset CDPATH; cd -P "$(dirname "$0")/.." && pwd)
test_dir=$(mktemp -d "${TMPDIR:-/tmp}/pifi-test.XXXXXXXX")
cleanup() {
    rm -f "$test_dir/bin/id" "$test_dir/bin/apt-get" "$test_dir/bin/mktemp" \
        "$test_dir/bin/cp" "$test_dir/bin/install" "$test_dir/bin/reboot" \
        "$test_dir/log" "$test_dir/hostapd.conf" "$test_dir/interfaces" "$test_dir/hostapd"
    for directory in "$test_dir"/backup.*; do
        [ ! -d "$directory" ] || rmdir "$directory"
    done
    rmdir "$test_dir/bin" "$test_dir"
}
trap cleanup EXIT
mkdir "$test_dir/bin"
TEST_ROOT=$test_dir
TMPDIR=$test_dir
PATH="$test_dir/bin:$PATH"
export TEST_ROOT TMPDIR PATH

cat >"$test_dir/bin/id" <<'EOF'
#!/bin/sh
printf '0\n'
EOF
cat >"$test_dir/bin/apt-get" <<'EOF'
#!/bin/sh
printf 'apt-get %s\n' "$*" >>"$TEST_ROOT/log"
[ "${FAIL_APT:-no}" != yes ]
EOF
cat >"$test_dir/bin/mktemp" <<'EOF'
#!/bin/sh
case "$2" in
    /etc/pifi-backup.*)
        printf 'backup\n' >>"$TEST_ROOT/log"
        exec /usr/bin/mktemp -d "$TEST_ROOT/backup.XXXXXXXX" ;;
    *) exec /usr/bin/mktemp "$@" ;;
esac
EOF
cat >"$test_dir/bin/cp" <<'EOF'
#!/bin/sh
printf 'backup-copy %s\n' "$2" >>"$TEST_ROOT/log"
EOF
cat >"$test_dir/bin/install" <<'EOF'
#!/bin/sh
printf 'install %s %s\n' "$6" "$8" >>"$TEST_ROOT/log"
if [ "${FAIL_INSTALL:-}" = "$8" ]; then exit 1; fi
case "$8" in
    /etc/network/interfaces) target=interfaces ;;
    /etc/hostapd/hostapd.conf) target=hostapd.conf ;;
    /etc/default/hostapd) target=hostapd ;;
    *) exit 1 ;;
esac
exec /usr/bin/cp "$7" "$TEST_ROOT/$target"
EOF
cat >"$test_dir/bin/reboot" <<'EOF'
#!/bin/sh
printf 'reboot\n' >>"$TEST_ROOT/log"
EOF
chmod +x "$test_dir"/bin/*

run_script() {
    sh "$script_dir/tools/bash/pifi2.sh" >/dev/null 2>&1
}
assert_empty_log() {
    if [ -s "$test_dir/log" ]; then
        echo "Unexpected system operation in $1" >&2
        exit 1
    fi
}

: >"$test_dir/log"
if printf '\n' | run_script; then exit 1; fi
assert_empty_log 'blank consent'
if printf 'yes\nno\nSSID\nshort\n' | run_script; then exit 1; fi
assert_empty_log 'short password'
if printf 'yes\nno\ninvalid\tssid\n' | run_script; then exit 1; fi
assert_empty_log 'control character in SSID'
if printf 'yes\nno\n123456789012345678901234567890123\n' | run_script; then exit 1; fi
assert_empty_log 'long SSID'
if printf 'yes\nmaybe\n' | run_script; then exit 1; fi
assert_empty_log 'invalid update answer'

printf 'yes\nno\nOffice $ WiFi\npass word $!\n\n' | run_script
grep -Fx 'ssid=Office $ WiFi' "$test_dir/hostapd.conf" >/dev/null
grep -Fx 'wpa_passphrase=pass word $!' "$test_dir/hostapd.conf" >/dev/null
grep -Fx 'bridge=br0' "$test_dir/hostapd.conf" >/dev/null
grep -Fx 'install 600 /etc/hostapd/hostapd.conf' "$test_dir/log" >/dev/null
if grep -Fx reboot "$test_dir/log" >/dev/null; then exit 1; fi
first_operation=$(head -n 1 "$test_dir/log")
[ "$first_operation" = backup ]

: >"$test_dir/log"
if printf 'yes\nno\nSSID\npassword123\n' | FAIL_APT=yes run_script; then exit 1; fi
grep -Fx 'apt-get install -y hostapd bridge-utils' "$test_dir/log" >/dev/null
if grep -E '^(install |reboot$)' "$test_dir/log" >/dev/null; then exit 1; fi

: >"$test_dir/log"
if printf 'yes\nno\nSSID\npassword123\nyes\n' | FAIL_INSTALL=/etc/hostapd/hostapd.conf run_script; then exit 1; fi
grep -Fx 'install 600 /etc/hostapd/hostapd.conf' "$test_dir/log" >/dev/null
if grep -E '^(install 644 /etc/default/hostapd|reboot)$' "$test_dir/log" >/dev/null; then exit 1; fi

: >"$test_dir/log"
printf 'yes\nyes\n\npassword123\nyes\n' | run_script
grep -Fx 'ssid=PiFi' "$test_dir/hostapd.conf" >/dev/null
grep -Fx 'apt-get update' "$test_dir/log" >/dev/null
grep -Fx 'apt-get upgrade -y' "$test_dir/log" >/dev/null
grep -Fx reboot "$test_dir/log" >/dev/null

echo 'PiFi mock checks passed.'