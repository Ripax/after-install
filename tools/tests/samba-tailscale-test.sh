#!/usr/bin/env bash
set -euo pipefail

script=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)/bash/samba_tailscale
temp=$(mktemp -d)
trap 'rm -rf -- "$temp"' EXIT
REAL_GIT=$(command -v git || :)
REAL_TIMEOUT=$(command -v timeout)
export REAL_GIT REAL_TIMEOUT GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null GIT_ALLOW_PROTOCOL=file
mkdir -p "$temp/bin" "$temp/share folder" "$temp/usr/sbin" "$temp/run/systemd/system" "$temp/etc/systemd/system"
export TEST_DIR=$temp
export PATH="$temp/bin:$PATH"
export COLUMNS=80

printf '%s\n' \
    '#!/usr/bin/env bash' \
    'set -euo pipefail' \
    'name=${0##*/}' \
    'printf "%s" "$name" >> "$TEST_DIR/calls"' \
    'printf " <%s>" "$@" >> "$TEST_DIR/calls"' \
    'printf "\n" >> "$TEST_DIR/calls"' \
    'case "$name" in' \
    '    sudo) exec "$@" ;;' \
    '    ss) [[ ${MOCK_SS_ERROR:-0} == 0 ]] || exit 1; count=$(grep -c "^ss " "$TEST_DIR/calls"); if [[ ${MOCK_BUSY:-0} == 1 || ( ${MOCK_BUSY_AFTER:-0} == 1 && $count -gt 1 ) ]]; then printf "LISTEN 0 128 0.0.0.0:445 0.0.0.0:*\n"; fi ;;' \
    '    pacman) if [[ $1 == -Q && " ${MOCK_MISSING:-} " == *" $2 "* ]]; then exit 1; fi ;;' \
    '    dpkg-query) if [[ " ${MOCK_MISSING:-} " == *" ${@: -1} "* ]]; then exit 1; else printf installed; fi ;;' \
    '    rpm) [[ " ${MOCK_MISSING:-} " != *" ${@: -1} "* ]] ;;' \
    '    tailscale) case $1 in status) if [[ ${MOCK_OFFLINE:-0} == 1 && ! -e $TEST_DIR/connected ]]; then printf "{\"BackendState\":\"Stopped\"}\n"; else printf "{\"BackendState\":\"Running\",\"TailscaleIPs\":[\"%s\"]}\n" "${MOCK_IP:-100.100.10.20}"; fi ;; ip) printf "%s\n" "${MOCK_IP:-100.100.10.20}" ;; up) [[ ${MOCK_UP_FAIL:-0} == 0 ]] || exit 1; touch "$TEST_DIR/connected" ;; *) exit 1 ;; esac ;;' \
    '    ip) [[ "$*" == "-4 -o address show dev tailscale0 to "* ]] || exit 1; if [[ ${MOCK_IP_ABSENT:-0} == 0 ]]; then printf "1: tailscale0    inet %s/32 scope global tailscale0\n" "${MOCK_IP:-100.100.10.20}"; fi ;;' \
    '    testparm) cp -- "$2" "$TEST_DIR/generated.conf"; if [[ -n ${REAL_TESTPARM:-} ]]; then "$REAL_TESTPARM" -s "$2" >/dev/null; fi ;;' \
    '    install) if [[ ${@: -1} == /etc/systemd/system/samba-tailscale.service ]]; then cp -- "${@: -2:1}" "$TEST_DIR/generated.service"; fi ;;' \
    '    systemctl) case $1 in is-enabled) [[ ${MOCK_EXISTING_MASK:-} != "$2" ]] || { printf "masked\n"; exit 1; }; printf "not-found\n"; exit 1 ;; show) [[ ${MOCK_MASK_NOT_LOADED:-0} == 0 ]] && printf "masked\n" || printf "loaded\n" ;; daemon-reload) count=$(grep -c "^systemctl <daemon-reload>" "$TEST_DIR/calls"); [[ ${MOCK_RELOAD_FAIL:-0} != "$count" ]] || exit 1 ;; enable) [[ ${MOCK_START_FAIL:-0} != 1 || ${@: -1} != tailscaled.service ]] || exit 1 ;; esac ;;' \
    '    apt-cache) printf "  Candidate: %s\n" "${MOCK_CANDIDATE:-1.0}" ;;' \
    '    apt-get) if [[ " ${MOCK_MISSING:-} " == *" samba "* ]]; then [[ -x $TEST_DIR/usr/sbin/policy-rc.d ]] || exit 91; "$TEST_DIR/usr/sbin/policy-rc.d" && exit 92 || [[ $? == 101 ]] || exit 93; for unit in smbd.service nmbd.service samba-ad-dc.service samba.service; do [[ $(readlink "$TEST_DIR/run/systemd/system/$unit") == /dev/null ]] || exit 94; done; fi; if [[ ${MOCK_APT_SIGNAL:-0} == 1 ]]; then kill -TERM "$PPID"; fi; [[ ${MOCK_APT_FAIL:-0} == 0 ]] || exit 1 ;;' \
    '    ln) [[ -z ${MOCK_LN_FAIL:-} || ${@: -1} != "$TEST_DIR/run/systemd/system/$MOCK_LN_FAIL" ]] || exit 1; exec /bin/ln "$@" ;;' \
    '    rm) if [[ ${MOCK_CLEANUP_FAIL:-0} == 1 && ${@: -1} == "$TEST_DIR/run/systemd/system/smbd.service" ]]; then exit 1; fi; exec /bin/rm "$@" ;;' \
    '    timeout) exec "$REAL_TIMEOUT" "$@" ;;' \
    '    git)' \
    '        scenario=${MOCK_GIT:-unavailable}; head=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa; remote=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb' \
    '        if [[ $scenario == real ]]; then' \
    '            [[ ${MOCK_FETCH_FAIL:-0} != 1 || " $* " != *" fetch "* ]] || { printf "secret-credential\n" >&2; exit 1; }' \
    '            export GIT_ALLOW_PROTOCOL=file' \
    '            exec "$REAL_GIT" "$@"' \
    '        fi' \
    '        [[ $scenario != unavailable ]] || exit 1' \
    '        case "$*" in' \
    '            *"rev-parse --verify HEAD"*) printf "%s\n" "$head" ;;' \
    '            *"symbolic-ref --quiet --short HEAD"*) printf "develop\n" ;;' \
    '            *"config --get branch.develop.remote"*) [[ $scenario != no-remote ]] || exit 1; printf "origin\n" ;;' \
    '            *"config --get branch.develop.merge"*) printf "refs/heads/develop\n" ;;' \
    '            *"remote get-url"*) printf "/local-fixture\n" ;;' \
    '            *"status --porcelain"*) [[ $scenario != dirty ]] || printf "?? local-file\n" ;;' \
    '            *"ls-remote"*)' \
    '                [[ ${GIT_DIR:-} == /dev/null && ${GIT_CONFIG_GLOBAL:-} == /dev/null && ${GIT_TERMINAL_PROMPT:-} == 0 && ${GIT_ASKPASS:-} == /bin/false && ${SSH_ASKPASS:-} == /bin/false && ${GIT_SSH_COMMAND:-} == *BatchMode=yes* && "$*" == *credential.helper=* ]] || exit 1' \
    '                [[ $scenario != hang ]] || while :; do :; done' \
    '                [[ $scenario != offline ]] || { printf "secret-credential\n" >&2; exit 124; }' \
    '                case $scenario in current|dirty) remote=$head ;; collision) remote=aaaaaaaaaaaabbbbbbbbbbbbbbbbbbbbbbbbbbbb ;; malformed) printf "secret-credential\n"; exit 0 ;; esac' \
    '                printf "%s\trefs/heads/develop\n" "$remote" ;;' \
    '            *"cat-file -e"*) [[ $scenario != unknown && $scenario != collision ]] ;;' \
    '            *"merge-base --is-ancestor HEAD"*) case $scenario in update) exit 0 ;; ancestry-error) exit 2 ;; *) exit 1 ;; esac ;;' \
    '            *"merge-base --is-ancestor"*) [[ $scenario == ahead ]] ;;' \
    '            *"rev-parse --is-shallow-repository"*) [[ $scenario != shallow ]] && printf "false\n" || printf "true\n" ;;' \
    '            *) exit 1 ;;' \
    '        esac ;;' \
    '    smbpasswd|dnf|smbd) : ;;' \
    '    *) exit 1 ;;' \
    'esac' > "$temp/bin/mock"
