#!/bin/sh
# Author - Anupam Biswas

resize -s 25 95
printf '\033]11;#2E3436\a'

cp /home/rion/HTMLDiggerPictures/.icon.png "$HOME/Pictures/.icon.png"
clear
/bin/cat <<'HTMLDigger'
*****************************************
*    ╦ ╦╔╦╗╔╦╗╦  ╔╦╗┬┌─┐┌─┐┌─┐┬─┐       *
*    ╠═╣ ║ ║║║║   ║║││ ┬│ ┬├┤ ├┬┘       *
*    ╩ ╩ ╩ ╩ ╩╩═╝═╩╝┴└─┘└─┘└─┘┴└─.in    *
*****************************************
HTMLDigger
tput setaf 3

printf '%s\n' '*******************************' 'Your date & time is '
date
printf '%s\n' '*******************************'

printf '\033[1;31m your working server name is\033[0m :\033[5m %s.%s.%s \033[25m\n' "$UNAME" "$DIST" "$SARCH"

printf '\033[2m info \033[0m:\n\n'
printf '        name         %s\n        host         %s\n        discipline   %s\n        site         %s\n        Nuke Version %s\n\n\n' \
	"$USER" "$HOSTNAME" "$DEFAULT_DISCIPLINE" "$SITE" "$NUKE_VERSION"

printf '\nnuke idle checker run in \033[1m%s \033[21;0m by \033[1m%s \033[0m beta Version\n\n\n' "$HOSTNAME" "$USER"
printf 'Normal \033[1mBold \033[21mNormal\n'

notify-send "Congratulations $USER" "You are now HTMLDigger team member." -u normal -i "$HOME/Pictures/.icon.png"
if command -v kdialog >/dev/null 2>&1; then
	kdialog --title "Congratulations $USER" --passivepopup "$USER you hav been added to our Group in space " 5 &
fi
