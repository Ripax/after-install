#!/usr/bin/env bash
set -euo pipefail

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
temp=$(mktemp -d)
trap 'rm -rf -- "$temp"' EXIT
export HOME="$temp/home" XDG_CONFIG_HOME="$temp/config" XDG_DATA_HOME="$temp/data" TERM=xterm
export PATH="$temp/bin:$PATH" TEST_DIR="$temp"
mkdir -p "$temp/bin" "$HOME" "$XDG_CONFIG_HOME/hypr"
printf '%s\n' '-- Existing user configuration' > "$XDG_CONFIG_HOME/hypr/hyprland.lua"

cat > "$temp/bin/gum" <<'EOF'
#!/usr/bin/env bash
case $1 in
  spin) printf '%s\n' "$*" >> "$TEST_DIR/spin.log" ;;
  style)
    printf '%s\n' "$*" >> "$TEST_DIR/style.log"
    printf '%s\n' "${@: -1}" ;;
  choose)
    case "$*" in
      *'What would you like to do?'*) printf '%s\n' "${TEST_ACTION:-Create a web app}" ;;
      *'Choose an icon source'*) printf '%s\n' 'Fetch website favicon' ;;
      *'Select a launcher to remove'*) printf '%s\n' "$TEST_NAME.desktop" ;;
      *'Shortcut modifiers'*)
        if [[ -e $TEST_DIR/key-entered && -n ${TEST_RETRY_MODIFIERS:-} ]]; then
          printf '%s\n' "$TEST_RETRY_MODIFIERS"
        else
          printf '%s\n' "${TEST_MODIFIERS:-Super + Shift}"
        fi ;;
    esac ;;
  input)
    case "$*" in
      *'Name  '*) printf '%s\n' "$TEST_NAME" ;;
      *'URL   '*) printf '%s\n' 'example.com' ;;
      *'Shortcut key'*)
        if [[ -e $TEST_DIR/key-entered ]]; then
          [[ -n ${TEST_RETRY_KEY:-} ]] || exit 130
          printf '%s\n' "$TEST_RETRY_KEY"
        else
          : > "$TEST_DIR/key-entered"
          printf '%s\n' "${TEST_KEY:-K}"
        fi ;;
    esac ;;
  confirm)
    case "$*" in
      *'Add a Hyprland shortcut'*) [[ ${TEST_SHORTCUT:-no} == yes ]] ;;
      *'Write this shortcut'*) [[ ${TEST_WRITE:-yes} == yes ]] ;;
      *'Remove the shortcut and launcher?'*) [[ ${TEST_REMOVE_SHORTCUT:-yes} == yes ]] ;;
      *'Reload Hyprland'*) [[ ${TEST_RELOAD:-no} == yes ]] ;;
      *'Create another web app?'*|*'Return to the main menu?'*) exit 1 ;;
      *) exit 0 ;;
    esac ;;
esac
EOF
cat > "$temp/bin/curl" <<'EOF'
#!/usr/bin/env bash
while (( $# )); do
  if [[ $1 == -o ]]; then printf 'icon' > "$2"; exit 0; fi
  shift
done
exit 1
EOF
cat > "$temp/bin/hyprctl" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$TEST_DIR/hyprctl.log"
case "$*" in
  '-j binds')
    [[ ${TEST_HYPR_FAIL:-no} != yes ]] || exit 1
    printf '%s\n' "${TEST_BINDS:-[]}" ;;
  reload) printf '%s\n' "${TEST_RELOAD_RESULT:-ok}" ;;
  *) exit 1 ;;
esac
EOF
cat > "$temp/bin/gio" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$@" > "$TEST_DIR/gio-args"
EOF
chmod +x "$temp/bin/"*

run_app() {
  rm -f -- "$temp/key-entered"
  script -q -e -c "'$root/bash/bin/webapp'" /dev/null > "$temp/output" 2>&1
}
entry="$XDG_CONFIG_HOME/hypr/hyprland.lua"
module="$XDG_CONFIG_HOME/hypr/modules/webapp-shortcuts.lua"

export TEST_NAME='No Shortcut'
run_app
test ! -e "$module"
! grep -q 'webapp-shortcuts' "$entry"
test ! -e "$temp/hyprctl.log"

export TEST_NAME='Declined Write' TEST_SHORTCUT=yes TEST_WRITE=no
run_app
test ! -e "$module"
! grep -q 'webapp-shortcuts' "$entry"
unset TEST_WRITE

export TEST_NAME="Odd '\$(touch PWNED)" TEST_SHORTCUT=yes
run_app
test -f "$module"
test ! -e "$XDG_CONFIG_HOME/hypr/webapp-shortcuts.lua"
luac -p "$entry" "$module"
grep -Fq 'SUPER + SHIFT + K' "$module"
grep -Fq 'Reload Hyprland manually' "$temp/output"
! grep -q '^reload$' "$temp/hyprctl.log"

lua - "$entry" "$temp/command" <<'EOF'
hl = { dsp = { exec_cmd = function(command) return command end } }
function hl.bind(key, command)
  assert(key == 'SUPER + SHIFT + K')
  local output = assert(io.open(arg[2], 'w'))
  output:write(command)
  output:close()
end
dofile(arg[1])
EOF
(cd "$temp" && bash "$temp/command")
test ! -e "$temp/PWNED"
[[ $(sed -n '1p' "$temp/gio-args") == launch ]]
[[ $(sed -n '2p' "$temp/gio-args") == "$XDG_DATA_HOME/applications/$TEST_NAME.desktop" ]]
[[ $(wc -l < "$temp/gio-args") == 2 ]]