chmod +x "$temp/bin/mock"
for command in sudo ss pacman dpkg-query rpm tailscale ip testparm install smbpasswd systemctl apt-get apt-cache dnf smbd rm git timeout; do
    ln -s mock "$temp/bin/$command"
done
ln -s mock "$temp/bin/ln"

sed -e "s|^\. /etc/os-release$|. \"$temp/os-release\"|" \
    -e "s|/usr/sbin/|$temp/usr/sbin/|g" \
    -e "s|runtime=/run/systemd/system persistent=/etc/systemd/system|runtime=$temp/run/systemd/system persistent=$temp/etc/systemd/system|" \
    "$script" > "$temp/fixture-script"
script=$temp/fixture-script
printf 'ID=ubuntu\n' > "$temp/os-release"

for scenario in current dirty update ahead diverged shallow unknown collision offline hang no-remote ancestry-error malformed unavailable; do
    : > "$temp/calls"
    if env MOCK_GIT="$scenario" MOCK_BUSY=1 bash "$script" > "$temp/output" 2>&1; then
        printf 'Busy listener unexpectedly accepted for Git scenario %s\n' "$scenario" >&2; exit 1
    fi
    grep -Fq 'SAMBA / TAILSCALE' "$temp/output"
    grep -Fq 'Author: Ripax (repository: Ripax)' "$temp/output" || { cat "$temp/output" >&2; exit 1; }
    grep -Fq 'TCP port 445 is already in use' "$temp/output"
    if LC_ALL=C grep -q $'\033' "$temp/output"; then printf 'ANSI color in piped output\n' >&2; exit 1; fi
    ! grep -Fq 'secret-credential' "$temp/output"
    case $scenario in
        current) grep -Fq 'Status: Up to date' "$temp/output" ;;
        dirty) grep -Fq 'Commits match; local changes present' "$temp/output" ;;
        update) grep -Fq 'Status: Update available' "$temp/output" ;;
        ahead) grep -Fq 'Status: Local ahead' "$temp/output" ;;
        diverged) grep -Fq 'Status: Diverged' "$temp/output" ;;
        shallow|unknown|collision|ancestry-error) grep -Fq 'Status: Not established' "$temp/output" ;;
        offline|hang) grep -Fq 'Remote unavailable or timed out' "$temp/output" ;;
        no-remote) grep -Fq 'No configured upstream branch' "$temp/output"; ! grep -Fq '<ls-remote>' "$temp/calls" ;;
        malformed|unavailable) grep -Fq 'Status: Update check failed' "$temp/output" ;;
    esac
    if [[ $scenario != unavailable ]]; then grep -Fq 'Current: aaaaaaaaaaaa (checkout)' "$temp/output"; fi
    if [[ $scenario == update ]]; then
        grep -Fq 'Latest:  bbbbbbbbbbbb' "$temp/output"
        grep -Fq 'timeout <-k> <1s> <5s> <git>' "$temp/calls"
    fi
