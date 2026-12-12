#!/bin/bash
set -euo pipefail
PATH=/usr/sbin:/usr/bin:/sbin:/bin
export PATH
umask 077

fail() { printf 'Backup failed: %s\n' "$*" >&2; exit 1; }
[[ $# == 2 ]] || fail 'expected BACKUP_DIR and HOME_DIR'
(( EUID == 0 )) || fail 'must run as root'
for command in btrfs findmnt rsync realpath stat mktemp; do
    command -v "$command" >/dev/null || fail "missing command: $command"
done

base=$(realpath -e -- "$1") || fail 'backup directory does not exist'
home=$(realpath -e -- "$2") || fail 'HOME_DIR does not exist'
[[ -d $base && -d $home ]] || fail 'backup and home paths must be directories'
[[ $base != / && $base != /home && $base != /boot ]] || fail 'backup directory must be a dedicated subvolume'
[[ $home == /home/* ]] || fail 'HOME_DIR must be inside /home'

path=$base
while :; do
    [[ $(stat -c %u -- "$path") == 0 ]] || fail "path is not root-owned: $path"
    mode=$(stat -c %a -- "$path")
    (( (8#$mode & 0022) == 0 )) || fail "path is writable by group or others: $path"
    [[ $path != / ]] || break
    path=${path%/*}
    [[ -n $path ]] || path=/
done
[[ $(stat -c %a -- "$base") == 700 ]] || fail 'backup subvolume must have mode 0700'

for mountpoint in / /home; do
    [[ $(findmnt -rn -M "$mountpoint" -o FSTYPE) == btrfs ]] || fail "$mountpoint is not a Btrfs mount"
    [[ $(stat -c %i -- "$mountpoint") == 256 ]] || fail "$mountpoint is not a subvolume root"
    btrfs subvolume show "$mountpoint" >/dev/null || fail "cannot inspect $mountpoint subvolume"
done
[[ $(findmnt -rn -M /boot -o FSTYPE) == vfat ]] || fail '/boot is not a separate vfat mount'
root_uuid=$(findmnt -rn -M / -o UUID)
home_uuid=$(findmnt -rn -M /home -o UUID)
base_uuid=$(findmnt -rn -T "$base" -o UUID)
boot_uuid=$(findmnt -rn -M /boot -o UUID)
[[ -n $root_uuid && $root_uuid == "$home_uuid" && $root_uuid == "$base_uuid" ]] || fail 'root, home, and backup must be on the same Btrfs filesystem'
[[ -n $boot_uuid ]] || fail 'cannot identify /boot filesystem'
[[ $(findmnt -rn -T "$base" -o FSTYPE) == btrfs ]] || fail 'backup directory is not on Btrfs'
[[ $(stat -c %i -- "$base") == 256 ]] || fail 'backup directory is not a subvolume root'
btrfs subvolume show "$base" >/dev/null || fail 'cannot inspect backup subvolume'
root_id=$(btrfs inspect-internal rootid /)
home_id=$(btrfs inspect-internal rootid /home)
base_id=$(btrfs inspect-internal rootid "$base")
[[ -n $root_id && -n $home_id && -n $base_id && $root_id != "$home_id" && $base_id != "$root_id" && $base_id != "$home_id" ]] || fail 'root, home, and backup must be distinct subvolumes'
[[ $(findmnt -rn -T "$home" -o TARGET) == /home ]] || fail 'HOME_DIR is on another mount'
[[ $(btrfs inspect-internal rootid "$home") == "$home_id" ]] || fail 'HOME_DIR is in a nested subvolume'

timestamp=$(date -u +%Y%m%dT%H%M%SZ)
set_dir=$(mktemp -d "$base/install-$timestamp-XXXXXXXX") || fail 'cannot create backup set'
trap 'status=$?; if (( status != 0 )); then printf "Incomplete backup retained at %s\n" "$set_dir" >&2; fi' EXIT
printf 'Creating backup set: %s\n' "$set_dir"
btrfs subvolume snapshot -r / "$set_dir/root" || fail 'root snapshot failed'
btrfs subvolume snapshot -r /home "$set_dir/home" || fail 'home snapshot failed'
for snapshot in root home; do
    [[ $(btrfs property get -ts "$set_dir/$snapshot" ro) == ro=true ]] || fail "$snapshot snapshot is not read-only"
    btrfs subvolume show "$set_dir/$snapshot" >"$set_dir/$snapshot.subvolume" || fail "cannot inspect $snapshot snapshot"
done
mkdir -m 700 -- "$set_dir/boot"
rsync -aHAX --numeric-ids --one-file-system /boot/ "$set_dir/boot/" || fail '/boot copy failed'
[[ $(findmnt -rn -M /boot -o UUID) == "$boot_uuid" ]] || fail '/boot mount changed during copy'
rsync -aHAXnic --delete --numeric-ids --one-file-system --out-format='%i %n' /boot/ "$set_dir/boot/" >"$set_dir/boot-verification" || fail '/boot verification failed'
[[ ! -s $set_dir/boot-verification ]] || fail '/boot changed or did not match its copy'
findmnt -R / -o TARGET,FSTYPE,FSROOT >"$set_dir/mounts" || fail 'cannot record mounts'
btrfs subvolume list -o / >"$set_dir/root-child-subvolumes" || fail 'cannot list root child subvolumes'
btrfs subvolume list -o /home >"$set_dir/home-child-subvolumes" || fail 'cannot list home child subvolumes'
{
    printf 'Backup ID: %s\n' "${set_dir##*/}"
    printf 'Created UTC: %s\n' "$timestamp"
    printf 'Btrfs UUID: %s\n' "$root_uuid"
    printf 'Boot filesystem UUID: %s\n' "$boot_uuid"
    printf 'Coverage: read-only snapshots of / and /home; separate /boot copy\n'
    printf 'HOME_DIR: %s\n' "$home"
    printf 'Snapshots exclude child subvolumes and other mounted filesystems.\n'
} >"$set_dir/manifest"
printf 'complete\n' >"$set_dir/COMPLETE"
printf 'Backup complete: %s\n' "$set_dir"