#!/usr/bin/env bash
# Author - Anupam Biswas

if [[ -t 1 && ${TERM:-} != dumb ]]; then
	if command -v resize >/dev/null 2>&1; then
		resize -s 25 95 >/dev/null 2>&1 || :
	fi
	printf '\e]11;#2E3436\a'
	if command -v clear >/dev/null 2>&1; then
		clear || :
	fi
fi

printf '\e[1;31m your working server name is\e[0m :\e[5m %s.%s.%s \e[25m\n' "${UNAME:-}" "${DIST:-}" "${SARCH:-}"
printf '\e[2m info \e[0m:\n\n'
printf '        name         %s\n' "${USER:-}"
printf '        host         %s\n' "${HOSTNAME:-}"
printf '        discipline   %s\n' "${DEFAULT_DISCIPLINE:-}"
printf '        site         %s\n' "${SITE:-}"
printf '        Nuke Version %s\n\n\n\n' "${NUKE_VERSION:-}"
printf 'nuke idle checker run in \e[1m %s \e[0m by \e[1m %s \e[0m beta Version\n\n\n' "${HOSTNAME:-}" "${USER:-}"
printf 'Normal \e[1mBold \e[22mNormal\n'

icon=/home/rion/HTMLDigger/icons/.icon.png
if [[ ! -f $icon ]]; then
	icon=${HOME:-}/Pictures/.icon.png
fi
if command -v notify-send >/dev/null 2>&1; then
	if [[ -f $icon ]]; then
		notify-send "Congratulations ${USER:-}" "You are now HTMLDigger team member." -u normal -i "$icon" || :
	else
		notify-send "Congratulations ${USER:-}" "You are now HTMLDigger team member." -u normal || :
	fi
fi
if command -v kdialog >/dev/null 2>&1; then
	kdialog --title "Congratulations ${USER:-}" --passivepopup "${USER:-} you hav been added to our Group in space " 5 &
fi
