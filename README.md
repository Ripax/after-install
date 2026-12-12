# after-install-linux
install helper for linux, workstation

## File deployment

`make` and `make install` copy the configured file trees and dotfiles into
`HOME_DIR` (default: `HOME`). Existing destinations are moved to timestamped
`.backup.*` paths. Required sources, including `.bashrc.local` and
`.bash_logout`, must exist before deployment starts; optional `MyWorks` and
Python trees are used only when present. `make dry-run` or
`make DRY_RUN=1 install` previews changes; overlapping source trees may cause
additional collisions during a real run. `make -n install` only prints commands.

After a successful deployment, an interactive terminal opens an action browser
when Python 3 and curses are available. Use Up/Down (or j/k) to select actions,
Left/Right (or h/l) to scroll details, the displayed letter keys to filter,
and q to quit. Non-interactive terminals, missing curses, and missing Python use
a plain-text report. Reports contain paths, not file contents. A failure reports
completed actions and may leave partial changes; backups are not automatically
restored. Scripts are copied, not executed. Package installation is separate:
`make install_dependencies` is an opt-in Debian/Ubuntu operation.
