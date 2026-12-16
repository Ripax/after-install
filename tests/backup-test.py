#!/usr/bin/env python3
import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]


class BackupTest(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix="after-install-backup-test-")
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.bin = self.root / "bin"
        self.bin.mkdir()
        self.base = self.root / "backup"
        self.base.mkdir()
        self.home_root = self.root / "home"
        self.home = self.home_root / "user"
        self.home.mkdir(parents=True)
        script = (ROOT / "tools/system-backup.sh").read_text()
        script = script.replace("PATH=/usr/sbin:/usr/bin:/sbin:/bin", f"PATH={self.bin}:/usr/sbin:/usr/bin:/sbin:/bin")
        script = script.replace("(( EUID == 0 )) || fail 'must run as root'", ":")
        script = script.replace('[[ $home == /home/* ]]', '[[ $home == "$TEST_HOME_ROOT"/* ]]')
        self.script = self.root / "backup-fixture.sh"
        self.script.write_text(script)
        self.env = os.environ.copy()
        self.env.update(TEST_HOME_ROOT=str(self.home_root), TEST_BASE=str(self.base),
                        TEST_PARENT=str(self.root), MOCK_LOG=str(self.root / "commands"))
        self.mock("stat", '''
case "$2" in
    %u) if [[ $4 == "$TEST_PARENT" && ${MOCK_FAIL:-} == parent_owner ]]; then printf '1000\\n'; else printf '0\\n'; fi ;;
    %a) if [[ $4 == "$TEST_BASE" ]]; then printf '%s\\n' "${TEST_BASE_MODE:-700}"; elif [[ $4 == "$TEST_PARENT" && ${MOCK_FAIL:-} == parent_mode ]]; then printf '777\\n'; else printf '755\\n'; fi ;;
    %i) printf '256\\n' ;;
    %d:%i) if [[ ${MOCK_FAIL:-} == parent_changed && -e $TEST_BASE ]]; then printf '1:3\\n'; else printf '1:2\\n'; fi ;;
esac
''')
        self.mock("findmnt", '''
printf 'findmnt %s\\n' "$*" >>"$MOCK_LOG"
if [[ $1 == -R ]]; then printf 'fixture mounts\\n'; exit 0; fi
case " $* " in
    *' -o FSTYPE '*) if [[ $* == *'/boot'* ]]; then if [[ ${MOCK_FAIL:-} == boot_mount ]]; then printf 'ext4\\n'; else printf 'vfat\\n'; fi; elif [[ $* == *"$TEST_PARENT"* && ${MOCK_FAIL:-} == parent_fstype ]]; then printf 'ext4\\n'; else printf 'btrfs\\n'; fi ;;
    *' -o UUID '*) if [[ $* == *'/boot'* ]]; then printf 'BOOT\\n'; elif [[ $* == *'/home'* && ${MOCK_FAIL:-} == filesystem ]] || [[ $* == *"$TEST_PARENT"* && ${MOCK_FAIL:-} == parent_filesystem ]]; then printf 'OTHER\\n'; else printf 'BTRFS\\n'; fi ;;
    *' -o TARGET '*) printf '/home\\n' ;;
esac
''')
        self.mock("btrfs", '''
printf 'btrfs %s\\n' "$*" >>"$MOCK_LOG"
case "$1 $2" in
    'subvolume show') printf 'fixture subvolume\\n' ;;
    'subvolume create')
        [[ ${MOCK_FAIL:-} != create ]] || exit 1
        if [[ ${MOCK_FAIL:-} == create_symlink ]]; then ln -s -- "$TEST_HOME_ROOT" "$3"; else mkdir -- "$3"; fi ;;
    'subvolume snapshot')
        [[ ${MOCK_FAIL:-} != snapshot ]] || exit 1
        mkdir -- "$5" ;;
    'property get')
        if [[ ${MOCK_FAIL:-} == readonly ]]; then printf 'ro=false\\n'; else printf 'ro=true\\n'; fi ;;
    'inspect-internal rootid')
        case "$3" in
            /) printf '5\\n' ;;
            /home) printf '6\\n' ;;
            "$TEST_HOME_ROOT"/*) if [[ ${MOCK_FAIL:-} == nested_home ]]; then printf '8\\n'; else printf '6\\n'; fi ;;
            "$TEST_BASE") if [[ ${MOCK_FAIL:-} == same_subvolume ]]; then printf '5\\n'; else printf '7\\n'; fi ;;
            /proc/self/fd/*) if [[ ${MOCK_FAIL:-} == fd_changed ]]; then printf '9\\n'; else printf '7\\n'; fi ;;
            *) exit 2 ;;
        esac ;;
    'subvolume list') [[ ${MOCK_FAIL:-} != list ]] || exit 1; printf 'fixture children\\n' ;;
    *) exit 2 ;;
esac
''')
        self.mock("chmod", '''
printf 'chmod %s\\n' "$*" >>"$MOCK_LOG"
[[ ${MOCK_FAIL:-} != chmod ]] || exit 1
/usr/bin/chmod "$@"
''')
        self.mock("rsync", '''
printf 'rsync %s\\n' "$*" >>"$MOCK_LOG"
if [[ $1 == -aHAXnic ]]; then
    [[ ${MOCK_FAIL:-} != verify ]] || exit 1
    [[ ${MOCK_FAIL:-} != mismatch ]] || printf '>f fixture\\n'
else
    [[ ${MOCK_FAIL:-} != copy ]] || exit 1
    printf 'boot fixture\\n' >"${@: -1}/fixture"
fi
''')

    def mock(self, name, body):
        path = self.bin / name
        path.write_text("#!/bin/bash\n" + body)
        path.chmod(0o755)

    def run_backup(self, failure=None):
        environment = self.env.copy()
        if failure:
            environment["MOCK_FAIL"] = failure
        return subprocess.run(["/bin/bash", str(self.script), str(self.base), str(self.home)],
                              env=environment, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                              text=True, timeout=20)

    def test_success_records_complete_set(self):
        result = self.run_backup()
        self.assertEqual(result.returncode, 0, result.stdout)
        sets = list(self.base.iterdir())
        self.assertEqual(len(sets), 1)
        backup = sets[0]
        self.assertTrue((backup / "root").is_dir())
        self.assertTrue((backup / "home").is_dir())
        self.assertEqual((backup / "boot/fixture").read_text(), "boot fixture\n")
        self.assertEqual((backup / "COMPLETE").read_text(), "complete\n")
        manifest = (backup / "manifest").read_text()
        for text in (backup.name, "Created UTC:", "BTRFS", "BOOT", "child subvolumes"):
            self.assertIn(text, manifest)
        self.assertIn("Backup complete:", result.stdout)
        commands = (self.root / "commands").read_text()
        self.assertNotIn("subvolume create", commands)
        self.assertNotIn("chmod ", commands)

    def test_missing_base_is_created_and_secured(self):
        self.base.rmdir()
        result = self.run_backup()
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertEqual(self.base.stat().st_mode & 0o777, 0o700)
        commands = (self.root / "commands").read_text()
        self.assertIn(f"btrfs subvolume create {self.base}", commands)
        self.assertIn("chmod 700 -- /proc/self/fd/", commands)
        self.assertEqual(len(list(self.base.glob("install-*/COMPLETE"))), 1)

    def test_creation_rejects_unsafe_layouts_and_races(self):
        self.base.rmdir()
        for failure in ("parent_owner", "parent_mode", "parent_fstype", "parent_filesystem",
                        "filesystem", "nested_home", "create", "create_symlink", "fd_changed", "parent_changed"):
            with self.subTest(failure=failure):
                result = self.run_backup(failure)
                self.assertNotEqual(result.returncode, 0, result.stdout)
                commands = (self.root / "commands").read_text() if (self.root / "commands").exists() else ""
                self.assertNotIn("chmod ", commands)
                self.assertNotIn("subvolume snapshot", commands)
                if self.base.is_symlink():
                    self.base.unlink()
                elif self.base.exists():
                    self.base.rmdir()
                if (self.root / "commands").exists():
                    (self.root / "commands").unlink()

    def test_missing_or_symlinked_parent_and_existing_symlink_are_rejected(self):
        for base in (self.root / "missing" / "backup", self.root / "linked" / "backup", self.root / "alias"):
            with self.subTest(base=base):
                if base.parent.name == "linked":
                    base.parent.symlink_to(self.root, target_is_directory=True)
                if base.name == "alias":
                    base.symlink_to(self.base, target_is_directory=True)
                result = subprocess.run(["/bin/bash", str(self.script), str(base), str(self.home)],
                                        env=self.env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                        text=True, timeout=20)
                self.assertNotEqual(result.returncode, 0, result.stdout)
                commands = (self.root / "commands").read_text() if (self.root / "commands").exists() else ""
                self.assertNotIn("subvolume create", commands)
                self.assertNotIn("chmod ", commands)

    def test_permission_failure_stops_before_snapshots(self):
        self.base.rmdir()
        result = self.run_backup("chmod")
        self.assertNotEqual(result.returncode, 0, result.stdout)
        self.assertIn("cannot secure created backup subvolume", result.stdout)
        self.assertTrue(self.base.is_dir())
        self.assertNotIn("subvolume snapshot", (self.root / "commands").read_text())

    @unittest.skipUnless(shutil.which("rsync"), "rsync unavailable")
    def test_real_rsync_copies_and_verifies_temporary_boot_files(self):
        boot = self.root / "boot-source"
        boot.mkdir()
        (boot / "kernel").write_bytes(b"temporary kernel fixture\n")
        (self.bin / "rsync").unlink()
        self.script.write_text(self.script.read_text().replace(" /boot/ ", " " + str(boot) + "/ "))
        result = self.run_backup()
        self.assertEqual(result.returncode, 0, result.stdout)
        backup = next(self.base.iterdir())
        self.assertEqual((backup / "boot/kernel").read_bytes(), b"temporary kernel fixture\n")
        self.assertEqual((backup / "boot-verification").read_text(), "")

    def test_failures_never_mark_complete(self):
        for failure in ("snapshot", "readonly", "copy", "verify", "mismatch", "list"):
            with self.subTest(failure=failure):
                result = self.run_backup(failure)
                self.assertNotEqual(result.returncode, 0, result.stdout)
                self.assertIn("Incomplete backup retained", result.stdout)
                self.assertTrue(all(not (path / "COMPLETE").exists() for path in self.base.iterdir()))

    def test_insecure_backup_directory_is_rejected(self):
        self.env["TEST_BASE_MODE"] = "755"
        result = self.run_backup()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("mode 0700", result.stdout)
        self.assertEqual(list(self.base.iterdir()), [])

    def test_backup_subvolume_must_be_distinct(self):
        result = self.run_backup("same_subvolume")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("must be distinct subvolumes", result.stdout)
        self.assertEqual(list(self.base.iterdir()), [])

    def test_unsupported_layouts_do_not_create_a_backup(self):
        for failure in ("boot_mount", "filesystem", "nested_home"):
            with self.subTest(failure=failure):
                result = self.run_backup(failure)
                self.assertNotEqual(result.returncode, 0, result.stdout)
                self.assertEqual(list(self.base.iterdir()), [])


if __name__ == "__main__":
    unittest.main()