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

## Required system backup

Every real deployment, including direct calls to `tools/install-files.sh`,
requires a fresh pre-install backup after source preflight. The independent
`make install_dependencies` target also requires a fresh backup before its
first package install, but only when at least one dependency is missing. Both
use `BACKUP_DIR` and `HOME_DIR`, and require an interactive terminal and `sudo`.
Only the backup helper runs as root during file deployment; deployment runs as
the invoking user. Package installation also uses `sudo`. A failed or cancelled
backup stops the corresponding operation. Non-interactive real installs are
not supported. Previews, including `make -n`, never request `sudo` or create a
backup. This is a workflow safeguard, not a security
boundary against someone who can modify the installer or replace commands in
their own environment. Run the helper only from a trusted checkout: `sudo`
executes its contents as root.

The helper is deliberately specific to a system with `/` and `/home` mounted as
distinct Btrfs subvolume roots on the same filesystem and `/boot` mounted
separately as vfat. `HOME_DIR` must already exist inside the `/home` subvolume,
not on another mount or nested subvolume. It needs `btrfs`, `findmnt`, `rsync`,
`realpath`, `stat`, and `sudo`. It rejects unsupported layouts rather than
guessing. Additional mounts or nested subvolumes under the destination can
still be excluded from the backup.

Choose a dedicated backup subvolume on the same Btrfs filesystem, accessible
through root-owned directories that are not group- or world-writable. The
following **modifies the system and requires root privileges**. First check that
`/var/lib` is on the intended filesystem and the destination does not already
exist; select another suitable location if it is not. Then create it once:

```bash
findmnt -T /var/lib -o TARGET,FSTYPE,UUID
sudo btrfs subvolume create /var/lib/after-install-backups
sudo chmod 700 /var/lib/after-install-backups
```

From a trusted checkout, as the normal user, run each installation with the
chosen absolute path. `sudo` may prompt for authentication:

```bash
BACKUP_DIR=/var/lib/after-install-backups make install
BACKUP_DIR=/var/lib/after-install-backups make install_dependencies
```

Each required backup creates a new, root-owned backup set with a unique ID and UTC
timestamp, read-only `root` and `home` snapshots, and a separate `boot` copy.
Separate operations each create their own backup, including when both targets
are requested in one `make` invocation; the package target takes one backup
for all packages it installs in that invocation. No backup is taken by the
package target when all dependencies are already installed. The helper checks
snapshot read-only properties and compares the boot copy
using rsync checksums before writing the root-owned `manifest` and `COMPLETE`
marker. It also records snapshot metadata, mounts and child-subvolume lists.
It prints the set path; root can inspect its `manifest`, `COMPLETE`, and the
snapshot properties. A failure retains the partial set without `COMPLETE` for
inspection; it is never accepted as a completed backup. The installer does not
reuse a previous set, even after an unsuccessful deployment. No automatic
rollback or cleanup is performed.

These are local, nonrecursive snapshots on the same disk, not a substitute for
independent, tested backups. They do not protect against disk failure, exclude
child subvolumes and other mounted filesystems, and do not capture firmware or
EFI NVRAM state. The snapshots and boot copy are taken at different times and
are not application-consistent transactions; a live system can change during
backup or verification. Boot files beyond `/boot` are not covered. Recovery
may require bootable recovery media, correct Btrfs subvolume and mount choices,
and repairing systemd-boot or firmware settings. Seek experienced guidance,
inspect the recorded layout, and preserve the original data before attempting
manual recovery; no restoration procedure is automated here.

After a successful deployment, an interactive terminal opens an action browser
when Python 3 and curses are available. Use Up/Down (or j/k) to select actions,
Left/Right (or h/l) to scroll details, the displayed letter keys to filter,
and q to quit. Redirected output, missing curses, and missing Python use a
plain-text report. Reports contain paths, not file contents. A failure reports
completed actions and may leave partial changes; backups are not automatically
restored. Scripts are copied, not executed. Package installation is separate:
`make install_dependencies` is an opt-in Debian/Ubuntu operation.
