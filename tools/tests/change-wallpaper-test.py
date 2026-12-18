import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "tools/bash/bin/change-wallpaper"
SERVICE = ROOT / ".config/quickshell/services/wallpaper-theme.py"


class ChangeWallpaperTest(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.home = Path(self.temporary.name)
        self.wallpapers = self.home / "wall papers"
        self.wallpapers.mkdir()
        self.wallpaper = self.wallpapers / "wall ' #100%.png"
        self.wallpaper.write_bytes(b"image")
        template = self.home / ".config/aether/theme"
        template.mkdir(parents=True)
        (template / "colors.toml").write_text('background = "#111111"\nforeground = "#eeeeee"\ncolor1 = "#ff0000"\n')
        shutil.copytree(ROOT / ".config/matugen", self.home / ".config/matugen")
        service = self.home / ".config/quickshell/services/wallpaper-theme.py"
        service.parent.mkdir(parents=True)
        shutil.copyfile(SERVICE, service)
        self.bin = self.home / "bin"
        self.bin.mkdir()
        palette = {"base%02x" % index: {"dark": {"color": "#%06x" % index}}
                   for index in range(16)}
        self.executable("matugen", "import json, os, pathlib, subprocess, sys, tomllib\n"
            "config = pathlib.Path(sys.argv[sys.argv.index('--config') + 1])\n"
            "with open(os.environ['MATUGEN_CONFIGS'], 'a') as calls: calls.write(str(config) + '\\n')\n"
            "for template in tomllib.loads(config.read_text())['templates'].values():\n"
            "    if not pathlib.Path(template['input_path']).expanduser().is_file(): sys.exit('missing template')\n"
                "if '--dry-run' in sys.argv:\n"
                "    if os.environ.get('FAIL_MATUGEN'): sys.exit('generation failed')\n"
                "    print(" + repr(json.dumps({"base16": palette})) + ")\n"
                "else:\n"
                "    if os.environ.get('FAIL_RENDER'): sys.exit('render failed')\n"
                "    home = pathlib.Path(os.environ['HOME'])\n"
                "    (home / '.config/kitty/htmldigger.conf').write_text('background #000000\\nforeground #000005\\n')\n"
                "    (home / 'system-outputs').write_text('gtk hyprland')\n"
                        )
        self.executable("aether", "import json, os, pathlib, shutil, sys\n"
                        "if os.environ.get('FAIL_AETHER'): sys.exit('application failed')\n"
                        "with open(os.environ['AETHER_ARGS'], 'w') as output: json.dump(sys.argv[1:], output)\n"
                        "theme = pathlib.Path(os.environ['HOME'], '.config/aether/theme')\n"
                        "shutil.copyfile(sys.argv[2], theme / 'colors.toml')\n"
                        "print('Theme applied successfully')\n")
        self.executable("awww", "import json, os, sys\n"
                        "if os.environ.get('FAIL_AWWW'): sys.exit('daemon unavailable')\n"
                        "with open(os.environ['AWWW_ARGS'], 'w') as output: json.dump(sys.argv[1:], output)\n")
        self.executable("pkill", "import json, os, sys\n"
                "with open(os.environ['PKILL_ARGS'], 'w') as output: json.dump(sys.argv[1:], output)\n"
                "sys.exit(int(os.environ.get('PKILL_STATUS', '0')))\n")
        self.kitty = self.home / ".config/kitty/htmldigger.conf"
        self.kitty.parent.mkdir(parents=True)
        self.kitty.write_text("previous Kitty theme\n")
        self.arguments = self.home / "arguments.json"
        self.environment = dict(os.environ, HOME=str(self.home),
                                PATH=str(self.bin) + os.pathsep + os.environ.get("PATH", ""),
                                AETHER_ARGS=str(self.arguments), XDG_DATA_HOME=str(self.home / "data"),
                                AWWW_ARGS=str(self.home / "awww-arguments.json"),
                                MATUGEN_CONFIGS=str(self.home / "matugen-configs"),
                                PKILL_ARGS=str(self.home / "pkill-arguments.json"),
                                XDG_DATA_DIRS=str(self.home / "empty"))

    def executable(self, name, body):
        path = self.bin / name
        path.write_text("#!" + sys.executable + "\n" + body)
        path.chmod(0o755)

    def run_script(self, **environment):
        return subprocess.run(["bash", str(SCRIPT), str(self.wallpapers)],
                              env=dict(self.environment, **environment), capture_output=True, text=True)

    def test_generates_and_applies_wallpaper_theme(self):
        result = self.run_script()
        self.assertEqual(result.returncode, 0, result.stderr)
        arguments = json.loads(self.arguments.read_text())
        self.assertEqual(arguments[0], "--import-colors-toml")
        self.assertEqual(arguments[2], "--wallpaper")
        theme = Path(arguments[1]).parent
        self.assertEqual(theme.parent, self.home / ".config/quickshell/themes")
        self.assertTrue((theme / "colors.toml").is_file())
        self.assertEqual(Path(arguments[3]).read_bytes(), self.wallpaper.read_bytes())
        self.assertEqual(json.loads((self.home / "awww-arguments.json").read_text()), ["img", arguments[3]])
        self.assertEqual(self.kitty.read_text(), "background #000000\nforeground #000005\n")
        self.assertEqual((self.home / "system-outputs").read_text(), "gtk hyprland")
        self.assertEqual((self.home / "matugen-configs").read_text().splitlines(),
                 [str(self.home / ".config/matugen/config.toml")] * 2)
        self.assertEqual((self.home / ".config/quickshell/theme.name").read_text().strip(), theme.name)
        colors = (theme / "colors.toml").read_text()
        self.assertIn('background = "#000000"', colors)
        self.assertIn('color1 = "#000008"', colors)
        self.assertEqual(json.loads((self.home / "pkill-arguments.json").read_text()),
                 ["-USR1", "-u", str(os.getuid()), "-x", "kitty"])
        backups = list(self.kitty.parent.glob("htmldigger.conf.backup.*"))
        self.assertEqual(len(backups), 1)
        self.assertEqual(backups[0].read_text(), "previous Kitty theme\n")
        self.assertIn(str(self.wallpaper), result.stdout)
        self.assertEqual(self.run_script().returncode, 0)
        self.assertEqual(len(list(theme.parent.glob("wallpaper-*"))), 1)

    def test_generation_failure_does_not_apply(self):
        result = self.run_script(FAIL_MATUGEN="1")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("generation failed", result.stderr)
        self.assertNotIn("Traceback", result.stderr)
        self.assertFalse(self.arguments.exists())
        self.assertNotIn("Wallpaper changed to:", result.stdout)

    def test_application_failure_is_reported(self):
        result = self.run_script(FAIL_AETHER="1")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("application failed", result.stderr)
        self.assertFalse((self.home / "awww-arguments.json").exists())
        self.assertNotIn("Wallpaper changed to:", result.stdout)

    def test_wallpaper_backend_failure_is_reported(self):
        result = self.run_script(FAIL_AWWW="1")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Aether theme applied, but awww wallpaper update failed: daemon unavailable", result.stderr)
        self.assertNotIn("Wallpaper changed to:", result.stdout)

    def test_render_failure_reports_partial_application(self):
        result = self.run_script(FAIL_RENDER="1")
        self.assertNotEqual(result.returncode, 0)
        self.assertTrue(self.arguments.exists())
        self.assertIn("Aether theme applied, but Matugen system outputs failed", result.stderr)
        self.assertEqual(self.kitty.read_text(), "previous Kitty theme\n")
        self.assertFalse((self.home / ".config/quickshell/theme.name").exists())

    def test_reload_failure_is_reported(self):
        result = self.run_script(PKILL_STATUS="2")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Kitty reload failed", result.stderr)
        self.assertEqual(self.kitty.read_text(), "background #000000\nforeground #000005\n")

    def test_missing_matugen_config_does_not_apply(self):
        (self.home / ".config/matugen/config.toml").unlink()
        result = self.run_script()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Matugen system configuration is not installed", result.stderr)
        self.assertIn(str(self.home / ".config/matugen/config.toml"), result.stderr)
        self.assertIn("deploy the Matugen config and templates", result.stderr)
        self.assertFalse(self.arguments.exists())
        self.assertEqual(self.kitty.read_text(), "previous Kitty theme\n")


if __name__ == "__main__":
    unittest.main()