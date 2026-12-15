#!/usr/bin/env python3
import os
import pty
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
SET = "install-20261212T010203Z-Ab12Cd34"


class RestoreTest(unittest.TestCase):
    @unittest.skipUnless(shutil.which("findmnt"), "findmnt unavailable")
    def test_findmnt_namespace_option_combination(self):
        result = subprocess.run(["findmnt", "-rna", "-N", str(os.getpid()), "-o",
                                 "TARGET,MAJ:MIN,FSTYPE,UUID"], capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("/ ", result.stdout)

    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix="after-install-restore-")
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.bin = self.root / "bin"
        self.bin.mkdir()
        self.top = self.root / "top"
        self.top.mkdir()
        self.boot = self.root / "boot"
        self.boot.mkdir()
        (self.boot / "old-kernel").write_text("old")
        self.base = self.top / "@/var/lib/after-install-backups"
        self.backup = self.base / SET
        for path in (self.backup / "root/var/lib/after-install-backups", self.backup / "home",
                     self.backup / "boot", self.top / "@home"):
            path.mkdir(parents=True, exist_ok=True)
        (self.backup / "boot/new-kernel").write_text("new")
        (self.backup / "manifest").write_text(f"Backup ID: {SET}\nBtrfs UUID: AAAA\nBoot filesystem UUID: BBBB\n")
        (self.backup / "COMPLETE").write_text("complete\n")
        (self.backup / "boot-verification").write_text("")
        (self.backup / "root-child-subvolumes").write_text("ID 42 gen 1 top level 5 path @/var/lib/after-install-backups\n")
        (self.backup / "home-child-subvolumes").write_text("")
        script = (ROOT / "tools/system-restore.sh").read_text()
        script = script.replace("PATH=/usr/sbin:/usr/bin:/sbin:/bin", f"PATH={self.bin}:/usr/sbin:/usr/bin:/sbin:/bin")
        script = script.replace("(( EUID == 0 )) || fail 'must run as root from recovery media'", ":")
        script = script.replace("for namespace in /proc/[0-9]*/ns/mnt; do", "for namespace in /proc/$$/ns/mnt; do")
        self.script = self.root / "restore-fixture.sh"
        self.script.write_text(script)
        self.env = os.environ.copy()
        self.env.update(TEST_TOP=str(self.top), TEST_BOOT=str(self.boot), TEST_BASE=str(self.base),
                        MOCK_LOG=str(self.root / "commands"))
        self.mock("stat", '''
case "$2" in
  %u) printf '0\\n' ;;
  %a) if [[ $4 == "$TEST_BASE" ]]; then printf '700\\n'; else printf '755\\n'; fi ;;
  %i) if [[ $4 == */root/var/lib/after-install-backups ]]; then printf '2\\n'; else printf '256\\n'; fi ;;
  *) /usr/bin/stat "$@" ;;
esac
''')
        self.mock("findmnt", '''
case " $* " in
  *' -N '*)
    printf '%s 0:44 btrfs AAAA\\n%s 8:2 vfat BBBB\\n' "$TEST_TOP" "$TEST_BOOT"
    [[ ${MOCK_FAIL:-} != active ]] || printf '/ 0:45 btrfs AAAA\\n'
    [[ ${MOCK_FAIL:-} != submount ]] || printf '%s/@/var 8:4 ext4 CCCC\\n' "$TEST_TOP"
    ;;
  *' -o FSTYPE '*) if [[ $* == *"$TEST_BOOT"* ]]; then echo vfat; else echo btrfs; fi ;;
  *' -o FSROOT '*) echo / ;;
  *' -o PROPAGATION '*) echo private ;;
  *' -o VFS-OPTIONS '*) echo rw,relatime ;;
  *' -o MAJ:MIN '*) if [[ $* == *"$TEST_BOOT"* ]]; then echo 8:2; else echo 0:44; fi ;;
  *' -o MAJ:MIN,UUID '*) echo '8:9 CCCC' ;;
  *' -o UUID '*) if [[ $* == *"$TEST_BOOT"* ]]; then echo BBBB; elif [[ $* == *"$TEST_TOP"* ]]; then echo AAAA; else echo CCCC; fi ;;
  *) exit 2 ;;
esac
''')
        self.mock("btrfs", '''
printf 'btrfs %s\\n' "$*" >>"$MOCK_LOG"
case "$1 $2" in
  'inspect-internal rootid')
    case "$3" in
      "$TEST_TOP") echo 5 ;;
      "$TEST_TOP/@"|*/original-root) echo 10 ;;
      "$TEST_TOP/@home"|*/original-home) echo 11 ;;
      */after-install-backups) echo 42 ;;
      *) echo 50 ;;
    esac ;;
  'subvolume show')
    case "$3" in
      "$TEST_TOP/@"|*/root) printf 'UUID: 1111\\nParent UUID: 1111\\n' ;;
      "$TEST_TOP/@home"|*/home) printf 'UUID: 2222\\nParent UUID: 2222\\n' ;;
      *) printf 'UUID: 3333\\nParent UUID: -\\n' ;;
    esac ;;
  'property get') echo ro=true ;;
  'subvolume get-default')
    if [[ ${MOCK_FAIL:-} == default_root ]]; then echo 'ID 10 gen 1 top level 5 path @';
    elif [[ ${MOCK_FAIL:-} == default_other ]]; then echo 'ID 99 gen 1 top level 5 path other';
    else echo 'ID 5 (FS_TREE)'; fi ;;
  'subvolume set-default') exit 0 ;;
  'subvolume list') if [[ $4 == "$TEST_TOP/@" ]]; then echo 'ID 42 gen 1 top level 10 path @/var/lib/after-install-backups'; fi ;;
  'subvolume snapshot')
    [[ ${MOCK_FAIL:-} != snapshot ]] || exit 1
    /usr/bin/cp -a -- "$3" "$4" ;;
  *) exit 2 ;;
esac
''')
        self.mock("rsync", '''
printf 'rsync %s\\n' "$*" >>"$MOCK_LOG"
if [[ ${MOCK_FAIL:-} == boot_restore && $1 == -rlt && ${@: -1} == "$TEST_BOOT/" ]]; then exit 1; fi
exec /usr/bin/rsync "$@"
''')

    def mock(self, name, body):
        path = self.bin / name
        path.write_text("#!/bin/bash\n" + body)
        path.chmod(0o755)

    def run_restore(self, confirmation=None, failure=None, set_name=SET, dry_run="0"):
        env = self.env.copy()
        if failure:
            env["MOCK_FAIL"] = failure
        if confirmation is None:
            return subprocess.run(["/bin/bash", str(self.script), str(self.top), str(self.boot), set_name, dry_run],
                                  env=env, input="", stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                  text=True, timeout=30)
        master, slave = pty.openpty()
        try:
            os.write(master, (confirmation + "\n").encode())
            return subprocess.run(["/bin/bash", str(self.script), str(self.top), str(self.boot), set_name, dry_run],
                                  env=env, stdin=slave, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                  text=True, timeout=30)
        finally:
            os.close(master)
            os.close(slave)

    def test_requires_terminal_and_exact_confirmation_without_writes(self):
        for confirmation in (None, "no"):
            result = self.run_restore(confirmation)
            self.assertNotEqual(result.returncode, 0, result.stdout)
            self.assertFalse(list(self.top.glob("after-install-restore-*")))
            self.assertEqual((self.boot / "old-kernel").read_text(), "old")
            self.assertNotIn("subvolume snapshot", (self.root / "commands").read_text())

    def test_preview_is_read_only_without_a_terminal(self):
        result = self.run_restore(dry_run="1")
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertIn("Preview only", result.stdout)
        self.assertFalse(list(self.top.glob("after-install-restore-*")))
        self.assertNotIn("subvolume snapshot", (self.root / "commands").read_text())

    def test_rejects_live_mount_submount_and_nonexact_selection(self):
        for failure, name in (("active", SET), ("submount", SET), (None, "../" + SET)):
            result = self.run_restore("RESTORE " + SET, failure, name)
            self.assertNotEqual(result.returncode, 0, result.stdout)
            self.assertFalse(list(self.top.glob("after-install-restore-*")))

    def test_rejects_unsafe_backup_data_and_recorded_exclusions(self):
        (self.backup / "home-child-subvolumes").write_text("ID 44 path @home/private\n")
        result = self.run_restore("RESTORE " + SET)
        self.assertNotEqual(result.returncode, 0, result.stdout)
        self.assertIn("nested home", result.stdout)
        (self.backup / "home-child-subvolumes").write_text("")
        (self.backup / "boot/link").symlink_to("/etc")
        result = self.run_restore("RESTORE " + SET)
        self.assertNotEqual(result.returncode, 0, result.stdout)
        self.assertIn("symlink", result.stdout)
        self.assertFalse(list(self.top.glob("after-install-restore-*")))

    def test_rejects_duplicate_manifest_values_and_empty_boot(self):
        manifest = self.backup / "manifest"
        original = manifest.read_text()
        manifest.write_text(original + "Btrfs UUID: AAAA\n")
        result = self.run_restore(dry_run="1")
        self.assertNotEqual(result.returncode, 0, result.stdout)
        self.assertIn("invalid Btrfs UUID", result.stdout)
        manifest.write_text(original)
        (self.backup / "boot/new-kernel").unlink()
        result = self.run_restore(dry_run="1")
        self.assertNotEqual(result.returncode, 0, result.stdout)
        self.assertIn("boot backup has no files", result.stdout)
        self.assertFalse(list(self.top.glob("after-install-restore-*")))

    def test_snapshot_failure_leaves_originals_and_boot_in_place(self):
        result = self.run_restore("RESTORE " + SET, "snapshot")
        self.assertNotEqual(result.returncode, 0, result.stdout)
        self.assertIn("Do not reboot", result.stdout)
        self.assertTrue((self.top / "@").is_dir())
        self.assertTrue((self.top / "@home").is_dir())
        self.assertEqual((self.boot / "old-kernel").read_text(), "old")
        work = next(self.top.glob("after-install-restore-*"))
        self.assertTrue((work / "recovery.log").exists())

    def test_success_preserves_originals_and_orders_operations(self):
        result = self.run_restore("RESTORE " + SET)
        self.assertEqual(result.returncode, 0, result.stdout)
        work = next(self.top.glob("after-install-restore-*"))
        self.assertTrue((work / "original-root").is_dir())
        self.assertTrue((work / "original-home").is_dir())
        self.assertEqual((work / "boot-before/old-kernel").read_text(), "old")
        self.assertEqual((self.boot / "new-kernel").read_text(), "new")
        self.assertFalse((self.boot / "old-kernel").exists())
        self.assertTrue((self.base / SET / "COMPLETE").exists())
        log = (work / "recovery.log").read_text()
        self.assertLess(log.index("Creating writable home snapshot"), log.index("Moving current root"))
        self.assertLess(log.index("Copying current boot"), log.index("Moving current root"))
        self.assertLess(log.index("Reattaching"), log.index("Replacing boot"))

    def test_boot_failure_keeps_originals_and_reports_recovery(self):
        result = self.run_restore("RESTORE " + SET, "boot_restore")
        self.assertNotEqual(result.returncode, 0, result.stdout)
        self.assertIn("Do not reboot", result.stdout)
        work = next(self.top.glob("after-install-restore-*"))
        self.assertTrue((work / "original-root").is_dir())
        self.assertTrue((work / "original-home").is_dir())
        self.assertTrue((work / "boot-before/old-kernel").exists())
        self.assertTrue((self.base / SET / "COMPLETE").exists())

    def test_root_default_is_updated_after_swapping_snapshots(self):
      result = self.run_restore("RESTORE " + SET, "default_root")
      self.assertEqual(result.returncode, 0, result.stdout)
      commands = (self.root / "commands").read_text()
      self.assertIn(f"subvolume set-default {self.top}/@", commands)

    def test_other_default_is_rejected_without_writes(self):
      result = self.run_restore("RESTORE " + SET, "default_other")
      self.assertNotEqual(result.returncode, 0, result.stdout)
      self.assertIn("unsupported default subvolume", result.stdout)
      self.assertFalse(list(self.top.glob("after-install-restore-*")))


if __name__ == "__main__":
    unittest.main()