done

: > "$temp/calls"
bash "$script" --help > "$temp/output" 2>&1
grep -Fq 'Usage:' "$temp/output"
! grep -q '^git ' "$temp/calls"

mkdir "$temp/no-git-bin"
for command in bash dirname grep python3 timeout; do ln -s "$(command -v "$command")" "$temp/no-git-bin/$command"; done
for command in sudo systemctl ss ip; do ln -s "$temp/bin/mock" "$temp/no-git-bin/$command"; done
if env PATH="$temp/no-git-bin" MOCK_BUSY=1 /bin/bash "$script" > "$temp/output" 2>&1; then
    printf 'Busy listener unexpectedly accepted without Git\n' >&2; exit 1
fi
grep -Fq 'Git is unavailable' "$temp/output"

mkdir "$temp/no-timeout-bin"
for command in bash dirname grep python3; do ln -s "$(command -v "$command")" "$temp/no-timeout-bin/$command"; done
for command in sudo systemctl ss ip git; do ln -s "$temp/bin/mock" "$temp/no-timeout-bin/$command"; done
if env PATH="$temp/no-timeout-bin" MOCK_BUSY=1 /bin/bash "$script" > "$temp/output" 2>&1; then
    printf 'Busy listener unexpectedly accepted without timeout\n' >&2; exit 1
fi
grep -Fq 'timeout command unavailable; check skipped' "$temp/output"

