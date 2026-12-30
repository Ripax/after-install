# after-install-linux
install helper for linux, workstation

## Network discovery

`tools/python/networkMAP` actively probes IPv4 hosts you are authorized to
scan. It needs Python 3 and `nmap`; automatic scope selection also needs
`ip` from iproute2. Install missing dependencies using the target
distribution's package manager. Nothing is installed automatically.

```bash
tools/python/networkMAP --show-scope
tools/python/networkMAP
tools/python/networkMAP --show-scope 192.168.1.0/24
tools/python/networkMAP 192.168.1.0/24
```

By default, the script chooses an IPv4 address on the default-route interface
and scans its connected network, limited to the local `/24` for larger
networks. Supply an IPv4 address or CIDR to select a different scope; the
maximum is 256 addresses. `--show-scope` does not send probes. Discovery uses
`nmap -sn` without a port scan or DNS lookups, and does not require root;
its probe methods and available MAC/vendor information depend on privileges and
network location. It only reports hosts that respond. Firewalls, timeouts,
host discovery restrictions, routing and isolated networks can hide devices;
an unreachable subnet cannot be mapped. The script does not recursively
discover or scan other subnets.

## File deployment

`make` and `make install` copy the configured file trees and dotfiles into
`HOME_DIR` (default: `HOME`). Existing destinations are moved to timestamped
`.backup.*` paths. Files already in place, including through directory aliases
or regular-file hard links, are reported and left untouched. A separate
destination symlink is backed up and replaced; source symlinks are copied as
symlinks. Deployment refuses a backup move that would relocate a repository
input. This preflight requires GNU `realpath`. Required sources, including `.bashrc.local`, must exist
before deployment starts; `.bash_logout` is not deployed. The `.config` and
`tools/bash` trees are deployed to `HOME_DIR/.config` and `HOME_DIR/tools/bash`;
`tools/python` is deployed to `HOME_DIR/tools/python` when present. Source preflight checks required
paths and directory traversal, but does not check that every file is readable
or that all later copies will succeed. `make dry-run` or
`make DRY_RUN=1 install` previews changes; overlapping source trees may cause
additional collisions during a real run. `make -n install` only prints commands.

The wallpaper theme service requires `.config/matugen/config.toml` and the
referenced `.config/matugen/templates` in the destination home. Deploying or
symlinking only `.config/quickshell` does not install them. The normal file
deployment includes both directories; preview it with `make dry-run` before
using `make install` and review its backup requirements below.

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

When `BACKUP_DIR` is unset or empty, the helper selects
`/var/lib/after-install-backups`. If that path is missing, it creates a
dedicated Btrfs subvolume and sets its mode to `0700`. Its parent must already
exist; no parent directories are created. The helper validates root ownership,
non-writable-by-group-or-others ancestors, the filesystem and mount layout
before creation, and validates the new subvolume again before use. Symlinked
path components are rejected. An existing path is never created or chmodded:
it must already be a distinct root-owned Btrfs subvolume with mode `0700` on
the same filesystem. An unsafe or unsupported path stops the installation.
The checks assume no competing privileged process is changing the paths.

**A real installation modifies the system**: it may create the backup
subvolume, and it creates snapshots and a boot copy. `sudo` may request your
password. From a trusted checkout, run as the normal user:

```bash
make install
make install_dependencies
```

To select another location, set `BACKUP_DIR` to an absolute, canonical path
with an existing secure parent on the same Btrfs filesystem. The same creation
and validation rules apply:

