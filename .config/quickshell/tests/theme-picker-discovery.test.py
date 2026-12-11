import json
import os
from pathlib import Path
import re
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]


class ThemePickerDiscoveryTest(unittest.TestCase):
    def test_preset_command_uses_selected_backend_and_quotes_paths(self):
        with tempfile.TemporaryDirectory(prefix="qs preset ' ") as temporary:
            home = Path(temporary)
            service = home / ".config/quickshell/services/wallpaper-theme.py"
            service.parent.mkdir(parents=True)
            service.symlink_to(ROOT / "services/wallpaper-theme.py")
            template = home / ".config/aether/theme"
            (template / "backgrounds").mkdir(parents=True)
            (template / "colors.toml").write_text('background = "#111111"\n')
            (template / "backgrounds/wall paper.jpg").write_bytes(b"image")
            javascript = 'const fs = require("fs"), vm = require("vm"); const ctx = {}; vm.createContext(ctx); vm.runInContext(fs.readFileSync(process.argv[1], "utf8"), ctx); console.log(ctx.preparePresetsCommand(process.argv[2], JSON.parse(process.argv[3])));'
            for variant, aether in (("panels", True), ("variants/V2/panels", False)):
                root = {"useAetherPalette": aether, "omarchyCurrentRoot": str(home / "missing"),
                        "currentBackgroundPath": str(home / "missing-image"), "wallpaperSourcePaths": []}
                result = subprocess.run(["node", "-e", javascript, str(ROOT / variant / "ImagePickerModel.js"),
                                         temporary, json.dumps(root)], capture_output=True, text=True, check=True)
                subprocess.run(["bash", "-c", result.stdout], env=dict(os.environ, HOME=temporary),
                               capture_output=True, text=True, check=True)
                themes = home / (".config/aether/themes" if aether else ".config/omarchy/themes")
                self.assertEqual(len(list(themes.glob("qs-preset-*/colors.toml"))), 3)

    def test_all_pickers_discover_prepared_presets(self):
        with tempfile.TemporaryDirectory() as temporary:
            home = Path(temporary)
            template = home / ".config/aether/theme"
            (template / "backgrounds").mkdir(parents=True)
            (template / "colors.toml").write_text('background = "#111111"\nforeground = "#eeeeee"\n')
            (template / "backgrounds/wallpaper.jpg").write_bytes(b"image")
            themes = home / ".config/aether/themes"
            subprocess.run(["python3", str(ROOT / "services/wallpaper-theme.py"), "prepare-presets",
                            str(home / "missing"), str(template), str(themes), str(home / "missing-image")],
                           capture_output=True, text=True, check=True)
            for variant in ("panels", "variants/V2/panels"):
                script = 'const fs = require("fs"), vm = require("vm"); const ctx = {}; vm.createContext(ctx); vm.runInContext(fs.readFileSync(process.argv[1], "utf8"), ctx); console.log(JSON.stringify(ctx.paletteForText(fs.readFileSync(process.argv[2], "utf8"))));'
                palette = subprocess.run(["node", "-e", script, str(ROOT / variant / "ImagePickerModel.js"),
                                          str(themes / "qs-preset-tide/colors.toml")], capture_output=True, text=True, check=True)
                self.assertEqual(len(json.loads(palette.stdout)), 6)
                for filename in ("ImageCarouselPanel.qml", "ImageCarouselHearthstone.qml", "ImageCarouselCarousel.qml"):
                    with self.subTest(variant=variant, picker=filename):
                        source = (ROOT / variant / filename).read_text()
                        self.assertIn("Model.preparePresetsCommand(", source)
                        section = source.split('function buildScanCmd(', 1)[1].split('} else {', 1)[0]
                        lines = re.findall(r'^\s*("(?:[^"\\]|\\.)*")\s*,?$', section, re.MULTILINE)
                        command = " ".join(json.loads(line) for line in lines)
                        result = subprocess.run(["bash", "-c", command], env=dict(os.environ, HOME=temporary),
                                                capture_output=True, text=True, check=True)
                        rows = [line.split("\t") for line in result.stdout.splitlines()]
                        self.assertEqual({Path(row[2]).name for row in rows},
                                         {"qs-preset-ember", "qs-preset-forest", "qs-preset-tide"})
                        self.assertTrue(all(Path(row[0]).resolve().read_bytes() == b"image" for row in rows))

    def test_pickers_scan_generated_and_aether_themes(self):
        with tempfile.TemporaryDirectory() as temporary:
            home = Path(temporary)
            for directory, extension in ((".config/aether/themes/existing", "jpg"),
                                         (".config/omarchy/themes/wallpaper-123456abcdef", "bmp"),
                                         (".config/omarchy/themes/existing", "jpg")):
                backgrounds = home / directory / "backgrounds"
                backgrounds.mkdir(parents=True)
                (backgrounds / ("wallpaper." + extension)).write_bytes(b"image")
            cache = home / ".cache/quickshell-theme-picker"
            cache.mkdir(parents=True)
            (cache / "existing.jpg").symlink_to(home / "missing.jpg")
            for variant in ("panels", "variants/V2/panels"):
                for filename in ("ImageCarouselPanel.qml", "ImageCarouselHearthstone.qml", "ImageCarouselCarousel.qml"):
                    with self.subTest(variant=variant, picker=filename):
                        source = (ROOT / variant / filename).read_text()
                        section = source.split('function buildScanCmd(', 1)[1].split('} else {', 1)[0]
                        lines = re.findall(r'^\s*("(?:[^"\\]|\\.)*")\s*,?$', section, re.MULTILINE)
                        command = " ".join(json.loads(line) for line in lines)
                        result = subprocess.run(["bash", "-c", command], env=dict(os.environ, HOME=temporary),
                                                capture_output=True, text=True, check=True)
                        rows = [line.split("\t") for line in result.stdout.splitlines()]
                        self.assertEqual({Path(row[2]).name for row in rows},
                                         {"existing", "wallpaper-123456abcdef"})
                        self.assertEqual(len(rows), 2)
                        self.assertTrue(all(Path(row[0]).is_file() for row in rows))
                        existing = next(row for row in rows if Path(row[2]).name == "existing")
                        self.assertEqual(Path(existing[0]).resolve(), home / ".config/aether/themes/existing/backgrounds/wallpaper.jpg")
                        self.assertIn('!isThemeMode && images.length === 0', source)


if __name__ == "__main__":
    unittest.main()