if [[ -n $REAL_GIT ]]; then
    "$REAL_GIT" -c init.templateDir= -c init.defaultBranch=main init -q "$temp/git-repo"
    "$REAL_GIT" -c init.templateDir= init --bare -q "$temp/remote.git"
    "$REAL_GIT" -C "$temp/git-repo" config user.name 'Fixture Author'
    "$REAL_GIT" -C "$temp/git-repo" config user.email 'fixture@example.invalid'
    cp "$script" "$temp/git-repo/fixture-script"
    printf 'first\n' > "$temp/git-repo/content"
    "$REAL_GIT" -C "$temp/git-repo" add fixture-script content
    "$REAL_GIT" -C "$temp/git-repo" -c core.hooksPath=/dev/null commit -qm first
    first=$("$REAL_GIT" -C "$temp/git-repo" rev-parse HEAD)
    printf 'second\n' > "$temp/git-repo/content"
    "$REAL_GIT" -C "$temp/git-repo" add content
    "$REAL_GIT" -C "$temp/git-repo" -c core.hooksPath=/dev/null commit -qm second
    second=$("$REAL_GIT" -C "$temp/git-repo" rev-parse HEAD)
    "$REAL_GIT" -C "$temp/git-repo" remote add origin "$temp/remote.git"
    "$REAL_GIT" -C "$temp/git-repo" config branch.main.remote origin
    "$REAL_GIT" -C "$temp/git-repo" config branch.main.merge refs/heads/main
    "$REAL_GIT" -C "$temp/git-repo" push -q origin HEAD:refs/heads/main
    for relation in current update ahead diverged; do
        case $relation in
            current) "$REAL_GIT" -C "$temp/git-repo" update-ref refs/heads/main "$second" ;;
            update) "$REAL_GIT" -C "$temp/git-repo" update-ref refs/heads/main "$first" ;;
            ahead) "$REAL_GIT" --git-dir="$temp/remote.git" update-ref refs/heads/main "$first"; "$REAL_GIT" -C "$temp/git-repo" update-ref refs/heads/main "$second" ;;
            diverged)
                "$REAL_GIT" --git-dir="$temp/remote.git" update-ref refs/heads/main "$second"
                tree=$("$REAL_GIT" -C "$temp/git-repo" rev-parse "$first^{tree}")
                side=$(printf 'side\n' | "$REAL_GIT" -C "$temp/git-repo" commit-tree "$tree" -p "$first")
                "$REAL_GIT" -C "$temp/git-repo" update-ref refs/heads/main "$side" ;;
        esac
        if env MOCK_GIT=real MOCK_BUSY=1 bash "$temp/git-repo/fixture-script" > "$temp/output" 2>&1; then
            printf 'Busy listener unexpectedly accepted in real Git fixture\n' >&2; exit 1
        fi
        case $relation in
            current) grep -Fq 'Status: Up to date' "$temp/output" ;;
            update) grep -Fq 'Status: Update available' "$temp/output" ;;
            ahead) grep -Fq 'Status: Local ahead' "$temp/output" ;;
            diverged) grep -Fq 'Status: Diverged' "$temp/output" ;;
        esac
    done

    mkdir "$temp/git-check-tmp"
    "$REAL_GIT" -C "$temp/git-repo" update-ref refs/heads/main "$second"
    remote_new=$(printf 'remote new\n' | "$REAL_GIT" --git-dir="$temp/remote.git" -c user.name='Fixture Author' -c user.email=fixture@example.invalid commit-tree "$tree" -p "$second")
    "$REAL_GIT" --git-dir="$temp/remote.git" update-ref refs/heads/main "$remote_new"
    if "$REAL_GIT" -C "$temp/git-repo" cat-file -e "$remote_new^{commit}" 2>/dev/null; then
        printf 'Remote fixture commit unexpectedly present locally\n' >&2; exit 1
    fi
    "$REAL_GIT" -C "$temp/git-repo" for-each-ref > "$temp/refs-before"
    find "$temp/git-repo/.git/objects" -type f -printf '%P\n' | sort > "$temp/objects-before"
    "$REAL_GIT" -C "$temp/git-repo" status --porcelain > "$temp/status-before"
    for relation in update fetch-failure diverged; do
        if [[ $relation == diverged ]]; then
            "$REAL_GIT" -C "$temp/git-repo" update-ref refs/heads/main "$side"
        fi
        if env MOCK_GIT=real MOCK_BUSY=1 MOCK_FETCH_FAIL="$([[ $relation == fetch-failure ]] && printf 1 || printf 0)" TMPDIR="$temp/git-check-tmp" bash "$temp/git-repo/fixture-script" > "$temp/output" 2>&1; then
            printf 'Busy listener unexpectedly accepted in remote Git fixture\n' >&2; exit 1
        fi
        case $relation in
            update) grep -Fq 'Status: Update available' "$temp/output" ;;
            fetch-failure) grep -Fq 'Status: Not established' "$temp/output" ;;
            diverged) grep -Fq 'Status: Diverged' "$temp/output" ;;
        esac
        ! grep -Fq 'secret-credential' "$temp/output"
        [[ -z $(find "$temp/git-check-tmp" -mindepth 1 -print -quit) ]]
        if [[ $relation != diverged ]]; then
            "$REAL_GIT" -C "$temp/git-repo" for-each-ref > "$temp/refs-after"
            find "$temp/git-repo/.git/objects" -type f -printf '%P\n' | sort > "$temp/objects-after"
            "$REAL_GIT" -C "$temp/git-repo" status --porcelain > "$temp/status-after"
            cmp "$temp/refs-before" "$temp/refs-after"
            cmp "$temp/objects-before" "$temp/objects-after"
            cmp "$temp/status-before" "$temp/status-after"
        fi
    done

    "$REAL_GIT" clone -q --depth=1 --branch main "file://$temp/remote.git" "$temp/shallow-repo"
    cp "$script" "$temp/shallow-repo/fixture-script"
    "$REAL_GIT" --git-dir="$temp/remote.git" update-ref refs/heads/main "$second"
    if env MOCK_GIT=real MOCK_BUSY=1 TMPDIR="$temp/git-check-tmp" bash "$temp/shallow-repo/fixture-script" > "$temp/output" 2>&1; then
        printf 'Busy listener unexpectedly accepted in shallow ahead fixture\n' >&2; exit 1
    fi
    grep -Fq 'Status: Local ahead' "$temp/output"
    remote_side=$(printf 'remote side\n' | "$REAL_GIT" --git-dir="$temp/remote.git" -c user.name='Fixture Author' -c user.email=fixture@example.invalid commit-tree "$tree" -p "$first")
    "$REAL_GIT" --git-dir="$temp/remote.git" update-ref refs/heads/main "$remote_side"
    if env MOCK_GIT=real MOCK_BUSY=1 TMPDIR="$temp/git-check-tmp" bash "$temp/shallow-repo/fixture-script" > "$temp/output" 2>&1; then
        printf 'Busy listener unexpectedly accepted in shallow Git fixture\n' >&2; exit 1
    fi
    grep -Fq 'Status: Not established' "$temp/output"
    [[ -z $(find "$temp/git-check-tmp" -mindepth 1 -print -quit) ]]

    "$REAL_GIT" --git-dir="$temp/remote.git" update-ref refs/heads/main "$remote_new"
    "$REAL_GIT" -C "$temp/git-repo" worktree add -q -b fixture-worktree "$temp/linked-worktree" "$second"
    "$REAL_GIT" -C "$temp/linked-worktree" config branch.fixture-worktree.remote origin
    "$REAL_GIT" -C "$temp/linked-worktree" config branch.fixture-worktree.merge refs/heads/main
    if env MOCK_GIT=real MOCK_BUSY=1 TMPDIR="$temp/git-check-tmp" bash "$temp/linked-worktree/fixture-script" > "$temp/output" 2>&1; then
        printf 'Busy listener unexpectedly accepted in linked-worktree fixture\n' >&2; exit 1
    fi
    grep -Fq 'Status: Update available' "$temp/output"
    [[ -z $(find "$temp/git-check-tmp" -mindepth 1 -print -quit) ]]

    remote_deep=$second
    for ((commit_number=0; commit_number<130; commit_number++)); do
        remote_deep=$(printf 'deep %s\n' "$commit_number" | "$REAL_GIT" --git-dir="$temp/remote.git" -c user.name='Fixture Author' -c user.email=fixture@example.invalid commit-tree "$tree" -p "$remote_deep")
    done
    "$REAL_GIT" --git-dir="$temp/remote.git" update-ref refs/heads/main "$remote_deep"
    if env MOCK_GIT=real MOCK_BUSY=1 TMPDIR="$temp/git-check-tmp" bash "$temp/linked-worktree/fixture-script" > "$temp/output" 2>&1; then
        printf 'Busy listener unexpectedly accepted in deep-history fixture\n' >&2; exit 1
    fi
    grep -Fq 'Status: Not established' "$temp/output"
    [[ -z $(find "$temp/git-check-tmp" -mindepth 1 -print -quit) ]]

    "$REAL_GIT" --git-dir="$temp/remote.git" update-ref refs/heads/main "$second"
    "$REAL_GIT" --git-dir="$temp/remote.git" config uploadpack.allowFilter true
    "$REAL_GIT" clone -q --no-checkout --filter=blob:none --branch main "file://$temp/remote.git" "$temp/partial-repo"
    cp "$script" "$temp/partial-repo/fixture-script"
    blob=$("$REAL_GIT" -C "$temp/partial-repo" rev-parse 'HEAD:content')
    if "$REAL_GIT" --no-lazy-fetch -C "$temp/partial-repo" cat-file -e "$blob" 2>/dev/null; then
        printf 'Partial-clone fixture unexpectedly contains its blob\n' >&2; exit 1
    fi
    "$REAL_GIT" --git-dir="$temp/remote.git" update-ref refs/heads/main "$remote_new"
    find "$temp/partial-repo/.git/objects" -type f -printf '%P\n' | sort > "$temp/partial-objects-before"
    if env MOCK_GIT=real MOCK_BUSY=1 TMPDIR="$temp/git-check-tmp" bash "$temp/partial-repo/fixture-script" > "$temp/output" 2>&1; then
        printf 'Busy listener unexpectedly accepted in partial-clone fixture\n' >&2; exit 1
    fi
    grep -Fq 'Status: Update available' "$temp/output"
    find "$temp/partial-repo/.git/objects" -type f -printf '%P\n' | sort > "$temp/partial-objects-after"
    cmp "$temp/partial-objects-before" "$temp/partial-objects-after"
    [[ -z $(find "$temp/git-check-tmp" -mindepth 1 -print -quit) ]]

    "$REAL_GIT" -C "$temp/git-repo" config filter.fixture.clean "touch '$temp/filter-ran'; cat"
    printf 'content filter=fixture\n' > "$temp/git-repo/.gitattributes"
    printf 'modified\n' > "$temp/git-repo/content"
    if env MOCK_GIT=real MOCK_BUSY=1 TMPDIR="$temp/git-check-tmp" bash "$temp/git-repo/fixture-script" > "$temp/output" 2>&1; then
        printf 'Busy listener unexpectedly accepted in filter fixture\n' >&2; exit 1
    fi
    grep -Fq 'local changes unknown' "$temp/output"
    [[ ! -e $temp/filter-ran ]]