```bash
BACKUP_DIR=/var/lib/my-backups make install
BACKUP_DIR=/var/lib/my-backups make install_dependencies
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
reuse a previous set, even after an unsuccessful deployment. It does not
automatically roll back or clean up after a failed installation.
If preparation fails after creating the subvolume, it is retained for root to
inspect; a later run will not change its permissions automatically.

These are local, nonrecursive snapshots on the same disk, not a substitute for
independent, tested backups. They do not protect against disk failure, exclude
child subvolumes and other mounted filesystems, and do not capture firmware or
EFI NVRAM state. The snapshots and boot copy are taken at different times and
are not application-consistent transactions; a live system can change during
backup or verification. Boot files beyond `/boot` are not covered. Recovery
may require bootable recovery media, correct Btrfs subvolume and mount choices,
and repairing systemd-boot or firmware settings.

## Offline restore

**This recovery workflow has only been tested with mocks, not with a real
Btrfs/EFI recovery. It can leave the machine unbootable or partially restored.**
Keep an independent backup and test on a disposable machine first. The backup
and retained originals share the Btrfs filesystem, so disk failure can destroy
all of them. The boot copy has no stored content hashes to verify it against
later corruption. Neither a `COMPLETE` marker nor a successful restore proves
the backup is intact or bootable.

The helper supports only root `@`, home `@home`, and the default nested backup
subvolume `@/var/lib/after-install-backups`, on the same Btrfs filesystem, and a
separate vfat `/boot`. The chosen snapshots must have been made from the
current `@` and `@home` subvolumes. It refuses other nested root/home
subvolumes and unsupported default subvolumes. It does not restore other
filesystems, excluded mounts, EFI NVRAM, firmware settings, or data excluded
from the original snapshots. Check the set's recorded `mounts` and child lists
before proceeding. Mount layout and backup contents must be trusted, and no
other process may change mounts or files while recovery runs. Disable desktop
automount and close any file managers accessing the target disks.

Boot independent Linux recovery media with `bash`, `make`, `btrfs-progs`,
`findmnt`, `rsync`, GNU coreutils, and Python 3 with libc `renameat2` support.
Use a trusted copy of this checkout on the recovery media, not on the target
Btrfs filesystem, `/home`, or the target ESP. Identify the correct devices
and UUIDs with `lsblk -f` and `blkid`; compare the UUIDs with the selected
backup's manifest. The following commands modify mount state and require root.
Replace the example UUIDs only after checking them. The mountpoint paths must
be canonical, contain no spaces, and have root-owned ancestors not writable by
group or others. The mounts must be private and writable:

```bash
sudo mkdir -p /mnt/recovery-root /mnt/recovery-boot
sudo mount -t btrfs -o subvolid=5 UUID=YOUR-BTRFS-UUID /mnt/recovery-root
sudo mount --make-private /mnt/recovery-root
sudo mount -t vfat -o umask=077 UUID=YOUR-BOOT-UUID /mnt/recovery-boot
sudo mount --make-private /mnt/recovery-boot
```

Do not mount the target root, home, boot, or any of their subdirectories
elsewhere. The helper inspects mount namespaces visible through `/proc` and
refuses other mounts of the target filesystems or submounts under these two
mountpoints. Namespaces or changes not visible to the recovery environment
cannot be ruled out. Inspect the available backup set names and manifest as
root, then from the trusted recovery checkout preview the exact set:

```bash
sudo ls /mnt/recovery-root/@/var/lib/after-install-backups
sudo cat /mnt/recovery-root/@/var/lib/after-install-backups/SET-NAME/manifest
sudo make restore BTRFS_TOP=/mnt/recovery-root BOOT_MOUNT=/mnt/recovery-boot BACKUP_SET=SET-NAME DRY_RUN=1
```

The preview validates the layout without creating snapshots or changing files.
Replace `SET-NAME` with the exact `install-...` directory name. To actually
restore, omit `DRY_RUN=1` and type the exact `RESTORE SET-NAME` phrase when
prompted at a terminal:

```bash
sudo make restore BTRFS_TOP=/mnt/recovery-root BOOT_MOUNT=/mnt/recovery-boot BACKUP_SET=SET-NAME
```

After confirmation, the helper stages writable snapshots, copies and verifies
the current boot files, retains the original root and home under a unique
`after-install-restore-*` directory at the Btrfs top level, reattaches the
backup subvolume, and replaces the boot filesystem contents. If the original
root was the default Btrfs subvolume, it updates the default to the restored
root. The `recovery.log` and `boot-before` directory are retained alongside
the originals; no cleanup or reboot is automatic. This is not an atomic
transaction. A failure or interruption may leave root, home, the backup path,
default subvolume, or boot contents only partly changed. Do not reboot or
repeat the command blindly: inspect the printed recovery directory and its log,
locate the original subvolumes and boot copy, and repair the layout before
continuing. The log describes intended operations; the last logged operation
may not have completed. Even after success, inspect bootloader configuration,
`fstab` and kernel `rootflags` for stale subvolume IDs and verify the system
before manually rebooting. Bootloader or firmware repair may still be needed.

After a successful deployment, an interactive terminal opens an action browser
when Python 3 and curses are available. Use Up/Down (or j/k) to select actions,
Left/Right (or h/l) to scroll details, the displayed letter keys to filter,
and q to quit. Redirected output, missing curses, and missing Python use a
plain-text report. Reports contain paths, not file contents. A failure reports
completed actions and may leave partial changes; backups are not automatically
restored. Scripts are copied, not executed. Package installation is separate:
`make install_dependencies` is an opt-in Debian/Ubuntu operation.
