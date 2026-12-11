#!/usr/bin/env bash
# Side-effect-free backend discovery and terminal launch adapter for the
# ArchUpdater panel. This file ships inside the QML generation, so the panel
# never has to probe an older privileged apply helper with an unknown option.
set -euo pipefail

resolve_pacman() {
  local candidate
  if [[ -v QS_ARCH_PACMAN_PROBE_COMMAND ]]; then
    candidate="$QS_ARCH_PACMAN_PROBE_COMMAND"
    if [[ "$candidate" == */* ]]; then
      [ -x "$candidate" ] && readlink -f "$candidate"
    else
      type -P "$candidate" 2>/dev/null || true
    fi
  else
    type -P pacman 2>/dev/null || true
  fi
  return 0
}

probe_backend() {
  local helper="$1" pacman protocol="missing"

  if [ -x "$helper" ]; then
    if grep -Fqx '# QS_ARCH_APPLY_PROTOCOL=2' "$helper"; then
      protocol="2"
    else
      protocol="legacy"
    fi
  fi

  pacman="$(resolve_pacman)"
  if [ -n "$pacman" ]; then
    printf 'arch\tapply\t%s\t%s\n' "$helper" "$protocol"
  else
    printf 'unsupported\tnone\t\t%s\n' "$protocol"
  fi
}

launch_terminal() {
  local terminal
  [ "$#" -gt 0 ] || {
    printf 'qs-system-update: update command is missing\n' >&2
    exit 64
  }

  # Hermetic argv-preserving seam for the regression suite; it deliberately has
  # no ambiguous one-string terminal API.
  if [[ -v QS_TEST_SYSTEM_UPDATE_ARGV_TERMINAL ]]; then
    terminal="$QS_TEST_SYSTEM_UPDATE_ARGV_TERMINAL"
    [ -x "$terminal" ] || {
      printf 'qs-system-update: test terminal is unavailable\n' >&2
      exit 69
    }
    exec "$terminal" "$@"
  fi

  if terminal="$(type -P xdg-terminal-exec 2>/dev/null)"; then
    exec "$terminal" --hold -- "$@"
  elif terminal="$(type -P footclient 2>/dev/null)"; then
    exec "$terminal" --hold "$@"
  elif terminal="$(type -P foot 2>/dev/null)"; then
    exec "$terminal" --hold "$@"
  elif terminal="$(type -P kitty 2>/dev/null)"; then
    exec "$terminal" --hold "$@"
  elif terminal="$(type -P alacritty 2>/dev/null)"; then
    exec "$terminal" --hold -e "$@"
  elif terminal="$(type -P wezterm 2>/dev/null)"; then
    exec "$terminal" start --always-new-process -- "$@"
  elif terminal="$(type -P konsole 2>/dev/null)"; then
    exec "$terminal" --hold -e "$@"
  elif terminal="$(type -P ghostty 2>/dev/null)"; then
    exec "$terminal" --wait-after-command=true -e "$@"
  elif terminal="$(type -P xterm 2>/dev/null)"; then
    exec "$terminal" -hold -e "$@"
  fi

  type -P notify-send >/dev/null 2>&1 \
    && notify-send -a "QS-Shell" -u critical "System update unavailable" \
      "No supported terminal launcher was found." 2>/dev/null \
    || true
  printf 'qs-system-update: no supported terminal launcher was found\n' >&2
  exit 69
}

review_aur() {
  local package helper answer status
  [ "$#" -gt 0 ] || {
    printf 'qs-system-update: no AUR packages were selected\n' >&2
    return 64
  }
  for package in "$@"; do
    if [[ ! "$package" =~ ^[a-zA-Z0-9@][a-zA-Z0-9@._+-]*$ ]]; then
      printf 'qs-system-update: invalid AUR package name: %s\n' "$package" >&2
      return 64
    fi
  done

  if helper="$(type -P paru 2>/dev/null)"; then
    :
  elif helper="$(type -P yay 2>/dev/null)"; then
    :
  else
    printf 'qs-system-update: install paru or yay to update AUR packages\n' >&2
    return 69
  fi

  printf 'AUR packages selected for review:\n'
  printf '  %s\n' "$@"
  printf '\nAUR builds run untrusted PKGBUILDs and may install or upgrade dependencies\n'
  printf 'that were not included in the security scan. This is not a full repo upgrade.\n'
  printf 'Review the PKGBUILDs in %s before approving its prompts.\n' "${helper##*/}"
  printf 'Type INSTALL to start the AUR helper, or press Enter to cancel: '
  if ! IFS= read -r answer || [ "$answer" != INSTALL ]; then
    printf '\nAUR update cancelled.\n'
    return 0
  fi

  status=0
  "$helper" -S --aur --needed --confirm -- "$@" || status=$?
  if [ "$status" -ne 0 ]; then
    printf '\nqs-system-update: AUR helper failed (exit %s)\n' "$status" >&2
  fi
  return "$status"
}

case "${1:-}" in
  --probe)
    [ -n "${2:-}" ] || {
      printf 'qs-system-update: apply helper path is missing\n' >&2
      exit 64
    }
    probe_backend "$2"
    ;;
  --launch)
    shift
    launch_terminal "$@"
    ;;
  --aur-review)
    shift
    review_aur "$@"
    ;;
  --aur-session)
    shift
    status=0
    review_aur "$@" || status=$?
    if [ "$status" -ne 0 ] && [ -t 0 ]; then
      printf '\nPress Enter to close this terminal: '
      IFS= read -r _ || true
    fi
    exit "$status"
    ;;
  *)
    printf 'qs-system-update: expected --probe, --launch or --aur-review\n' >&2
    exit 64
    ;;
esac