fi

for width in 1 8 20 80; do
    if env COLUMNS="$width" MOCK_GIT=current MOCK_BUSY=1 bash "$script" > "$temp/output" 2>&1; then
        printf 'Busy listener unexpectedly accepted at width %s\n' "$width" >&2; exit 1
    fi
    python3 -c 'import sys; lines = open(sys.argv[1]).read().split("\n\n", 1)[0].splitlines(); assert lines and all(len(line) <= int(sys.argv[2]) for line in lines), lines' "$temp/output" "$width"
done

if command -v script >/dev/null 2>&1; then
    for terminal_case in 'color current 🟢' 'color update 🟡' 'color offline 🔴' 'no-color update 🟡' 'empty-no-color update 🟡'; do
        read -r mode scenario icon <<< "$terminal_case"
        case $mode in color) color_env='-u NO_COLOR' ;; no-color) color_env='NO_COLOR=1' ;; *) color_env='NO_COLOR=' ;; esac
        if script -q -e -c "env $color_env TERM=xterm LC_ALL=C.UTF-8 COLUMNS=20 MOCK_GIT=$scenario MOCK_BUSY=1 bash '$script' </dev/null" /dev/null > "$temp/output" 2>&1; then
            printf 'Busy listener unexpectedly accepted in a terminal\n' >&2; exit 1
        fi
        python3 -c 'import re, sys, unicodedata; data = open(sys.argv[1]).read(); header = data.split("\n\n", 1)[0]; clean = re.sub(r"\x1b\[[0-9;]*m", "", header); lines = clean.splitlines(); assert sys.argv[3] in clean; assert all(sum(2 if unicodedata.east_asian_width(char) in "WF" else 1 for char in line) <= 20 for line in lines if line.startswith(("+", "|"))), lines; assert ("\x1b[" in header) == (sys.argv[2] == "color")' "$temp/output" "$mode" "$icon"
    done
fi

python3 - "$script" "$temp/nonexistent-share" <<'PY'
import os
import pty
import select
import subprocess
import sys
import time

master, slave = pty.openpty()
env = dict(os.environ, MOCK_GIT="current", MOCK_BUSY="0", TERM="xterm", COLUMNS="76")
process = subprocess.Popen(["bash", sys.argv[1]], stdin=slave, stdout=slave, stderr=slave, env=env)
os.close(slave)
output = b""
sent = False
deadline = time.monotonic() + 10
try:
    while time.monotonic() < deadline:
        ready, _, _ = select.select([master], [], [], 0.2)
        if ready:
            try:
                chunk = os.read(master, 4096)
            except OSError:
                break
            if not chunk:
                break
            output += chunk
            if not sent and b"Folder to share" in output:
                os.write(master, os.fsencode(sys.argv[2]) + b"\n")
                sent = True
        if process.poll() is not None and not ready:
            break
    process.wait(timeout=2)
finally:
    if process.poll() is None:
        process.kill()
        process.wait()
    os.close(master)
assert sent and process.returncode != 0, output
assert output.index(b"SAMBA / TAILSCALE") < output.index(b"Folder to share"), output
assert b"existing absolute path" in output, output
PY

username=$(id -un)
if ! printf '%s\n%s\ny\n' "$temp/share folder" "$username" | \
    env MOCK_MISSING=tailscale bash "$script" > "$temp/output" 2>&1; then
    cat "$temp/output" >&2
    exit 1
fi

