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

[[ $1 == /* && $1 != / ]] || fail 'backup directory must be an absolute path'
base=$1
parent=${base%/*}
[[ -n $parent ]] || parent=/
resolved_parent=$(realpath -e -- "$parent") || fail 'backup parent directory does not exist'
[[ $parent == "$resolved_parent" && -d $parent ]] || fail 'backup parent must be a canonical directory without symlinks'
home=$(realpath -e -- "$2") || fail 'HOME_DIR does not exist'
[[ -d $home ]] || fail 'home path must be a directory'
[[ $base != / && $base != /home && $base != /boot ]] || fail 'backup directory must be a dedicated subvolume'
[[ $home == /home/* ]] || fail 'HOME_DIR must be inside /home'

path=$parent
while :; do
    [[ $(stat -c %u -- "$path") == 0 ]] || fail "path is not root-owned: $path"
    mode=$(stat -c %a -- "$path")
    (( (8#$mode & 0022) == 0 )) || fail "path is writable by group or others: $path"
    [[ $path != / ]] || break
    path=${path%/*}
    [[ -n $path ]] || path=/
done

for mountpoint in / /home; do
    [[ $(findmnt -rn -M "$mountpoint" -o FSTYPE) == btrfs ]] || fail "$mountpoint is not a Btrfs mount"
    [[ $(stat -c %i -- "$mountpoint") == 256 ]] || fail "$mountpoint is not a subvolume root"
    btrfs subvolume show "$mountpoint" >/dev/null || fail "cannot inspect $mountpoint subvolume"
done
[[ $(findmnt -rn -M /boot -o FSTYPE) == vfat ]] || fail '/boot is not a separate vfat mount'
root_uuid=$(findmnt -rn -M / -o UUID)
home_uuid=$(findmnt -rn -M /home -o UUID)
parent_uuid=$(findmnt -rn -T "$parent" -o UUID)
boot_uuid=$(findmnt -rn -M /boot -o UUID)
[[ -n $root_uuid && $root_uuid == "$home_uuid" && $root_uuid == "$parent_uuid" ]] || fail 'root, home, and backup must be on the same Btrfs filesystem'
[[ -n $boot_uuid ]] || fail 'cannot identify /boot filesystem'
[[ $(findmnt -rn -T "$parent" -o FSTYPE) == btrfs ]] || fail 'backup parent is not on Btrfs'
root_id=$(btrfs inspect-internal rootid /)
home_id=$(btrfs inspect-internal rootid /home)
[[ -n $root_id && -n $home_id && $root_id != "$home_id" ]] || fail 'root and home must be distinct subvolumes'
[[ $(findmnt -rn -T "$home" -o TARGET) == /home ]] || fail 'HOME_DIR is on another mount'
[[ $(btrfs inspect-internal rootid "$home") == "$home_id" ]] || fail 'HOME_DIR is in a nested subvolume'

if [[ ! -e $base && ! -L $base ]]; then
    parent_identity=$(stat -c '%d:%i' -- "$parent") || fail 'cannot inspect backup parent'
    btrfs subvolume create "$base" || fail 'cannot create backup subvolume'
    [[ $(realpath -e -- "$parent") == "$parent" && $(stat -c '%d:%i' -- "$parent") == "$parent_identity" ]] || fail 'backup parent changed during creation'
    [[ $(stat -c %u -- "$parent") == 0 ]] || fail 'backup parent ownership changed'
    mode=$(stat -c %a -- "$parent")
    (( (8#$mode & 0022) == 0 )) || fail 'backup parent permissions changed'
    [[ ! -L $base && -d $base && $(realpath -e -- "$base") == "$base" ]] || fail 'created backup path changed'
    [[ $(stat -c %u -- "$base") == 0 && $(stat -c %i -- "$base") == 256 ]] || fail 'created backup is not a root-owned subvolume'
    btrfs subvolume show "$base" >/dev/null || fail 'cannot inspect created backup subvolume'
    [[ $(findmnt -rn -T "$base" -o FSTYPE) == btrfs && $(findmnt -rn -T "$base" -o UUID) == "$root_uuid" ]] || fail 'created backup filesystem changed'
    created_id=$(btrfs inspect-internal rootid "$base")
    [[ -n $created_id && $created_id != "$root_id" && $created_id != "$home_id" ]] || fail 'created backup subvolume is not distinct'
    exec {base_fd}<"$base" || fail 'cannot open created backup subvolume'
    [[ $(btrfs inspect-internal rootid "/proc/self/fd/$base_fd") == "$created_id" ]] || fail 'created backup path changed'
    chmod 700 -- "/proc/self/fd/$base_fd" || fail 'cannot secure created backup subvolume'
    [[ $(realpath -e -- "$parent") == "$parent" && $(stat -c '%d:%i' -- "$parent") == "$parent_identity" ]] || fail 'backup parent changed during creation'
    [[ ! -L $base && $(realpath -e -- "$base") == "$base" && $(btrfs inspect-internal rootid "$base") == "$created_id" ]] || fail 'created backup path changed'
    exec {base_fd}<&-
fi
[[ ! -L $base && -d $base && $(realpath -e -- "$base") == "$base" ]] || fail 'backup path must be a directory without symlinks'
[[ $(stat -c %u -- "$base") == 0 ]] || fail 'backup subvolume is not root-owned'
[[ $(stat -c %a -- "$base") == 700 ]] || fail 'backup subvolume must have mode 0700'
base_uuid=$(findmnt -rn -T "$base" -o UUID)
[[ $root_uuid == "$base_uuid" ]] || fail 'backup is not on the root Btrfs filesystem'
[[ $(findmnt -rn -T "$base" -o FSTYPE) == btrfs ]] || fail 'backup directory is not on Btrfs'
[[ $(stat -c %i -- "$base") == 256 ]] || fail 'backup directory is not a subvolume root'
btrfs subvolume show "$base" >/dev/null || fail 'cannot inspect backup subvolume'
base_id=$(btrfs inspect-internal rootid "$base")
[[ -n $root_id && -n $home_id && -n $base_id && $root_id != "$home_id" && $base_id != "$root_id" && $base_id != "$home_id" ]] || fail 'root, home, and backup must be distinct subvolumes'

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