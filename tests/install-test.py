#!/usr/bin/env python3
import fcntl
import importlib.util
import os
import pty
import select
import shutil
import struct
import subprocess
import tempfile
import termios
import time
import tomllib
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]


class InstallTest(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix="after-install-test-")
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.repo = self.root / "repo"
        self.home = self.root / "home"
        self.temp = self.root / "tmp"
        self.home.mkdir()
        self.temp.mkdir()
        for directory in (".config", "tools/bash", "tools/ohmyposh/themes"):
            (self.repo / directory).mkdir(parents=True, exist_ok=True)
        shutil.copy(ROOT / "Makefile", self.repo / "Makefile")
        for name in ("install-files.sh", "install-report.py"):
            shutil.copy(ROOT / "tools" / name, self.repo / "tools" / name)
        for name in ("tools/ohmyposh/oh-my-posh", "tools/ohmyposh/themes/htmldigger.json",
                     ".bashrc", ".bashrc.local", ".bash_profile", ".gtkrc-2.0", ".gitconfig"):
            self.write(name, "source " + name)
        self.env = os.environ.copy()
        self.env["TMPDIR"] = str(self.temp)
        self.env["TERM"] = "xterm"
        self.env["BACKUP_DIR"] = str(self.root / "backup")
        self.env["MOCK_SUDO_LOG"] = str(self.root / "sudo.log")
        self.env = self.mock_command("sudo", 'printf "%s\\n" "$*" >>"$MOCK_SUDO_LOG"; exit "${MOCK_SUDO_STATUS:-0}"')

    def write(self, name, content):
        path = self.repo / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(content)
        return path

    def complete_fixture(self):
        self.write(".bashrc.local", "source .bashrc.local")

    def test_shell_startup_uses_tools(self):
        tools_bin = self.home / "tools/bash/bin"
        tools_bin.mkdir(parents=True)
        (tools_bin / "color.sh").write_text("COLOR_LOADED=1\n")
        (tools_bin / "alias").write_text("alias work='tools-work'\n")
        environment = self.env.copy()
        environment.update(HOME=str(self.home), PATH="/usr/bin:/bin", TERM="xterm")
        environment.pop("MYWORK", None)
        result = subprocess.run(
            ["bash", "--noprofile", "--norc", "-c",
             'clear() { :; }; _bashrc_local_phase=late; source "$1"; '
             'printf "color=%s\\npath=%s\\nmywork=%s\\n" "$COLOR_LOADED" "$PATH" "${MYWORK-unset}"; alias work',
             "bash", str(ROOT / ".bashrc.local")],
            env=environment, capture_output=True, text=True, timeout=20)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("color=1\n", result.stdout)
        self.assertIn(f"{self.home}/tools/bash/bin", result.stdout)
        self.assertIn("mywork=unset\n", result.stdout)
        self.assertIn("alias work='tools-work'", result.stdout)
        self.assertNotIn(f"{self.home}/MyWorks", result.stdout)

    def run_make(self, *args, env=None):
        master, slave = pty.openpty()
        try:
            return subprocess.run([shutil.which("make"), "-s", "-C", str(self.repo), "HOME_DIR=" + str(self.home), *args],
                                  env=env or self.env, stdin=slave, stdout=subprocess.PIPE,
                                  stderr=subprocess.STDOUT, text=True, timeout=20)
        finally:
            os.close(master)
            os.close(slave)

    def assert_clean_temp(self):
        self.assertEqual(list(self.temp.iterdir()), [])

    def test_missing_source_preflight(self):
        (self.repo / ".bashrc.local").unlink()
        for args in (("install",), ("DRY_RUN=1", "install")):
            result = self.run_make(*args)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("Missing source file:", result.stdout)
            self.assertIn(".bashrc.local", result.stdout)
            self.assertEqual(list(self.home.iterdir()), [])
            self.assertFalse((self.root / "sudo.log").exists())
        self.assert_clean_temp()

    def test_unset_backup_directory_uses_default(self):
        self.complete_fixture()
        environment = self.env.copy()
        environment.pop("BACKUP_DIR", None)
        result = self.run_make("install", env=environment)
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertEqual((self.root / "sudo.log").read_text().splitlines(),
                         [f"-- /bin/bash {self.repo}/tools/system-backup.sh /var/lib/after-install-backups {self.home}"])
        self.assertIn("modifies the system", result.stdout)
        self.assertIn("not an independent backup", result.stdout)
        self.assert_clean_temp()

    def test_copies_collisions_and_reports_without_contents(self):
        self.complete_fixture()
        self.write(".config/apps/editor.desktop", "secret desktop contents")
        self.write("tools/bash/bin/task.sh", "first version")
        self.write("tools/python/bin/task.py", "second version")
        self.write("MyWorks/bash/bin/legacy.sh", "legacy version")
        self.write("tools/bash/bin/executable", "binary").chmod(0o755)
        self.write(".config/name\x1bfile", "hidden data")
        self.write(".config/ends-in-newline\n/nested", "nested data")
        self.write(".config/replace-directory", "replacement")
        directory_collision = self.home / ".config/replace-directory"
        directory_collision.mkdir(parents=True)
        (directory_collision / "original").write_text("original directory data")
        existing = self.home / "tools/bash/bin/task.sh"
        existing_python = self.home / "tools/python/bin/task.py"
        for destination in (existing, existing_python):
            destination.parent.mkdir(parents=True, exist_ok=True)
            destination.write_text("original data")
        result = self.run_make("install")
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertEqual((self.root / "sudo.log").read_text().splitlines(),
                 [f"-- /bin/bash {self.repo}/tools/system-backup.sh {self.root}/backup {self.home}"])
        self.assertEqual(existing.read_text(), "first version")
        self.assertEqual(existing_python.read_text(), "second version")
        self.assertFalse((self.home / "MyWorks").exists())
        self.assertEqual((self.home / ".config/ends-in-newline\n/nested").read_text(), "nested data")
        self.assertEqual(directory_collision.read_text(), "replacement")
        directory_backups = list(directory_collision.parent.glob("replace-directory.backup.*"))
        self.assertEqual((directory_backups[0] / "original").read_text(), "original directory data")
        backups = list(existing.parent.glob("task.sh.backup.*"))
        python_backups = list(existing_python.parent.glob("task.py.backup.*"))
        self.assertEqual([path.read_text() for path in backups], ["original data"])
        self.assertEqual([path.read_text() for path in python_backups], ["original data"])
        for text in ("[Script]", "[Executable]", "[Desktop entry]", "[Backup]",
                     "Created directory", "Source:", "Destination:", "Backup:", "not executed",
                     "install_dependencies", "\\x1bfile"):
            self.assertIn(text, result.stdout)
        for text in ("secret desktop contents", "original data", "hidden data", "\x1b"):
            self.assertNotIn(text, result.stdout)
        self.assertLess(result.stdout.index("Backed up [Backup]"), result.stdout.index("Copied [Script]"))
        self.assert_clean_temp()

    def test_linked_directory_source_is_already_in_place(self):
        source = self.write(".config/hypr/lock/hyprlock.conf", "user config")
        (self.home / ".config").mkdir()
        (self.home / ".config/hypr").symlink_to(self.repo / ".config/hypr", target_is_directory=True)
        for args in (("DRY_RUN=1", "install"), ("install",)):
            result = self.run_make(*args)
            self.assertEqual(result.returncode, 0, result.stdout)
            self.assertIn("Already in place", result.stdout)
            self.assertEqual(source.read_text(), "user config")
            self.assertEqual(list(source.parent.glob("hyprlock.conf.backup.*")), [])
        self.assert_clean_temp()

    def test_matugen_config_and_templates_are_deployed(self):
        shutil.copytree(ROOT / ".config/matugen", self.repo / ".config/matugen")
        result = self.run_make("install")
        self.assertEqual(result.returncode, 0, result.stdout)
        config = self.home / ".config/matugen/config.toml"
        installed = tomllib.loads(config.read_text())
        self.assertEqual(config.read_bytes(), (ROOT / ".config/matugen/config.toml").read_bytes())
        for template in installed["templates"].values():
            path = Path(template["input_path"].replace("~/", str(self.home) + "/", 1))
            self.assertTrue(path.is_file(), str(path))
            self.assertEqual(path.read_bytes(), (ROOT / ".config/matugen/templates" / path.name).read_bytes())

    def test_direct_same_root_and_hard_link_are_already_in_place(self):
        source = self.write(".config/app.conf", "config")
        result = self.run_make("HOME_DIR=" + str(self.repo), "install")
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertIn("Already in place", result.stdout)
        self.assertEqual(source.read_text(), "config")
        self.assertEqual(list(source.parent.glob("app.conf.backup.*")), [])
        hardlink = self.home / ".config/app.conf"
        hardlink.parent.mkdir()
        os.link(source, hardlink)
        result = self.run_make("install")
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertTrue(os.path.samefile(source, hardlink))
        self.assertEqual(list(hardlink.parent.glob("app.conf.backup.*")), [])

    def test_separate_destination_symlinks_are_backed_up(self):
        source = self.write(".config/app.conf", "config")
        destination = self.home / ".config/app.conf"
        destination.parent.mkdir()
        destination.symlink_to(source)
        result = self.run_make("install")
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertFalse(destination.is_symlink())
        self.assertEqual(destination.read_text(), "config")
        backup = next(destination.parent.glob("app.conf.backup.*"))
        self.assertTrue(backup.is_symlink())
        self.assertEqual(os.readlink(backup), str(source))
        destination.unlink()
        destination.symlink_to(self.root / "missing")
        result = self.run_make("install")
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertFalse(destination.is_symlink())
        self.assertEqual(destination.read_text(), "config")
        backups = list(destination.parent.glob("app.conf.backup.*"))
        self.assertEqual(len(backups), 2)
        self.assertEqual({os.readlink(path) for path in backups}, {str(source), str(self.root / "missing")})

    def test_directory_collision_containing_repo_fails_before_backup(self):
        self.write(".config/replace-directory", "repository input")
        destination = self.home / ".config/replace-directory"
        destination.mkdir(parents=True)
        relocated_repo = destination / "repo"
        shutil.move(self.repo, relocated_repo)
        self.repo = relocated_repo
        for args in (("DRY_RUN=1", "install"), ("install",)):
            result = self.run_make(*args)
            self.assertNotEqual(result.returncode, 0, result.stdout)
            self.assertIn("Refusing to back up destination containing repository input", result.stdout)
            self.assertEqual((self.repo / ".config/replace-directory").read_text(), "repository input")
            self.assertEqual(list(destination.parent.glob("replace-directory.backup.*")), [])
            self.assertFalse((self.root / "sudo.log").exists())
        self.assert_clean_temp()

    def test_source_symlink_target_is_not_moved(self):
        destination = self.home / ".bashrc"
        destination.write_text("user data")
        source = self.repo / ".bashrc"
        source.unlink()
        source.symlink_to(destination)
        result = self.run_make("install")
        self.assertNotEqual(result.returncode, 0, result.stdout)
        self.assertIn("Refusing to back up destination containing repository input", result.stdout)
        self.assertEqual(destination.read_text(), "user data")
        self.assertTrue(source.is_symlink())
        self.assertFalse((self.root / "sudo.log").exists())

    def test_source_symlink_is_copied_as_symlink(self):
        target = self.repo / "bashrc-target"
        target.write_text("linked configuration")
        source = self.repo / ".bashrc"
        source.unlink()
        source.symlink_to(target)
        destination = self.home / ".bashrc"
        destination.symlink_to(target)
        result = self.run_make("install")
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertTrue(destination.is_symlink())
        self.assertEqual(os.readlink(destination), str(target))
        backup = next(self.home.glob(".bashrc.backup.*"))
        self.assertTrue(backup.is_symlink())
        self.assertEqual(os.readlink(backup), str(target))

    def test_existing_backup_name_is_not_clobbered(self):
        destination = self.home / ".bashrc"
        destination.write_text("original user config")
        backup = self.home / ".bashrc.backup.20261212-215409"
        backup.write_text("older backup")
        environment = self.mock_command("date", "printf '20261212-215409\\n'")
        result = self.run_make("install", env=environment)
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertEqual(destination.read_text(), "source .bashrc")
        self.assertEqual(backup.read_text(), "older backup")
        self.assertEqual((self.home / ".bashrc.backup.20261212-215409.1").read_text(), "original user config")

    def test_default_and_dry_runs(self):
        self.complete_fixture()
        for args in (("DRY_RUN=1", "install"), ("dry-run",), ("-n", "install"), ("-n", "dry-run")):
            result = self.run_make(*args)
            self.assertEqual(result.returncode, 0, result.stdout)
            self.assertNotIn("Completed actions", result.stdout)
            self.assertEqual(list(self.home.iterdir()), [])
            self.assert_clean_temp()
            self.assertFalse((self.root / "sudo.log").exists())
        result = self.run_make()
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertIn("Completed actions", result.stdout)
        self.assertEqual((self.home / ".bashrc.local").read_text(), "source .bashrc.local")
        self.assertEqual(len((self.root / "sudo.log").read_text().splitlines()), 1)

    def test_backup_failure_stops_install(self):
        self.complete_fixture()
        environment = self.env.copy()
        environment["MOCK_SUDO_STATUS"] = "1"
        result = self.run_make("install", env=environment)
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(list(self.home.iterdir()), [])
        self.assertTrue((self.root / "sudo.log").exists())
        self.assert_clean_temp()

    def test_each_install_requests_a_new_backup(self):
        self.complete_fixture()
        for _ in range(2):
            result = self.run_make("install")
            self.assertEqual(result.returncode, 0, result.stdout)
        self.assertEqual(len((self.root / "sudo.log").read_text().splitlines()), 2)

    def test_dependency_backup_before_first_install(self):
        environment = self.mock_command("dpkg-query", '[[ "${*: -1}" == installed ]] && echo "install ok installed"')
        result = self.run_make("DEPENDENCIES=installed missing another", "install_dependencies", env=environment)
        self.assertEqual(result.returncode, 0, result.stdout)
        lines = (self.root / "sudo.log").read_text().splitlines()
        self.assertEqual(lines, [f"-- /bin/bash {self.repo}/tools/system-backup.sh {self.root}/backup {self.home}",
                                 "apt install -y missing", "apt install -y another"])
        result = self.run_make("DEPENDENCIES=missing", "install_dependencies", env=environment)
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertEqual(len((self.root / "sudo.log").read_text().splitlines()), 5)

    def test_dependency_backup_skipped_for_no_work_and_previews(self):
        environment = self.mock_command("dpkg-query", 'echo query >>"$MOCK_QUERY_LOG"; [[ "${*: -1}" == installed ]] && echo "install ok installed"')
        environment["MOCK_QUERY_LOG"] = str(self.root / "query.log")
        environment.pop("BACKUP_DIR", None)
        for args in (("DEPENDENCIES=installed", "install_dependencies"),
                     ("DEPENDENCIES=missing", "DRY_RUN=1", "install_dependencies")):
            result = self.run_make(*args, env=environment)
            self.assertEqual(result.returncode, 0, result.stdout)
            self.assertFalse((self.root / "sudo.log").exists())
        (self.root / "query.log").unlink()
        result = self.run_make("-n", "DEPENDENCIES=missing", "install_dependencies", env=environment)
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertFalse((self.root / "query.log").exists())
        self.assertFalse((self.root / "sudo.log").exists())

    def test_dependency_backup_uses_default_when_unset(self):
        environment = self.mock_command("dpkg-query", "exit 1")
        environment.pop("BACKUP_DIR", None)
        result = self.run_make("DEPENDENCIES=missing", "install_dependencies", env=environment)
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertEqual((self.root / "sudo.log").read_text().splitlines(),
                         [f"-- /bin/bash {self.repo}/tools/system-backup.sh /var/lib/after-install-backups {self.home}",
                          "apt install -y missing"])

    def test_file_and_dependency_targets_take_independent_backups(self):
        self.complete_fixture()
        environment = self.mock_command("dpkg-query", "exit 1")
        result = self.run_make("DEPENDENCIES=missing", "install", "install_dependencies", env=environment)
        self.assertEqual(result.returncode, 0, result.stdout)
        lines = (self.root / "sudo.log").read_text().splitlines()
        self.assertEqual(len(lines), 3)
        self.assertIn("system-backup.sh", lines[0])
        self.assertEqual(lines[0], lines[1])
        self.assertEqual(lines[2], "apt install -y missing")

    def test_dependency_backup_failures_block_apt(self):
        environment = self.mock_command("dpkg-query", "exit 1")
        result = subprocess.run([shutil.which("make"), "-s", "-C", str(self.repo),
                                 "HOME_DIR=" + str(self.home), "DEPENDENCIES=missing", "install_dependencies"],
                                env=environment, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                                stderr=subprocess.STDOUT, text=True, timeout=20)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("terminal is required", result.stdout)
        self.assertFalse((self.root / "sudo.log").exists())
        environment["MOCK_SUDO_STATUS"] = "1"
        result = self.run_make("DEPENDENCIES=missing", "install_dependencies", env=environment)
        self.assertNotEqual(result.returncode, 0)
        lines = (self.root / "sudo.log").read_text().splitlines()
        self.assertEqual(len(lines), 1)
        self.assertIn("system-backup.sh", lines[0])

    def test_noninteractive_and_direct_script_are_gated(self):
        self.complete_fixture()
        result = subprocess.run(["bash", str(self.repo / "tools/install-files.sh"), str(self.repo),
                                 str(self.home), "0"], env=self.env, stdin=subprocess.DEVNULL,
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("terminal is required", result.stdout)
        self.assertEqual(list(self.home.iterdir()), [])
        self.assertFalse((self.root / "sudo.log").exists())

    def mock_command(self, name, body):
        bindir = self.root / "mock-bin"
        bindir.mkdir(exist_ok=True)
        path = bindir / name
        path.write_text("#!/bin/bash\n" + body + "\n")
        path.chmod(0o755)
        environment = self.env.copy()
        environment["PATH"] = str(bindir) + os.pathsep + environment["PATH"]
        return environment

    def test_find_failure_has_no_destination_changes(self):
        self.complete_fixture()
        environment = self.mock_command("find", "exit 7")
        result = self.run_make("install", env=environment)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Unable to traverse", result.stdout)
        self.assertEqual(list(self.home.iterdir()), [])
        self.assertFalse((self.root / "sudo.log").exists())
        self.assert_clean_temp()

    def test_copy_failure_reports_completed_actions_only(self):
        self.complete_fixture()
        environment = self.mock_command("cp", "exit 9")
        result = self.run_make("install", env=environment)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Installation failed", result.stdout)
        self.assertIn("Created directory", result.stdout)
        self.assertNotIn("Copied [", result.stdout)
        self.assert_clean_temp()

    def test_shell_fallback_without_python(self):
        self.complete_fixture()
        bindir = self.root / "no-python"
        bindir.mkdir()
        for command in ("bash", "find", "mktemp", "mkdir", "cp", "mv", "date", "rm", "sudo", "realpath"):
            (bindir / command).symlink_to(shutil.which(command, path=self.env["PATH"]))
        environment = self.env.copy()
        environment["PATH"] = str(bindir)
        result = self.run_make("install", env=environment)
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertIn("Completed actions", result.stdout)
        self.assertIn("Packages are separate", result.stdout)
        self.assert_clean_temp()

    def test_created_directories_respect_caller_umask(self):
        self.complete_fixture()
        previous = os.umask(0o022)
        try:
            result = self.run_make("install")
        finally:
            os.umask(previous)
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertEqual((self.home / "software").stat().st_mode & 0o777, 0o755)
        self.assert_clean_temp()

    def test_missing_curses_falls_back_on_terminal(self):
        self.complete_fixture()
        module_dir = self.root / "modules"
        module_dir.mkdir()
        (module_dir / "curses.py").write_text("raise ImportError('unavailable')\n")
        environment = self.env.copy()
        environment["PYTHONPATH"] = str(module_dir)
        master, slave = pty.openpty()
        process = subprocess.Popen(["make", "-s", "-C", str(self.repo),
                                    "HOME_DIR=" + str(self.home), "install"],
                                   env=environment, stdin=slave, stdout=slave, stderr=slave)
        os.close(slave)
        output = b""
        deadline = time.monotonic() + 15
        try:
            while time.monotonic() < deadline:
                ready, _, _ = select.select([master], [], [], max(0, deadline - time.monotonic()))
                if not ready:
                    break
                try:
                    chunk = os.read(master, 65536)
                except OSError:
                    break
                if not chunk:
                    break
                output += chunk
            self.assertEqual(process.wait(timeout=10), 0)
        finally:
            if process.poll() is None:
                process.kill()
                process.wait()
            os.close(master)
        self.assertIn(b"Completed actions", output)
        self.assertNotIn(b"Deployment complete", output)
        self.assert_clean_temp()

    @unittest.skipUnless(importlib.util.find_spec("curses"), "Python curses unavailable")
    def test_terminal_browser_and_small_terminal(self):
        self.complete_fixture()
        for rows, columns, expected in ((24, 80, b"Deployment complete"), (6, 20, b"Terminal too small")):
            master, slave = pty.openpty()
            fcntl.ioctl(slave, termios.TIOCSWINSZ, struct.pack("HHHH", rows, columns, 0, 0))
            process = subprocess.Popen(["make", "-s", "-C", str(self.repo),
                                        "HOME_DIR=" + str(self.home), "install"],
                                       env=self.env, stdin=slave, stdout=slave, stderr=slave)
            os.close(slave)
            output = b""
            deadline = time.monotonic() + 15
            try:
                while expected not in output and time.monotonic() < deadline:
                    ready, _, _ = select.select([master], [], [], max(0, deadline - time.monotonic()))
                    if not ready:
                        break
                    try:
                        output += os.read(master, 65536)
                    except OSError:
                        break
                self.assertIn(expected, output)
                if rows >= 8:
                    os.write(master, b"s")
                    filtered = b""
                    deadline = time.monotonic() + 10
                    while b"Scripts" not in filtered and time.monotonic() < deadline:
                        ready, _, _ = select.select([master], [], [], max(0, deadline - time.monotonic()))
                        if not ready:
                            break
                        filtered += os.read(master, 65536)
                    self.assertIn(b"Scripts", filtered)
                os.write(master, b"q")
                self.assertEqual(process.wait(timeout=10), 0)
            finally:
                if process.poll() is None:
                    process.kill()
                    process.wait()
                os.close(master)
            self.assert_clean_temp()


if __name__ == "__main__":
    unittest.main()