grep -Fq 'interfaces = 100.100.10.20/32' "$temp/generated.conf"
grep -Fq 'hosts allow = 100.64.0.0/255.192.0.0' "$temp/generated.conf"
grep -Fq 'guest ok = no' "$temp/generated.conf"
grep -Fq "valid users = $username" "$temp/generated.conf"
grep -Fq "path = $temp/share folder" "$temp/generated.conf"
grep -Fq 'smb://100.100.10.20/Phone' "$temp/output"
grep -Fq 'smbpasswd <-c> </etc/samba/smb-tailscale.conf> <-a>' "$temp/calls"
grep -Fq 'systemctl <enable> <--now> <samba-tailscale.service>' "$temp/calls"
grep -Fq 'StartLimitIntervalSec=0' "$temp/generated.service"
grep -Fq 'RestartSec=10' "$temp/generated.service"
grep -Fq 'status.get("BackendState") == "Running"' "$temp/generated.service"
grep -Fq '"inet 100.100.10.20/" in addresses' "$temp/generated.service"
grep -Fq '"dev", "tailscale0"' "$temp/generated.service"
if [[ ${CHECK_SYSTEMD_UNIT:-0} == 1 ]]; then
    systemd-analyze verify "$temp/generated.service"
fi
readiness_test='import shlex, subprocess, sys; line = next(line for line in open(sys.argv[1]) if line.startswith("ExecStartPre=")); sys.exit(subprocess.run(shlex.split(line.partition("=")[2])).returncode)'
python3 -c "$readiness_test" "$temp/generated.service"
if env MOCK_OFFLINE=1 python3 -c "$readiness_test" "$temp/generated.service"; then
    printf 'Service readiness accepted stopped Tailscale\n' >&2; exit 1
fi
if env MOCK_IP_ABSENT=1 python3 -c "$readiness_test" "$temp/generated.service"; then
    printf 'Service readiness accepted a missing Tailscale address\n' >&2; exit 1
fi
if env MOCK_IP=100.100.10.21 python3 -c "$readiness_test" "$temp/generated.service"; then
    printf 'Service readiness accepted a changed Tailscale address\n' >&2; exit 1
fi

for distro in arch manjaro debian ubuntu fedora; do
    printf 'ID=%s\n' "$distro" > "$temp/os-release"
    : > "$temp/calls"
    if [[ $distro == arch || $distro == manjaro ]]; then
        if ! printf '%s\n%s\ny\n' "$temp/share folder" "$username" | \
            env MOCK_MISSING='samba tailscale' bash "$temp/fixture-script" > "$temp/output" 2>&1; then
            cat "$temp/output" >&2; exit 1
        fi
        grep -Fq 'pacman <-S> <--needed> <--> <samba> <tailscale>' "$temp/calls"
    elif [[ $distro == ubuntu ]]; then
        if ! printf '%s\n%s\ny\n' "$temp/share folder" "$username" | \
            env MOCK_MISSING='samba tailscale' bash "$temp/fixture-script" > "$temp/output" 2>&1; then
            cat "$temp/output" >&2; exit 1
        fi
        grep -Fq 'apt-get <install> <--> <samba> <tailscale>' "$temp/calls"
        [[ ! -e $temp/usr/sbin/policy-rc.d && ! -L $temp/run/systemd/system/smbd.service ]]
    else
        if printf '%s\n%s\n' "$temp/share folder" "$username" | \
            env MOCK_MISSING='samba tailscale' bash "$temp/fixture-script" > "$temp/output" 2>&1; then
            printf 'Missing Samba was accepted on %s\n' "$distro" >&2; exit 1
        fi
        grep -Fq 'package installation can start a default wildcard listener' "$temp/output"
        ! grep -Eq '^(install|smbpasswd|apt-get|dnf) |^pacman <-S>' "$temp/calls"
    fi
    : > "$temp/calls"
    if printf '%s\n%s\ny\n' "$temp/share folder" "$username" | \
        env MOCK_MISSING=tailscale MOCK_BUSY_AFTER=1 bash "$temp/fixture-script" > "$temp/output" 2>&1; then
        printf 'Post-install listener was accepted on %s\n' "$distro" >&2; exit 1
    fi
    grep -Fq 'TCP port 445 is already in use' "$temp/output"
    case $distro in
        arch|manjaro) grep -Fq 'pacman <-S> <--needed> <--> <tailscale>' "$temp/calls" ;;
        debian|ubuntu) grep -Fq 'apt-get <install> <--> <tailscale>' "$temp/calls" ;;
        fedora) grep -Fq 'dnf <install> <--> <tailscale>' "$temp/calls" ;;
    esac
    ! grep -Eq '^(install|smbpasswd) ' "$temp/calls"
done

printf 'ID=ubuntu\n' > "$temp/os-release"
: > "$temp/calls"
if printf '%s\n%s\nn\n' "$temp/share folder" "$username" | env MOCK_MISSING=samba bash "$script" > "$temp/output" 2>&1; then
    printf 'Guarded installation cancellation was accepted\n' >&2; exit 1
fi
[[ ! -e $temp/usr/sbin/policy-rc.d && ! -L $temp/run/systemd/system/smbd.service ]]
! grep -Eq '^apt-get |^systemctl <daemon-reload>' "$temp/calls"

for failure in MOCK_APT_FAIL MOCK_APT_SIGNAL MOCK_RELOAD_FAIL MOCK_MASK_NOT_LOADED; do
    : > "$temp/calls"
    if printf '%s\n%s\ny\n' "$temp/share folder" "$username" | \
        env MOCK_MISSING=samba "$failure=1" bash "$temp/fixture-script" > "$temp/output" 2>&1; then
        printf 'Guarded installation unexpectedly succeeded for %s\n' "$failure" >&2; exit 1
    fi
    [[ ! -e $temp/usr/sbin/policy-rc.d ]]
    for service in smbd nmbd samba-ad-dc samba; do [[ ! -L $temp/run/systemd/system/$service.service ]]; done
    if [[ $failure == MOCK_RELOAD_FAIL || $failure == MOCK_MASK_NOT_LOADED ]]; then ! grep -q '^apt-get ' "$temp/calls"; fi
done

