#!/bin/bash
set -euo pipefail
PATH=/usr/sbin:/usr/bin:/sbin:/bin
export PATH
umask 077

fail() { printf 'Restore failed: %s\n' "$*" >&2; exit 1; }
[[ $# == 4 ]] || fail 'expected BTRFS_TOP, BOOT_MOUNT, BACKUP_SET, and DRY_RUN'
(( EUID == 0 )) || fail 'must run as root from recovery media'
for command in btrfs findmnt rsync realpath stat mktemp python3 awk find sync readlink tee; do
    command -v "$command" >/dev/null || fail "missing command: $command"
done

top=$1
boot=$2
set_name=$3
dry_run=$4
[[ $dry_run == 0 || $dry_run == 1 ]] || fail 'DRY_RUN must be 0 or 1'
for path in "$top" "$boot"; do
    [[ $path == /* && $path != / && $path =~ ^/[a-zA-Z0-9_./-]+$ ]] || fail 'mount paths must be simple absolute paths'
    [[ -d $path && ! -L $path && $(realpath -e -- "$path") == "$path" ]] || fail "mount path is not a canonical directory: $path"
    ancestor=$path
    while :; do
        [[ $(stat -c %u -- "$ancestor") == 0 ]] || fail "mount path ancestor is not root-owned: $ancestor"
        mode=$(stat -c %a -- "$ancestor")
        (( (8#$mode & 0022) == 0 )) || fail "mount path ancestor is writable by group or others: $ancestor"
        [[ $ancestor == / ]] && break
        ancestor=${ancestor%/*}
        [[ -n $ancestor ]] || ancestor=/
    done
done
[[ $top != "$boot" && $boot != "$top"/* && $top != "$boot"/* ]] || fail 'mounts must be separate'
[[ $set_name =~ ^install-[0-9]{8}T[0-9]{6}Z-[a-zA-Z0-9]{8}$ ]] || fail 'BACKUP_SET must be an exact backup set name'
[[ $(findmnt -rn -M "$top" -o FSTYPE) == btrfs && $(findmnt -rn -M "$top" -o FSROOT) == / ]] || fail 'BTRFS_TOP must be the Btrfs top-level mount'
[[ $(btrfs inspect-internal rootid "$top") == 5 ]] || fail 'BTRFS_TOP must be subvolume ID 5'
[[ $(findmnt -rn -M "$boot" -o FSTYPE) == vfat && $(findmnt -rn -M "$boot" -o FSROOT) == / ]] || fail 'BOOT_MOUNT must be the root of a vfat filesystem'
[[ $(findmnt -rn -M "$top" -o PROPAGATION) == private && $(findmnt -rn -M "$boot" -o PROPAGATION) == private ]] || fail 'both mounts must have private propagation'
for path in "$top" "$boot"; do
    options=$(findmnt -rn -M "$path" -o VFS-OPTIONS)
    [[ ,$options, == *,rw,* ]] || fail "mount must be writable: $path"
done
python3 -I -c 'import ctypes; assert hasattr(ctypes.CDLL(None), "renameat2")' || fail 'Python 3 and libc renameat2 are required'

base_rel=var/lib/after-install-backups
base=$top/@/$base_rel
set_dir=$base/$set_name
for path in "$top" "$top/@" "$top/@/var" "$top/@/var/lib" "$base" "$set_dir" "$set_dir/root" "$set_dir/home" "$set_dir/boot" "$top/@home"; do
    [[ -d $path && ! -L $path && $(realpath -e -- "$path") == "$path" ]] || fail "unsafe or missing directory: $path"
    [[ $(stat -c %u -- "$path") == 0 ]] || fail "directory is not root-owned: $path"
    mode=$(stat -c %a -- "$path")
    (( (8#$mode & 0022) == 0 )) || fail "directory is writable by group or others: $path"
done
[[ $(stat -c %a -- "$base") == 700 ]] || fail 'backup subvolume must have mode 0700'
for file in manifest COMPLETE root-child-subvolumes home-child-subvolumes boot-verification; do
    path=$set_dir/$file
    [[ -f $path && ! -L $path && $(stat -c %u -- "$path") == 0 ]] || fail "unsafe or missing $file"
    mode=$(stat -c %a -- "$path")
    (( (8#$mode & 0022) == 0 )) || fail "unsafe permissions on $file"
done
[[ $(<"$set_dir/COMPLETE") == complete ]] || fail 'backup is incomplete'
[[ ! -s $set_dir/boot-verification ]] || fail 'backup boot verification is not clean'
manifest_value() {
    local key=$1 line value='' count=0
    while IFS= read -r line || [[ -n $line ]]; do
        if [[ $line == "$key: "* ]]; then
            value=${line#*: }
            count=$((count + 1))
        fi
    done <"$set_dir/manifest"
    [[ $count == 1 && -n $value ]] || return 1
    printf '%s' "$value"
}
[[ $(manifest_value 'Backup ID') == "$set_name" ]] || fail 'backup ID does not match the selected set'
root_uuid=$(manifest_value 'Btrfs UUID') || fail 'invalid Btrfs UUID in manifest'
boot_uuid=$(manifest_value 'Boot filesystem UUID') || fail 'invalid boot UUID in manifest'
[[ $root_uuid =~ ^[a-fA-F0-9-]+$ && $boot_uuid =~ ^[a-fA-F0-9-]+$ && $root_uuid != "$boot_uuid" ]] || fail 'invalid filesystem UUIDs'
[[ $(findmnt -rn -M "$top" -o UUID) == "$root_uuid" ]] || fail 'Btrfs UUID does not match manifest'
[[ $(findmnt -rn -M "$boot" -o UUID) == "$boot_uuid" ]] || fail 'boot UUID does not match manifest'
root_device=$(findmnt -rn -M "$top" -o MAJ:MIN)
boot_device=$(findmnt -rn -M "$boot" -o MAJ:MIN)
[[ $root_device =~ ^[0-9]+:[0-9]+$ && $boot_device =~ ^[0-9]+:[0-9]+$ && $root_device != "$boot_device" ]] || fail 'cannot distinguish mounted devices'
script_dir=$(realpath -e -- "${BASH_SOURCE[0]%/*}") || fail 'cannot resolve restore helper'
script_mount=$(findmnt -rn -T "$script_dir" -o MAJ:MIN,UUID) || fail 'cannot inspect restore helper filesystem'
read -r script_device script_uuid <<<"$script_mount"
[[ $script_device != "$root_device" && $script_device != "$boot_device" && $script_uuid != "$root_uuid" && $script_uuid != "$boot_uuid" ]] || fail 'restore helper must be on independent recovery media'

own_namespace=$(readlink /proc/self/ns/mnt) || fail 'cannot inspect mount namespace'
declare -A checked_namespaces=()
for namespace in /proc/[0-9]*/ns/mnt; do
    pid=${namespace#/proc/}; pid=${pid%%/*}
    if ! ns=$(readlink "$namespace"); then
        [[ ! -e /proc/$pid ]] && continue
        if ! IFS= read -r process_stat <"/proc/$pid/stat"; then
            [[ ! -e /proc/$pid ]] && continue
            fail "cannot inspect process $pid"
        fi
        [[ $process_stat == *') '* ]] || fail "unrecognized process status for PID $pid"
        read -r -a fields <<<"${process_stat##*) }"
        [[ ${fields[6]:-} =~ ^[0-9]+$ ]] || fail "cannot inspect process flags for PID $pid"
        (( (fields[6] & 0x00200000) != 0 )) && continue
        fail "cannot inspect mount namespace for PID $pid"
    fi
    [[ -z ${checked_namespaces[$ns]+present} ]] || continue
    checked_namespaces[$ns]=1
    mounts=$(findmnt -rna -N "$pid" -o TARGET,MAJ:MIN,FSTYPE,UUID) || { [[ ! -e /proc/$pid ]] && continue; fail "cannot inspect mounts for PID $pid"; }
    while read -r target device fstype uuid; do
        if [[ $fstype == btrfs || $fstype == vfat ]]; then
            [[ -n $uuid ]] || fail "cannot identify filesystem mounted at $target (PID $pid)"
        fi
        if [[ $ns == "$own_namespace" && ( $target == "$top"/* || $target == "$boot"/* ) ]]; then
            fail "unexpected mount below recovery mountpoint: $target"
        fi
        if [[ $device == "$root_device" || $device == "$boot_device" || $uuid == "$root_uuid" || $uuid == "$boot_uuid" ]]; then
            [[ $ns == "$own_namespace" ]] || fail "target filesystem is mounted in another namespace (PID $pid)"
            if [[ $device == "$root_device" || $uuid == "$root_uuid" ]]; then
                [[ $target == "$top" ]] || fail "Btrfs filesystem also mounted at $target"
            else
                [[ $target == "$boot" ]] || fail "boot filesystem also mounted at $target"
            fi
        fi
    done <<<"$mounts"
done

for path in "$top/@" "$top/@home" "$base" "$set_dir/root" "$set_dir/home"; do
    [[ $(stat -c %i -- "$path") == 256 ]] || fail "not a subvolume root: $path"
    btrfs subvolume show "$path" >/dev/null || fail "cannot inspect subvolume: $path"
done
root_id=$(btrfs inspect-internal rootid "$top/@")
home_id=$(btrfs inspect-internal rootid "$top/@home")
base_id=$(btrfs inspect-internal rootid "$base")
[[ $root_id =~ ^[0-9]+$ && $home_id =~ ^[0-9]+$ && $base_id =~ ^[0-9]+$ && $root_id != "$home_id" && $root_id != "$base_id" && $home_id != "$base_id" ]] || fail 'subvolumes are not distinct'
default_line=$(btrfs subvolume get-default "$top") || fail 'cannot inspect default subvolume'
[[ $default_line =~ ^ID\ ([0-9]+)\  ]] || fail 'unrecognized default subvolume'
default_id=${BASH_REMATCH[1]}
[[ $default_id == 5 || $default_id == "$root_id" ]] || fail 'unsupported default subvolume'
for snapshot in root home; do
    [[ $(btrfs property get -ts "$set_dir/$snapshot" ro) == ro=true ]] || fail "$snapshot snapshot is not read-only"
done
subvolume_field() {
    btrfs subvolume show "$1" | awk -F ': *' -v key="$2" '$1 ~ "^[[:space:]]*" key "$" {print $2}'
}
for pair in root:@ home:@home; do
    snapshot=${pair%%:*}; original=${pair#*:}
    source_uuid=$(subvolume_field "$top/$original" UUID)
    parent_uuid=$(subvolume_field "$set_dir/$snapshot" 'Parent UUID')
    [[ $source_uuid =~ ^[a-fA-F0-9-]+$ && $source_uuid == "$parent_uuid" ]] || fail "$snapshot snapshot is not from the current $original subvolume"
done
check_root_children() {
    local line child
    while IFS= read -r line || [[ -n $line ]]; do
        [[ -z $line ]] && continue
        [[ $line == *' path '* ]] || fail 'unrecognized subvolume listing'
        child=${line#* path }
        [[ $child == "@/$base_rel" || $child == "@/$base_rel/"* ]] || fail "unsupported root child subvolume: $child"
    done
}
children=$(btrfs subvolume list -o "$top/@") || fail 'cannot inspect root child subvolumes'
check_root_children <<<"$children"
check_root_children <"$set_dir/root-child-subvolumes"
children=$(btrfs subvolume list -o "$top/@home") || fail 'cannot inspect home child subvolumes'
[[ -z $children ]] || fail 'home has nested subvolumes which cannot be restored'
[[ ! -s $set_dir/home-child-subvolumes ]] || fail 'backup recorded nested home subvolumes'
unsafe=$(find "$set_dir/boot" -xdev ! -type d ! -type f -print -quit) || fail 'cannot inspect boot backup'
[[ -z $unsafe ]] || fail 'boot backup contains a symlink or special file'
boot_file=$(find "$set_dir/boot" -xdev -type f -print -quit) || fail 'cannot inspect boot backup files'
[[ -n $boot_file ]] || fail 'boot backup has no files'

printf 'Offline restore plan:\n  Btrfs: %s (%s)\n  Boot: %s (%s)\n  Backup: %s\n' "$top" "$root_uuid" "$boot" "$boot_uuid" "$set_dir"
printf 'The current @ and @home will be retained under new names. The boot filesystem will be replaced after a copy is retained on Btrfs.\n'
printf 'Snapshots exclude nested subvolumes and other filesystems. This cannot recover firmware settings or guarantee a bootable system.\n'
if [[ $dry_run == 1 ]]; then
    printf 'Preview only; no changes made.\n'
    exit 0
fi
[[ -t 0 ]] || fail 'interactive terminal required'
printf 'Type RESTORE %s to proceed: ' "$set_name"
IFS= read -r confirmation || fail 'confirmation was not read'
[[ $confirmation == "RESTORE $set_name" ]] || fail 'confirmation did not match'

work=$(mktemp -d "$top/after-install-restore-XXXXXXXX") || fail 'cannot create recovery directory'
log=$work/recovery.log
stage_root=$work/root
stage_home=$work/home
old_root=$work/original-root
old_home=$work/original-home
trap 'status=$?; if (( status != 0 )); then printf "Restore interrupted or failed. Retained recovery data and log: %s\nDo not reboot until the filesystem layout and boot contents are repaired.\n" "$work" >&2; fi' EXIT
record() { printf '%s\n' "$*" | tee -a "$log"; sync -f "$log"; sync -f "$work"; }
move_subvolume() {
    python3 -I -c 'import ctypes, os, sys
libc = ctypes.CDLL(None, use_errno=True)
result = libc.renameat2(-100, os.fsencode(sys.argv[1]), -100, os.fsencode(sys.argv[2]), 1)
if result:
    error = ctypes.get_errno()
    raise OSError(error, os.strerror(error), sys.argv[1], sys.argv[2])' "$1" "$2"
}
record "Recovery directory: $work"
record "Btrfs UUID: $root_uuid; boot UUID: $boot_uuid; backup set: $set_name"
record "Original destinations: $top/@ and $top/@home; originals will be retained at $old_root and $old_home"
record "Backup subvolume moves from $base to $old_root/$base_rel and then back to $base"
record 'Creating writable root snapshot'
btrfs subvolume snapshot "$set_dir/root" "$stage_root" || fail 'cannot stage root snapshot'
record 'Creating writable home snapshot'
btrfs subvolume snapshot "$set_dir/home" "$stage_home" || fail 'cannot stage home snapshot'
placeholder=$stage_root/$base_rel
[[ -d $placeholder && ! -L $placeholder && $(realpath -e -- "$placeholder") == "$placeholder" ]] || fail 'root snapshot lacks the backup subvolume placeholder'
contents=$(find "$placeholder" -mindepth 1 -maxdepth 1 -print -quit) || fail 'cannot inspect backup placeholder'
[[ -z $contents && $(stat -c %i -- "$placeholder") == 2 ]] || fail 'backup subvolume placeholder is not empty or has unexpected type'
mkdir -m 700 -- "$work/boot-before"
record 'Copying current boot filesystem to recovery directory'
rsync -rlt --modify-window=2 -- "$boot/" "$work/boot-before/" || fail 'cannot preserve current boot filesystem'
rsync -rltcn --delete --modify-window=2 --out-format='%i %n' -- "$boot/" "$work/boot-before/" >"$work/boot-before-verification" || fail 'cannot verify boot preservation'
[[ ! -s $work/boot-before-verification ]] || fail 'boot preservation differs from current boot filesystem'
sync -f "$work/boot-before"
record "Moving current root to $old_root"
move_subvolume "$top/@" "$old_root" || fail 'root rename failed'
[[ ! -e $top/@ && $(btrfs inspect-internal rootid "$old_root") == "$root_id" ]] || fail 'root move did not complete'
record "Moving current home to $old_home"
move_subvolume "$top/@home" "$old_home" || fail 'home rename failed'
[[ ! -e $top/@home && $(btrfs inspect-internal rootid "$old_home") == "$home_id" ]] || fail 'home move did not complete'
record "Moving staged root to $top/@"
move_subvolume "$stage_root" "$top/@" || fail 'staged root rename failed'
[[ ! -e $stage_root && -d $top/@ ]] || fail 'staged root move did not complete'
record "Moving staged home to $top/@home"
move_subvolume "$stage_home" "$top/@home" || fail 'staged home rename failed'
[[ ! -e $stage_home && -d $top/@home ]] || fail 'staged home move did not complete'
record 'Reattaching the retained backup subvolume to restored root'
rmdir -- "$base" || fail 'cannot remove backup placeholder'
move_subvolume "$old_root/$base_rel" "$base" || fail 'backup subvolume rename failed'
[[ ! -e $old_root/$base_rel && $(btrfs inspect-internal rootid "$base") == "$base_id" ]] || fail 'backup subvolume move did not complete'
if [[ $default_id == "$root_id" ]]; then
    record 'Updating default subvolume to restored root'
    btrfs subvolume set-default "$top/@" || fail 'cannot update default subvolume'
fi
record 'Replacing boot filesystem from backup'
rsync -rlt --delete --modify-window=2 -- "$base/$set_name/boot/" "$boot/" || fail 'boot restoration failed'
rsync -rltcn --delete --modify-window=2 --out-format='%i %n' -- "$base/$set_name/boot/" "$boot/" >"$work/boot-after-verification" || fail 'boot verification failed'
[[ ! -s $work/boot-after-verification ]] || fail 'restored boot filesystem differs from backup'
sync -f "$boot"
record 'Restore completed; originals and boot-before are retained. Review the system before rebooting manually.'
printf 'Recovery data: %s\nNo reboot was performed.\n' "$work"