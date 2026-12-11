#!/usr/bin/env bash

find_omarchy() {
    local name="$1" candidate
    candidate="$(type -P "$name" 2>/dev/null || true)"
    for candidate in "$candidate" "$HOME/.local/share/omarchy/bin/$name" "/usr/share/omarchy/bin/$name"; do
        if [[ -n "$candidate" && -x "$candidate" ]]; then
            printf '%s\n' "$candidate"
            return 0
        fi
    done
    return 1
}

launch_terminal() {
    local terminal inner
    if terminal="$(find_omarchy omarchy-launch-floating-terminal-with-presentation)"; then
        printf -v inner '%q ' "$@"
        "$terminal" "${inner% }"
    elif terminal="$(type -P xdg-terminal-exec)"; then
        "$terminal" -- "$@"
    elif terminal="$(type -P footclient)"; then
        "$terminal" "$@"
    elif terminal="$(type -P foot)"; then
        "$terminal" "$@"
    elif terminal="$(type -P kitty)"; then
        "$terminal" "$@"
    elif terminal="$(type -P alacritty)"; then
        "$terminal" -e "$@"
    elif terminal="$(type -P wezterm)"; then
        "$terminal" start --always-new-process -- "$@"
    elif terminal="$(type -P konsole)"; then
        "$terminal" -e "$@"
    elif terminal="$(type -P ghostty)"; then
        "$terminal" -e "$@"
    elif terminal="$(type -P xterm)"; then
        "$terminal" -e "$@"
    else
        return 127
    fi
}

launch_audio() {
    local launcher mixer
    if launcher="$(find_omarchy omarchy-launch-audio)" && "$launcher"; then
        return 0
    fi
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
    *)
        printf 'qs-panel-launch: unknown action\n' >&2
        exit 64
        ;;
esac

printf 'qs-panel-launch: %s failed; no working application or terminal launcher was found\n' "$action" >&2
if type -P notify-send >/dev/null; then
    notify-send -a 'QS-Shell' "$action failed" 'No working application or terminal launcher was found.' 2>/dev/null || true
fi
exit 1