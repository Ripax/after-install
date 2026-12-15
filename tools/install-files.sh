#!/usr/bin/env bash
set -euo pipefail

repo=$1
home=$2
dry_run=$3
if [[ $dry_run != 0 && $dry_run != 1 ]]; then
    echo 'DRY_RUN must be 0 or 1' >&2
    exit 2
fi

tree_sources=("$repo/.config" "$repo/tools/bash")
tree_destinations=("$home/.config" "$home/MyWorks/bash")
for pair in 'MyWorks/bash:MyWorks/bash' 'tools/python:MyWorks/python' 'MyWorks/python:MyWorks/python'; do
    source_dir="$repo/${pair%%:*}"
    if [[ -d $source_dir ]]; then
        tree_sources+=("$source_dir")
        tree_destinations+=("$home/${pair#*:}")
    fi
done
file_sources=("$repo/tools/ohmyposh/oh-my-posh" "$repo/tools/ohmyposh/themes/htmldigger.json"
    "$repo/.bashrc" "$repo/.bashrc.local" "$repo/.bash_profile"
    "$repo/.gtkrc-2.0" "$repo/.gitconfig")
file_destinations=("$home/tools/bin/oh-my-posh" "$home/tools/ohmyposh/themes/htmldigger.json"
    "$home/.bashrc" "$home/.bashrc.local" "$home/.bash_profile"
    "$home/.gtkrc-2.0" "$home/.gitconfig")

for source_dir in "${tree_sources[@]}"; do
    if [[ ! -d $source_dir ]]; then printf 'Missing source directory: %q\n' "$source_dir" >&2; exit 1; fi
done
for source in "${file_sources[@]}"; do
    if [[ ! -f $source ]]; then printf 'Missing source file: %q\n' "$source" >&2; exit 1; fi
done

original_umask=$(umask)
umask 077
work_dir=$(mktemp -d "${TMPDIR:-/tmp}/after-install.XXXXXXXX")
journal="$work_dir/actions"
: >"$journal"
print_report() {
    local action category source destination backup
    printf '\nCompleted actions (chronological):\n'
    while IFS= read -r -d '' action && IFS= read -r -d '' category &&
        IFS= read -r -d '' source && IFS= read -r -d '' destination &&
        IFS= read -r -d '' backup; do
        printf '%s [%s]\n' "$action" "$category"
        [[ -z $source ]] || printf '  Source: %q\n' "$source"
        [[ -z $destination ]] || printf '  Destination: %q\n' "$destination"
        [[ -z $backup ]] || printf '  Backup: %q\n' "$backup"
    done <"$journal"
    printf 'Files were copied, not executed. Packages are separate: make install_dependencies.\n'
}
cleanup() {
    local status=$?
    if (( status != 0 )) && [[ -s $journal ]]; then
        printf '\nInstallation failed; completed actions follow. A failed operation may have left partial changes.\n' >&2
        print_report >&2
    fi
    rm -rf -- "$work_dir"
    exit "$status"
}
trap cleanup EXIT

for index in "${!tree_sources[@]}"; do
    if ! find "${tree_sources[index]}" -type f -print0 >"$work_dir/tree.$index"; then
        printf 'Unable to traverse source directory: %q\n' "${tree_sources[index]}" >&2
        exit 1
    fi
done

input_paths=()
remember_input() {
    local path=$1 parent resolved
    parent=${path%/*}
    [[ $parent != "$path" ]] || parent=.
    [[ -n $parent ]] || parent=/
    IFS= read -r -d '' resolved < <(realpath -z -e -- "$parent") || return 1
    input_paths+=("${resolved%/}/${path##*/}")
    IFS= read -r -d '' resolved < <(realpath -z -e -- "$path") || return 1
    input_paths+=("$resolved")
}
for index in "${!tree_sources[@]}"; do
    remember_input "${tree_sources[index]}"
    while IFS= read -r -d '' source; do remember_input "$source"; done <"$work_dir/tree.$index"
done
for source in "${file_sources[@]}"; do remember_input "$source"; done

