#!/usr/bin/env bash

webapp_shortcut_paths() {
  WEBAPP_HYPR_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/hypr"
  WEBAPP_HYPR_ENTRY="$WEBAPP_HYPR_DIR/hyprland.lua"
  WEBAPP_HYPR_MODULE="$WEBAPP_HYPR_DIR/modules/webapp-shortcuts.lua"
  if ! command -v sha256sum >/dev/null; then
    printf 'Error: sha256sum is required to manage shortcuts.\n' >&2
    return 1
  fi
  WEBAPP_SHORTCUT_ID=$(printf '%s' "$1" | sha256sum | cut -d ' ' -f 1)
}

webapp_shortcut_module_valid() {
  local line first=true
  [[ -f $WEBAPP_HYPR_MODULE && ! -L $WEBAPP_HYPR_MODULE ]] || return 1
  while IFS= read -r line || [[ -n $line ]]; do
    if [[ $first == true ]]; then
      [[ $line == '-- Web App Studio managed shortcuts v1' ]] || return 1
      first=false
    elif [[ ! $line =~ ^hl\.bind\(\"SUPER(\ \+\ SHIFT)?(\ \+\ ALT)?\ \+\ [A-Z0-9]\",\ hl\.dsp\.exec_cmd\(\"(\\[0-9]{3})+\"\)\)\ --\ webapp-studio:[a-f0-9]{64}:(64|65|72|73):[A-Z0-9]$ ]]; then
      return 1
    fi
  done < "$WEBAPP_HYPR_MODULE"
  [[ $first == false ]]
}

webapp_shortcut_exists() {
  [[ -e $WEBAPP_HYPR_MODULE || -L $WEBAPP_HYPR_MODULE ]] || return 1
  webapp_shortcut_module_valid || { printf 'Error: unsafe or modified shortcut module: %s\n' "$WEBAPP_HYPR_MODULE" >&2; return 2; }
  grep -qE -- " -- webapp-studio:${WEBAPP_SHORTCUT_ID}:[0-9]+:[A-Z0-9]$" "$WEBAPP_HYPR_MODULE"
}

webapp_shortcut_reload() {
  local result
  printf 'Hyprland must reload to apply the shortcut change.\n'
  if command -v hyprctl >/dev/null && gum confirm 'Reload Hyprland now?' --default=false; then
    if ! result=$(hyprctl reload 2>&1) || [[ $result != ok ]]; then
      printf 'Error: Hyprland reload failed: %s\nReload manually after resolving the error.\n' "$result" >&2
      return 1
    fi
    printf 'Hyprland reloaded.\n'
  else
    printf 'Reload Hyprland manually to apply the change.\n'
  fi
}

webapp_shortcut_add() {
  local desktop=$1 modifiers key mask binds quoted lua_command char number index entry_line command temp
  local existing_status=0
  webapp_shortcut_paths "$desktop" || return 1
  webapp_shortcut_exists || existing_status=$?
  if (( existing_status == 0 )); then
    printf 'This launcher already has a managed shortcut; it was preserved.\n'
    return 0
  elif (( existing_status != 1 )); then
    return 1
  fi
  for command in hyprctl jq gio sha256sum luac; do
    if ! command -v "$command" >/dev/null; then
      printf 'Error: %s is required to add a shortcut.\n' "$command" >&2
      return 1
    fi
  done
  if [[ ! -f $WEBAPP_HYPR_ENTRY || -L $WEBAPP_HYPR_ENTRY ]]; then
    printf 'Error: Hyprland Lua entrypoint is missing or is a symlink: %s\n' "$WEBAPP_HYPR_ENTRY" >&2
    return 1
  fi
  if [[ $desktop != /* ]]; then
    printf 'Error: the desktop file path must be absolute.\n' >&2
    return 1
  fi
  while true; do
    modifiers=$(gum choose --header 'Shortcut modifiers' 'Super' 'Super + Shift' 'Super + Alt' 'Super + Shift + Alt') || return 0
    case $modifiers in
      Super) modifiers='SUPER'; mask=64 ;;
      'Super + Shift') modifiers='SUPER + SHIFT'; mask=65 ;;
      'Super + Alt') modifiers='SUPER + ALT'; mask=72 ;;
      'Super + Shift + Alt') modifiers='SUPER + SHIFT + ALT'; mask=73 ;;
      *) printf 'Error: invalid shortcut modifiers.\n' >&2; return 1 ;;
    esac
    key=$(gum input --prompt '  Shortcut key  ' --placeholder 'A-Z or 0-9') || return 0
    key=${key^^}
    if [[ ! $key =~ ^[A-Z0-9]$ ]]; then
      gum style --foreground 1 --bold '! Error: shortcut key must be one ASCII letter or digit.' >&2
      continue
    fi
    if ! binds=$(hyprctl -j binds) || ! jq -e 'type == "array" and all(.[]; (.modmask | type == "number") and (.key | type == "string") and (.keycode | type == "number") and (.catch_all | type == "boolean"))' <<< "$binds" >/dev/null; then
      printf 'Error: cannot inspect Hyprland bindings; shortcut was not added.\n' >&2
      return 1
    fi
    if jq -e --arg key "$key" --argjson mask "$mask" 'any(.[]; .modmask == $mask and ((.key | ascii_upcase) == $key or .keycode != 0 or .catch_all))' <<< "$binds" >/dev/null || \
      { [[ -f $WEBAPP_HYPR_MODULE ]] && grep -qE -- " -- webapp-studio:[a-f0-9]{64}:${mask}:${key}$" "$WEBAPP_HYPR_MODULE"; }; then
      gum style --foreground 1 --bold '! Error: shortcut conflicts with an existing or ambiguous binding. Choose another shortcut.' >&2
      continue
    fi
    break
  done
  entry_line='do local config = os.getenv("XDG_CONFIG_HOME"); if not config or config == "" then config = os.getenv("HOME") .. "/.config" end; dofile(config .. "/hypr/modules/webapp-shortcuts.lua") end -- Web App Studio managed shortcut loader v1'
  if grep -F 'webapp-shortcuts.lua' "$WEBAPP_HYPR_ENTRY" | grep -Fvx -- "$entry_line" >/dev/null || \
    [[ $(grep -Fxc -- "$entry_line" "$WEBAPP_HYPR_ENTRY" || true) -gt 1 ]]; then
    printf 'Error: shortcut loader in Hyprland entrypoint is ambiguous.\n' >&2
    return 1
  fi
  printf 'Writing Hyprland configuration may trigger an automatic reload.\n'
  if ! gum confirm 'Write this shortcut to Hyprland configuration?' --default=false; then
    printf 'Shortcut was not added.\n'
    return 0
  fi
  mkdir -p -- "$WEBAPP_HYPR_DIR/modules" || return 1
  if ! grep -Fxq -- "$entry_line" "$WEBAPP_HYPR_ENTRY"; then
    temp=$(mktemp "$WEBAPP_HYPR_DIR/.webapp-entry.XXXXXXXX") || return 1
    if ! { cat -- "$WEBAPP_HYPR_ENTRY"; printf '\n%s\n' "$entry_line"; } > "$temp" || ! luac -p "$temp"; then
      rm -f -- "$temp"
      printf 'Error: adding the loader would produce an invalid Hyprland Lua entrypoint.\n' >&2
      return 1
    fi
    rm -f -- "$temp"
  fi
  if [[ ! -e $WEBAPP_HYPR_MODULE && ! -L $WEBAPP_HYPR_MODULE ]]; then
    (set -o noclobber; printf '%s\n' '-- Web App Studio managed shortcuts v1' > "$WEBAPP_HYPR_MODULE") || return 1
  fi
  webapp_shortcut_module_valid || { printf 'Error: shortcut module was modified.\n' >&2; return 1; }
  if ! grep -Fxq -- "$entry_line" "$WEBAPP_HYPR_ENTRY"; then
    printf '\n%s\n' "$entry_line" >> "$WEBAPP_HYPR_ENTRY" || return 1
  fi
  quoted=${desktop//\'/\'\\\'\'}
  quoted="gio launch '$quoted'"
  lua_command=''
  local LC_ALL=C
  for (( index=0; index<${#quoted}; index++ )); do
    char=${quoted:index:1}
    printf -v number '%03d' "'$char"
    lua_command+="\\$number"
  done
  printf 'hl.bind("%s + %s", hl.dsp.exec_cmd("%s")) -- webapp-studio:%s:%s:%s\n' \
    "$modifiers" "$key" "$lua_command" "$WEBAPP_SHORTCUT_ID" "$mask" "$key" >> "$WEBAPP_HYPR_MODULE" || return 1
  printf 'Added shortcut %s + %s.\n' "$modifiers" "$key"
  webapp_shortcut_reload
}

webapp_shortcut_remove() {
  local desktop=$1 status=0 temp
  WEBAPP_HYPR_MODULE="${XDG_CONFIG_HOME:-$HOME/.config}/hypr/modules/webapp-shortcuts.lua"
  [[ -e $WEBAPP_HYPR_MODULE || -L $WEBAPP_HYPR_MODULE ]] || return 0
  webapp_shortcut_paths "$desktop" || return 1
  webapp_shortcut_exists || status=$?
  (( status == 1 )) && return 0
  (( status == 0 )) || return 1
  printf 'Removing the shortcut changes Hyprland configuration and may trigger an automatic reload.\n'
  if ! gum confirm 'Remove the shortcut and launcher?' --default=false; then
    printf 'Launcher and shortcut were not removed.\n'
    return 2
  fi
  temp=$(mktemp "$WEBAPP_HYPR_DIR/.webapp-shortcuts.XXXXXXXX") || return 1
  if ! grep -vE -- " -- webapp-studio:${WEBAPP_SHORTCUT_ID}:[0-9]+:[A-Z0-9]$" "$WEBAPP_HYPR_MODULE" > "$temp" || ! mv -f -- "$temp" "$WEBAPP_HYPR_MODULE"; then
    rm -f -- "$temp"
    printf 'Error: failed to remove managed shortcut.\n' >&2
    return 1
  fi
  printf 'Removed the managed shortcut.\n'
  webapp_shortcut_reload || return 0
}