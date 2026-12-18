alias hub-start='systemctl --user start linux-remote-hub'
alias hub-stop='systemctl --user stop linux-remote-hub'
alias hub-status='systemctl --user status linux-remote-hub --no-pager'
alias hub-ip="ip -o -4 addr show scope global | awk '{split(\$4, address, \"/\"); print \$2, address[1]}'"