same_install_file() {
    local source=$1 destination=$2 source_parent destination_parent
    source_parent=${source%/*}
    destination_parent=${destination%/*}
    [[ $source_parent != "$source" ]] || source_parent=.
    [[ $destination_parent != "$destination" ]] || destination_parent=.
    [[ -n $source_parent ]] || source_parent=/
    [[ -n $destination_parent ]] || destination_parent=/
    [[ ${source##*/} == "${destination##*/}" && $source_parent -ef $destination_parent ]] ||
        [[ ! -L $source && ! -L $destination && $source -ef $destination ]]
}
check_destination() {
    local source=$1 destination=$2 parent resolved input
    [[ -e $destination || -L $destination ]] || return 0
    same_install_file "$source" "$destination" && return 0
    parent=${destination%/*}
    [[ $parent != "$destination" ]] || parent=.
    [[ -n $parent ]] || parent=/
    IFS= read -r -d '' resolved < <(realpath -z -e -- "$parent") || return 1
    resolved="${resolved%/}/${destination##*/}"
    for input in "${input_paths[@]}"; do
        if [[ $input == "$resolved" ]] ||
            [[ -d $destination && ! -L $destination && $input == "$resolved/"* ]]; then
            printf 'Refusing to back up destination containing repository input: %q (input: %q)\n' "$destination" "$input" >&2
            return 1
        fi
    done
}
for index in "${!tree_sources[@]}"; do
    source_dir=${tree_sources[index]}
    destination_dir=${tree_destinations[index]}
    while IFS= read -r -d '' source; do
        check_destination "$source" "$destination_dir/${source#"$source_dir"/}"
    done <"$work_dir/tree.$index"
done
for index in "${!file_sources[@]}"; do
    check_destination "${file_sources[index]}" "${file_destinations[index]}"
done
umask "$original_umask"

if [[ $dry_run == 0 ]]; then
    if [[ ! -t 0 ]]; then
        printf 'A terminal is required for the privileged pre-install backup.\n' >&2
        exit 1
    fi
    backup_dir=${BACKUP_DIR:-/var/lib/after-install-backups}
    printf 'Preparing a local backup at %s: this modifies the system and may prompt for your sudo password. Snapshots are not an independent backup.\n' "$backup_dir" >&2
    sudo -- /bin/bash "$repo/tools/system-backup.sh" "$backup_dir" "$home"
fi

record() {
    printf '%s\0%s\0%s\0%s\0%s\0' "$1" "$2" "$3" "$4" "$5" >>"$journal"
}
ensure_directory() {
    local directory=$1 parent
    [[ -d $directory ]] && return 0
    parent=${directory%/*}
    [[ $parent != "$directory" ]] || parent=.
    [[ -n $parent ]] || parent=/
    ensure_directory "$parent"
    if [[ $dry_run == 1 ]]; then
        printf 'Would create directory %q\n' "$directory"
    else
        mkdir -- "$directory"
        record 'Created directory' 'Directory' '' "$directory" ''
    fi
}
install_file() {
    local source=$1 destination=$2 backup='' category='File' parent
    if [[ ! -f $source ]]; then printf 'Missing source file: %q\n' "$source" >&2; return 1; fi
    parent=${destination%/*}
    [[ $parent != "$destination" ]] || parent=.
    [[ -n $parent ]] || parent=/
    if same_install_file "$source" "$destination"; then
        if [[ $dry_run == 1 ]]; then
            printf 'Already in place: %q -> %q\n' "$source" "$destination"
        else
            record 'Already in place' 'File' "$source" "$destination" ''
        fi
        return
    fi
    ensure_directory "$parent"
    check_destination "$source" "$destination"
    if [[ -e $destination || -L $destination ]]; then
        backup="${destination}.backup.$(date +%Y%m%d-%H%M%S)"
        while [[ -e $backup || -L $backup ]]; do backup="${backup}.1"; done
        if [[ $dry_run == 1 ]]; then
            printf 'Would back up %q to %q\n' "$destination" "$backup"
        else
            mv -- "$destination" "$backup"
            record 'Backed up' 'Backup' '' "$destination" "$backup"
        fi
    fi
    if [[ $dry_run == 1 ]]; then
        printf 'Would copy %q to %q\n' "$source" "$destination"
        return
    fi
    case $source in
        *.desktop) category='Desktop entry' ;;
        *.sh|*.bash|*.py|*.pl|*.rb) category='Script' ;;
        *) [[ ! -x $source ]] || category='Executable' ;;
    esac
    cp -a -- "$source" "$destination"
    record 'Copied' "$category" "$source" "$destination" "$backup"
}

if [[ $dry_run == 1 ]]; then
    printf 'Preview only; later collisions may differ because no files are changed.\n'
fi
for directory in "$home/MyWorks/bash" "$home/tools/bin" "$home/tools/ohmyposh/themes" \
    "$home/software" "$home/.config" "$home/MyWorks/python"; do
    ensure_directory "$directory"
done
for index in "${!tree_sources[@]}"; do
    source_dir=${tree_sources[index]}
    destination_dir=${tree_destinations[index]}
    ensure_directory "$destination_dir"
    while IFS= read -r -d '' source; do
        install_file "$source" "$destination_dir/${source#"$source_dir"/}"
    done <"$work_dir/tree.$index"
done
for index in "${!file_sources[@]}"; do
    install_file "${file_sources[index]}" "${file_destinations[index]}"
done

if [[ $dry_run == 0 ]]; then
    if command -v python3 >/dev/null 2>&1 && python3 "$repo/tools/install-report.py" "$journal"; then
        :
    else
        print_report
    fi
fi