: > "$temp/calls"
if printf '%s\n%s\ny\n' "$temp/share folder" "$username" | \
    env MOCK_MISSING=samba MOCK_RELOAD_FAIL=2 bash "$script" > "$temp/output" 2>&1; then
    printf 'Cleanup reload failure was accepted\n' >&2; exit 1
fi
grep -Fq 'Temporary protection cleanup failed' "$temp/output"
[[ ! -e $temp/usr/sbin/policy-rc.d && ! -L $temp/run/systemd/system/smbd.service ]]

: > "$temp/calls"
if printf '%s\n%s\ny\n' "$temp/share folder" "$username" | \
    env MOCK_MISSING=samba MOCK_LN_FAIL=nmbd.service bash "$script" > "$temp/output" 2>&1; then
    printf 'Partial mask setup failure was accepted\n' >&2; exit 1
fi
grep -Fq 'Cannot install runtime mask' "$temp/output"
[[ ! -e $temp/usr/sbin/policy-rc.d && ! -L $temp/run/systemd/system/smbd.service ]]
! grep -q '^apt-get ' "$temp/calls"

: > "$temp/calls"
if printf '%s\n%s\ny\n' "$temp/share folder" "$username" | \
    env MOCK_MISSING=samba MOCK_APT_FAIL=1 MOCK_BUSY_AFTER=1 bash "$script" > "$temp/output" 2>&1; then
    printf 'Failed apt with listener was accepted\n' >&2; exit 1
fi
grep -Fq 'TCP port 445 is already in use' "$temp/output"
[[ ! -e $temp/usr/sbin/policy-rc.d && ! -L $temp/run/systemd/system/smbd.service ]]

: > "$temp/calls"
if printf '%s\n%s\ny\n' "$temp/share folder" "$username" | \
    env MOCK_MISSING=samba MOCK_BUSY_AFTER=1 bash "$script" > "$temp/output" 2>&1; then
    printf 'Post-install Samba listener was accepted\n' >&2; exit 1
fi
grep -Fq 'TCP port 445 is already in use' "$temp/output"
[[ ! -e $temp/usr/sbin/policy-rc.d && ! -L $temp/run/systemd/system/smbd.service ]]
! grep -Eq '^(install|smbpasswd) ' "$temp/calls"

: > "$temp/calls"
if printf '%s\n%s\ny\n' "$temp/share folder" "$username" | \
    env MOCK_MISSING=samba MOCK_CLEANUP_FAIL=1 bash "$temp/fixture-script" > "$temp/output" 2>&1; then
    printf 'Cleanup failure was accepted\n' >&2; exit 1
fi
grep -Fq 'Temporary protection cleanup failed' "$temp/output"
[[ -L $temp/run/systemd/system/smbd.service && ! -e $temp/usr/sbin/policy-rc.d ]]
/bin/rm -- "$temp/run/systemd/system/smbd.service"

printf 'existing policy\n' > "$temp/usr/sbin/policy-rc.d"
: > "$temp/calls"
if printf '%s\n%s\ny\n' "$temp/share folder" "$username" | env MOCK_MISSING=samba bash "$temp/fixture-script" > "$temp/output" 2>&1; then
    printf 'Existing policy was accepted\n' >&2; exit 1
fi
grep -Fq 'existing policy' "$temp/usr/sbin/policy-rc.d"
grep -Fq 'Existing ' "$temp/output"
! grep -q '^apt-get ' "$temp/calls"
/bin/rm -- "$temp/usr/sbin/policy-rc.d"

ln -s "$temp/missing-policy-target" "$temp/usr/sbin/policy-rc.d"
: > "$temp/calls"
if printf '%s\n%s\ny\n' "$temp/share folder" "$username" | env MOCK_MISSING=samba bash "$script" > "$temp/output" 2>&1; then
    printf 'Existing policy symlink was accepted\n' >&2; exit 1
fi
[[ -L $temp/usr/sbin/policy-rc.d ]]
! grep -q '^apt-get ' "$temp/calls"
/bin/rm -- "$temp/usr/sbin/policy-rc.d"

for location in "$temp/run/systemd/system" "$temp/etc/systemd/system"; do
    ln -s /dev/null "$location/nmbd.service"
    : > "$temp/calls"
    if printf '%s\n%s\ny\n' "$temp/share folder" "$username" | env MOCK_MISSING=samba bash "$temp/fixture-script" > "$temp/output" 2>&1; then
        printf 'Existing mask was accepted\n' >&2; exit 1
    fi
    [[ $(readlink "$location/nmbd.service") == /dev/null ]]
    ! grep -q '^apt-get ' "$temp/calls"
    /bin/rm -- "$location/nmbd.service"
done

: > "$temp/calls"
if printf '%s\n%s\ny\n' "$temp/share folder" "$username" | env MOCK_MISSING=samba MOCK_EXISTING_MASK=smbd.service bash "$temp/fixture-script" > "$temp/output" 2>&1; then
    printf 'Existing systemd-reported mask was accepted\n' >&2; exit 1
fi
! grep -q '^apt-get ' "$temp/calls"

: > "$temp/calls"
if printf '%s\n%s\ny\n' "$temp/share folder" "$username" | env MOCK_MISSING='samba tailscale' MOCK_CANDIDATE='(none)' bash "$temp/fixture-script" > "$temp/output" 2>&1; then
    printf 'Unavailable Tailscale package was accepted\n' >&2; exit 1
fi
grep -Fq 'official Tailscale apt repository' "$temp/output"
! grep -q '^apt-get ' "$temp/calls"