before=$(cksum "$module")
run_app
[[ $(cksum "$module") == "$before" ]]
grep -Fq 'already has a managed shortcut' "$temp/output"
[[ $(grep -c 'managed shortcut loader' "$entry") == 1 ]]

export TEST_NAME='Conflict' TEST_BINDS='[{"modmask":65,"key":"k","keycode":0,"catch_all":false}]'
run_app
grep -Fq 'conflicts with an existing' "$temp/output"
! grep -Fq 'shortcut could not be added or applied' "$temp/output"
[[ $(cksum "$module") == "$before" ]]
export TEST_BINDS='[{"modmask":65,"key":"","keycode":42,"catch_all":false}]'
run_app
grep -Fq 'conflicts with an existing' "$temp/output"
export TEST_BINDS='[{"modmask":65,"key":"k","keycode":0,"catch_all":false}]'
run_app
grep -Fq 'conflicts with an existing' "$temp/output"
export TEST_BINDS='[{"modmask":65,"key":"","keycode":0,"catch_all":true}]'
run_app
grep -Fq 'conflicts with an existing' "$temp/output"
export TEST_BINDS='[]' TEST_KEY='K;touch'
run_app
grep -Fq 'one ASCII letter or digit' "$temp/output"
export TEST_KEY=K TEST_HYPR_FAIL=yes
run_app
grep -Fq 'cannot inspect Hyprland bindings' "$temp/output"
unset TEST_HYPR_FAIL
export TEST_BINDS='not json'
run_app
grep -Fq 'cannot inspect Hyprland bindings' "$temp/output"
export TEST_BINDS='[]' TEST_MODIFIERS='Super + Shift'
run_app
grep -Fq 'conflicts with an existing' "$temp/output"
[[ $(cksum "$module") == "$before" ]]

export TEST_NAME='Retry' TEST_BINDS='[{"modmask":65,"key":"k","keycode":0,"catch_all":false}]' TEST_RETRY_KEY=Z
run_app
grep -Fq 'conflicts with an existing' "$temp/output"
grep -Fq 'style --foreground 1 --bold ! Error: shortcut conflicts' "$temp/style.log"
grep -Fq 'SUPER + SHIFT + Z' "$module"
unset TEST_RETRY_KEY
export TEST_ACTION='Remove a web app' TEST_RELOAD=no
run_app
! grep -Fq 'SUPER + SHIFT + Z' "$module"

export TEST_ACTION='Create a web app' TEST_NAME='Invalid Retry' TEST_BINDS='[]' TEST_KEY='invalid' TEST_RETRY_KEY=Z
run_app
grep -Fq 'shortcut key must be one ASCII letter or digit' "$temp/output"
grep -Fq 'SUPER + SHIFT + Z' "$module"
unset TEST_RETRY_KEY TEST_KEY
export TEST_ACTION='Remove a web app'
run_app
! grep -Fq 'SUPER + SHIFT + Z' "$module"

export TEST_ACTION='Create a web app' TEST_NAME='Different Modifier' TEST_MODIFIERS=Super TEST_BINDS='[]'
run_app
grep -Fq 'SUPER + K' "$module"
export TEST_ACTION='Remove a web app'
run_app
! grep -Fq 'SUPER + K' "$module"

export TEST_ACTION='Create a web app'
export TEST_NAME='Reload Failure' TEST_KEY=L TEST_MODIFIERS='Super + Shift' TEST_RELOAD=yes TEST_RELOAD_RESULT='error: reload failed'
run_app
grep -Fq 'Hyprland reload failed: error: reload failed' "$temp/output"
grep -Fq 'SUPER + SHIFT + L' "$module"
export TEST_ACTION='Remove a web app' TEST_RELOAD=no TEST_REMOVE_SHORTCUT=no
run_app
test -f "$XDG_DATA_HOME/applications/$TEST_NAME.desktop"
grep -Fq 'SUPER + SHIFT + L' "$module"
unset TEST_REMOVE_SHORTCUT
run_app
! grep -Fq 'SUPER + SHIFT + L' "$module"
grep -Fq 'SUPER + SHIFT + K' "$module"

export TEST_NAME="Odd '\$(touch PWNED)"
run_app
test ! -e "$XDG_DATA_HOME/applications/$TEST_NAME.desktop"
[[ $(wc -l < "$module") == 1 ]]
luac -p "$entry" "$module"

export TEST_ACTION='Create a web app' TEST_NAME='Reload Success' TEST_KEY=N TEST_RELOAD=yes TEST_RELOAD_RESULT=ok
run_app
grep -Fq 'Hyprland reloaded.' "$temp/output"
export TEST_ACTION='Remove a web app' TEST_RELOAD=no
run_app
[[ $(wc -l < "$module") == 1 ]]

export TEST_ACTION='Create a web app' TEST_NAME='Modified Module' TEST_KEY=M
printf '%s\n' '-- user edit' >> "$module"
before=$(cksum "$module")
run_app
grep -Fq 'unsafe or modified shortcut module' "$temp/output"
[[ $(cksum "$module") == "$before" ]]

rm -- "$module"
printf '%s\n' 'return {}' > "$entry"
before=$(cksum "$entry")
run_app
grep -Fq 'invalid Hyprland Lua entrypoint' "$temp/output"
[[ $(cksum "$entry") == "$before" ]]
test ! -e "$module"

printf 'Web app shortcut tests passed.\n'