#!/usr/bin/env bash

launch_terminal() {
    local terminal
    if terminal="$(type -P xdg-terminal-exec)" && "$terminal" -- "$@"; then return 0; fi
    if terminal="$(type -P footclient)" && "$terminal" "$@"; then return 0; fi
    if terminal="$(type -P foot)" && "$terminal" "$@"; then return 0; fi
    if terminal="$(type -P kitty)" && "$terminal" "$@"; then return 0; fi
    if terminal="$(type -P alacritty)" && "$terminal" -e "$@"; then return 0; fi
    if terminal="$(type -P wezterm)" && "$terminal" start --always-new-process -- "$@"; then return 0; fi
    if terminal="$(type -P konsole)" && "$terminal" -e "$@"; then return 0; fi
    if terminal="$(type -P ghostty)" && "$terminal" -e "$@"; then return 0; fi
    if terminal="$(type -P xterm)" && "$terminal" -e "$@"; then return 0; fi
    return 127
}

launch_audio() {
    local launcher mixer
    for mixer in pwvucontrol pavucontrol; do
        if launcher="$(type -P "$mixer")" && "$launcher"; then
            return 0
        fi
    done
    if ! type -P alsamixer >/dev/null; then
        return 127
    fi
    if type -P amixer >/dev/null && amixer -D pulse scontrols >/dev/null 2>&1; then
        launch_terminal alsamixer -D pulse
    else
        launch_terminal alsamixer
    fi
}

launch_network() {
    local launcher
    if systemctl is-active --quiet NetworkManager 2>/dev/null; then
        error="NetworkManager settings could not start. Install nmtui and a working terminal, or nm-connection-editor."
        if type -P nmtui >/dev/null; then
            if launcher="$(type -P kitty)" && "$launcher" --class qs-network-settings nmtui; then
                return 0
            fi
        fi
        if launcher="$(type -P nm-connection-editor)" && "$launcher"; then
            return 0
        fi
        if type -P nmtui >/dev/null; then
            launch_terminal nmtui && return 0
        fi
    else
        error="iwd settings could not start. Install impala and a working terminal."
        if type -P impala >/dev/null && launcher="$(type -P kitty)" && "$launcher" --class qs-network-settings impala; then
            return 0
        fi
        if type -P impala >/dev/null; then
            launch_terminal impala && return 0
        fi
    fi
    return 1
}

launch_bluetooth() {
    local launcher tool
    for tool in blueman-manager blueberry; do
        if launcher="$(type -P "$tool")" && "$launcher"; then return 0; fi
    done
    for tool in bluetui bluetoothctl; do
        if type -P "$tool" >/dev/null && launch_terminal "$tool"; then return 0; fi
    done
    return 1
}

launch_network_floating() {
    local launcher command expression response quoted
    [[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]] || return 1
    launcher="$(type -P hyprctl)" || return 1
    quoted="${0//\'/\'\\\'\'}"
    command="exec /bin/bash '$quoted' network-inner"
    command="${command//\\/\\\\}"
    command="${command//\"/\\\"}"
    command="${command//$'\n'/\\n}"
    command="${command//$'\r'/\\r}"
    expression="hl.dsp.exec_cmd(\"$command\", { float = true })"
    response="$("$launcher" dispatch "$expression" 2>/dev/null)" || return 1
    [[ "$response" == ok ]]
}

case "${1:-}" in
    audio)
        action="Open audio"
        launch_audio && exit 0
        ;;
    btop)
        action="Open btop"
        if type -P btop >/dev/null; then
            launch_terminal btop && exit 0
        fi
        ;;
    bluetooth)
        action="Open Bluetooth settings"
        error="Install blueman, blueberry, bluetui, or bluetoothctl and a working terminal."
        launch_bluetooth && exit 0
        ;;
    network)
        launch_network_floating && exit 0
        ;&
    network-inner)
        action="Open network settings"
        launch_network && exit 0
        ;;
    timezone)
        action="Change timezone"
        error="Install tzselect, timedatectl, and a working terminal."
        if type -P tzselect >/dev/null && type -P timedatectl >/dev/null; then
            launch_terminal bash -c 'zone=$(tzselect) || exit; timedatectl set-timezone "$zone" || { printf "Unable to set timezone.\n" >&2; read -r -p "Press Enter to close."; exit 1; }' && exit 0
        fi
        ;;
    *)
        printf 'qs-panel-launch: unknown action\n' >&2
        exit 64
        ;;
esac

error="${error:-No working application or terminal launcher was found.}"
printf 'qs-panel-launch: %s failed; %s\n' "$action" "$error" >&2
if type -P notify-send >/dev/null; then
    notify-send -a 'QS-Shell' "$action failed" "$error" 2>/dev/null || true
fi
exit 1