for distro in ubuntu manjaro; do
    printf 'ID=%s\n' "$distro" > "$temp/os-release"
    : > "$temp/calls"
    if ! printf '%s\n%s\ny\n' "$temp/share folder" "$username" | \
        bash "$temp/fixture-script" > "$temp/output" 2>&1; then
        cat "$temp/output" >&2; exit 1
    fi
    grep -Fq 'Packages to install: none' "$temp/output"
    ! grep -Eq '^(apt-get|dnf) |^pacman <-S>' "$temp/calls"
done

for distro in 'ID=ubuntu ID_LIKE=arch' 'ID=derivative ID_LIKE=ubuntu'; do
    read -r distro_id distro_like <<< "$distro"
    printf '%s\n%s\n' "$distro_id" "$distro_like" > "$temp/os-release"
    : > "$temp/calls"
    if ! printf '%s\n%s\ny\n' "$temp/share folder" "$username" | \
        env MOCK_MISSING=tailscale bash "$temp/fixture-script" > "$temp/output" 2>&1; then
        cat "$temp/output" >&2; exit 1
    fi
    grep -Fq 'apt-get <install> <--> <tailscale>' "$temp/calls"
    ! grep -Eq '^pacman <-S>' "$temp/calls"
done

: > "$temp/calls"
if printf '%s\n%s\ny\n' "$temp/share folder" "$username" | \
    env MOCK_MISSING=tailscale MOCK_BUSY_AFTER=1 bash "$script" > "$temp/output" 2>&1; then
    printf 'A listener appearing after installation was accepted\n' >&2; exit 1
fi
grep -Fq 'TCP port 445 is already in use' "$temp/output"
! grep -Eq '^(install|smbpasswd) ' "$temp/calls"

: > "$temp/calls"
if printf '%s\n%s\nn\n' "$temp/share folder" "$username" | bash "$script" > "$temp/output" 2>&1; then
    printf 'Cancellation unexpectedly succeeded\n' >&2; exit 1
fi
! grep -Eq '^(install|smbpasswd|apt-get|dnf) |^pacman <-S>' "$temp/calls"
grep -Fq 'Cancelled; no changes made.' "$temp/output"

: > "$temp/calls"
if env MOCK_BUSY=1 bash "$script" > "$temp/output" 2>&1; then
    printf 'Existing SMB listener was accepted\n' >&2; exit 1
fi
grep -Fq 'TCP port 445 is already in use' "$temp/output"
! grep -Eq '^(install|smbpasswd|apt-get|dnf) |^pacman <-S>' "$temp/calls"

: > "$temp/calls"
if env MOCK_SS_ERROR=1 bash "$script" > "$temp/output" 2>&1; then
    printf 'Failed listener inspection was accepted\n' >&2; exit 1
fi
grep -Fq 'Cannot inspect TCP port 445' "$temp/output"

: > "$temp/calls"
if printf '%s\n%s\ny\n' "$temp/share folder" "$username" | \
    env MOCK_OFFLINE=1 bash "$script" > "$temp/output" 2>&1; then
    printf 'Offline Tailscale without confirmation was accepted\n' >&2; exit 1
fi
grep -Fq 'Tailscale setup declined' "$temp/output"
! grep -Eq '^(install|smbpasswd) ' "$temp/calls"
! grep -Fq 'systemctl <enable> <--now> <tailscaled.service>' "$temp/calls"

: > "$temp/calls"
if ! printf '%s\n%s\ny\ny\n' "$temp/share folder" "$username" | \
    env MOCK_OFFLINE=1 bash "$script" > "$temp/output" 2>&1; then
    cat "$temp/output" >&2; exit 1
fi
grep -Fq 'systemctl <enable> <--now> <tailscaled.service>' "$temp/calls"
grep -Fq 'tailscale <up>' "$temp/calls"
rm -f -- "$temp/connected"

: > "$temp/calls"
if printf '%s\n%s\ny\ny\n' "$temp/share folder" "$username" | \
    env MOCK_OFFLINE=1 MOCK_UP_FAIL=1 bash "$script" > "$temp/output" 2>&1; then
    printf 'Failed tailscale up was accepted\n' >&2; exit 1
fi
grep -Fq 'tailscale up failed' "$temp/output"
! grep -Eq '^(install|smbpasswd) ' "$temp/calls"

: > "$temp/calls"
if printf '%s\n%s\ny\ny\n' "$temp/share folder" "$username" | \
    env MOCK_OFFLINE=1 MOCK_START_FAIL=1 bash "$script" > "$temp/output" 2>&1; then
    printf 'Failed tailscaled startup was accepted\n' >&2; exit 1
fi
grep -Fq 'Could not enable/start tailscaled' "$temp/output"
! grep -Fq 'tailscale <up>' "$temp/calls"

if printf '%s\n%s\ny\n' "$temp/share folder" "$username" | \
    env MOCK_IP=100.128.1.1 bash "$script" > "$temp/output" 2>&1; then
    printf 'Invalid Tailscale address was accepted\n' >&2; exit 1
fi
grep -Fq 'valid Tailscale IPv4 address' "$temp/output"

: > "$temp/calls"
if printf '%s\n%s\ny\n' "$temp/share folder" "$username" | \
    env MOCK_IP_ABSENT=1 bash "$script" > "$temp/output" 2>&1; then
    printf 'A missing Tailscale interface address was accepted\n' >&2; exit 1
fi
grep -Fq 'not present on tailscale0' "$temp/output"
! grep -Eq '^(install|smbpasswd) ' "$temp/calls"

mkdir "$temp/bad%folder"
if printf '%s\n' "$temp/bad%folder" | bash "$script" > "$temp/output" 2>&1; then
    printf 'A folder with Samba substitutions was accepted\n' >&2; exit 1
fi
grep -Fq 'resolved folder cannot contain' "$temp/output"
printf 'Samba Tailscale tests passed\n'