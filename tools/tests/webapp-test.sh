#!/usr/bin/env bash
set -euo pipefail

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
temp=$(mktemp -d)
trap 'rm -rf -- "$temp"' EXIT
mkdir -p "$temp/bin" "$temp/data/applications/icons"

cat >"$temp/bin/gum" <<'EOF'
#!/usr/bin/env bash
case $1 in
  style) exit 0 ;;
  spin) printf '%s\n' "$*" >> "$XDG_DATA_HOME/spin.log" ;;
  choose)
    case "$*" in
      *'What would you like to do?'*) printf '%s\n' "${TEST_ACTION:-Create a web app}" ;;
      *'Choose an icon source'*) printf '%s\n' 'Fetch website favicon' ;;
      *'Select a launcher to remove'*)
        printf '%s\n' "$*" >"$XDG_DATA_HOME/choices"
        printf '%s\n' "${TEST_SELECTION:-Test App.desktop}" ;;
    esac ;;
  input)
    case "$*" in
      *'Name  '*) printf '%s\n' 'Test App' ;;
      *'URL   '*) printf '%s\n' 'example.com' ;;
    esac ;;
  confirm)
    printf '%s\n' "$*" >> "$XDG_DATA_HOME/confirm.log"
    [[ "$*" != *'Create another web app?'* && "$*" != *'Return to the main menu?'* && "$*" != *'Add a Hyprland shortcut'* && ${CANCEL_CONFIRM:-false} != true ]] ;;
esac
EOF
cat >"$temp/bin/curl" <<'EOF'
#!/usr/bin/env bash
while (( $# )); do
  if [[ $1 == -o ]]; then printf 'mock icon' >"$2"; exit 0; fi
  shift
done
exit 1
EOF
chmod +x "$temp/bin/gum" "$temp/bin/curl"
export PATH="$temp/bin:$PATH" XDG_DATA_HOME="$temp/data" XDG_CONFIG_HOME="$temp/config" TERM=xterm

"$root/bash/bin/webapp" 'CLI App' example.com icon.png
cli_entry="$XDG_DATA_HOME/applications/CLI App.desktop"
grep -Fq 'https://example.com' "$cli_entry"
desktop-file-validate "$cli_entry"
if "$root/bash/bin/webapp" '../invalid' example.com icon.png >/dev/null 2>&1; then
  printf 'Invalid name was accepted\n' >&2
  exit 1
fi

script -q -e -c "'$root/bash/bin/webapp'" /dev/null >/dev/null
entry="$XDG_DATA_HOME/applications/Test App.desktop"
grep -Fq 'Done! Closing in 3 seconds... -- sleep 3' "$XDG_DATA_HOME/spin.log"
if grep -Fq 'Create another web app?' "$XDG_DATA_HOME/confirm.log"; then
  printf 'Unexpected create-another prompt\n' >&2
  exit 1
fi
"$root/bash/bin/show-done" >/dev/null
grep -Fq 'Done! Press any key to close...' "$XDG_DATA_HOME/spin.log"
if "$root/bash/bin/show-done" --timeout invalid >/dev/null 2>&1; then
  printf 'Invalid completion timeout was accepted\n' >&2
  exit 1
fi
grep -Fq 'https://example.com' "$entry"
test -s "$XDG_DATA_HOME/applications/icons/Test App.png"
desktop-file-validate "$entry"

before=$(cksum "$entry")
export CANCEL_CONFIRM=true
script -q -e -c "'$root/bash/bin/webapp'" /dev/null >/dev/null
[[ $(cksum "$entry") == "$before" ]]

export TEST_ACTION='Remove a web app' TEST_SELECTION='Test App.desktop'
script -q -e -c "'$root/bash/bin/webapp'" /dev/null >/dev/null
test -f "$entry"
unset CANCEL_CONFIRM
script -q -e -c "'$root/bash/bin/webapp'" /dev/null >/dev/null
test ! -e "$entry"
test ! -e "$XDG_DATA_HOME/applications/icons/Test App.png"

printf 'shared icon' > "$XDG_DATA_HOME/applications/icons/shared.png"
"$root/bash/bin/webapp" 'Shared App' example.com shared.png
cat >"$XDG_DATA_HOME/applications/Shared Alias.desktop" <<EOF
[Desktop Entry]
Name=Shared Alias
Icon=$XDG_DATA_HOME/applications/icons/shared.png
NoDisplay=true
EOF
export TEST_SELECTION='Shared App.desktop'
script -q -e -c "'$root/bash/bin/webapp'" /dev/null >/dev/null
test ! -e "$XDG_DATA_HOME/applications/Shared App.desktop"
test -s "$XDG_DATA_HOME/applications/icons/shared.png"

printf 'external icon' > "$temp/external.png"
cat >"$XDG_DATA_HOME/applications/External App.desktop" <<EOF
[Desktop Entry]
Name=External App
Exec=launch_webapp https://example.com
Icon=$temp/external.png
EOF
export TEST_SELECTION='External App.desktop'
script -q -e -c "'$root/bash/bin/webapp'" /dev/null >/dev/null
test ! -e "$XDG_DATA_HOME/applications/External App.desktop"
test -s "$temp/external.png"

cat >"$XDG_DATA_HOME/applications/Legacy.desktop" <<'EOF'
[Desktop Entry]
Name=Legacy
Exec="/some/path/launch_webapp" https://example.com
EOF
cat >"$XDG_DATA_HOME/applications/Hidden.desktop" <<'EOF'
[Desktop Entry]
Name=Hidden
Exec=launch_webapp https://example.com
NoDisplay=true
EOF
cat >"$XDG_DATA_HOME/applications/Unrelated.desktop" <<'EOF'
[Desktop Entry]
Name=Unrelated
Exec=other_app
EOF
"$root/bash/bin/webapp" 'Custom App' example.com icon.png 'custom-command'
export TEST_SELECTION='Legacy.desktop'
script -q -e -c "'$root/bash/bin/webapp'" /dev/null >/dev/null
test ! -e "$XDG_DATA_HOME/applications/Legacy.desktop"
grep -Fq 'Custom App.desktop' "$XDG_DATA_HOME/choices"
if grep -Eq 'Hidden.desktop|Unrelated.desktop' "$XDG_DATA_HOME/choices"; then
  printf 'Removal list included an unrelated or hidden entry\n' >&2
  exit 1
fi
export TEST_SELECTION='Custom App.desktop'
script -q -e -c "'$root/bash/bin/webapp'" /dev/null >/dev/null
test ! -e "$XDG_DATA_HOME/applications/Custom App.desktop"
test -f "$XDG_DATA_HOME/applications/Hidden.desktop"
test -f "$XDG_DATA_HOME/applications/Unrelated.desktop"
export TEST_SELECTION='Unrelated.desktop'
if script -q -e -c "'$root/bash/bin/webapp'" /dev/null >/dev/null; then
  printf 'Removal accepted an unlisted entry\n' >&2
  exit 1
fi
test -f "$XDG_DATA_HOME/applications/Unrelated.desktop"
export XDG_DATA_HOME="$temp/empty"
script -q -e -c "'$root/bash/bin/webapp'" /dev/null >/dev/null
printf 'Web app creation, cancellation, and removal tests passed.\n'