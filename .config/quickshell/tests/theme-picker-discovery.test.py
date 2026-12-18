import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]


class ThemePickerDiscoveryTest(unittest.TestCase):
    def test_theme_picker_ignores_stale_cache_and_carousel_resets_saved_state(self):
        script = '''const fs = require("fs"), vm = require("vm"), assert = require("assert");
const source = fs.readFileSync(process.argv[1], "utf8");
const carousel = process.argv[1].endsWith("ImageCarouselCarousel.qml");
const context = { isThemeMode: true, imagesLoaded: false, imageArray: [], _lastScan: "",
    root: { imagePickerVisible: true }, Qt: { callLater() {} },
    Model: { loadRows: () => [{ filePath: "/live" }], indexForSelectedImage: () => 0 },
    warmTimer: { restart() {} }, active: true, loadedMode: "theme", currentImage: "",
    modeKey: () => "theme", scanHasOriginalThumbs: () => false, saveModeState() {} };
context.panel = context;
vm.createContext(context);
const start = source.indexOf("    function applyScan(");
const end = source.indexOf(carousel ? "    Process {" : "    function buildScanCmd(", start);
vm.runInContext(source.slice(start, end), context);
context.applyScan("deleted\\tthumbnail\\t/theme/deleted", true, "theme");
assert.equal(context.imageArray.length, 0);
context.applyScan("live\\tthumbnail\\t/theme/live", false, "theme");
assert.equal(context.imageArray[0].filePath, "/live");
if (carousel) {
    context.imageArray = [{ filePath: "/deleted" }];
    context.imagesLoaded = true;
    context.startCurrentForMode = () => {};
    vm.runInContext(source.slice(source.indexOf("    function syncOpen()"), source.indexOf("    Connections {")), context);
    context.syncOpen();
    assert.equal(context.imageArray.length, 0);
    assert.equal(context.imagesLoaded, false);
}'''
        for filename in ("ImageCarouselPanel.qml", "ImageCarouselHearthstone.qml", "ImageCarouselCarousel.qml"):
            with self.subTest(picker=filename):
                subprocess.run(["node", "-e", script, str(ROOT / "panels" / filename)], check=True)

    def test_deleted_theme_disappears_on_next_scan(self):
        for filename in ("ImageCarouselPanel.qml", "ImageCarouselHearthstone.qml", "ImageCarouselCarousel.qml"):
            with self.subTest(picker=filename), tempfile.TemporaryDirectory() as temporary:
                home = Path(temporary)
                saved = home / ".config/quickshell/themes/wallpaper-123456abcdef"
                preset = home / ".config/quickshell/themes/qs-preset-tide"
                aether = home / ".config/aether/themes/other"
                for directory in (saved, preset, aether):
                    (directory / "backgrounds").mkdir(parents=True)
                    (directory / "backgrounds/wallpaper.jpg").write_bytes(b"image")
                source = (ROOT / "panels" / filename).read_text()
                section = source.split('function buildScanCmd(', 1)[1].split('} else {', 1)[0]
                lines = re.findall(r'^\s*("(?:[^"\\]|\\.)*")\s*,?$', section, re.MULTILINE)
                command = " ".join(json.loads(line) for line in lines)
                def scan():
                    result = subprocess.run(["bash", "-c", command], env=dict(os.environ, HOME=temporary),
                                            capture_output=True, text=True, check=True)
                    return {Path(row.split("\t")[2]) for row in result.stdout.splitlines()}
                self.assertEqual(scan(), {saved, preset, aether})
                shutil.rmtree(saved)
                self.assertEqual(scan(), {preset, aether})
                self.assertFalse(saved.exists())

    def test_wallpaper_selection_and_cached_theme_roots(self):
        script = '''const fs = require("fs"), vm = require("vm"), assert = require("assert");
const ctx = {}; vm.createContext(ctx); vm.runInContext(fs.readFileSync(process.argv[1], "utf8"), ctx);
const output = ": DP-1: 100x100, currently displaying: image: /tmp/first.jpg\\n: DP-2: 100x100, currently displaying: image: /tmp/wall paper.jpg\\n";
assert.equal(ctx.currentWallpaperForOutput(output, "DP-2"), "/tmp/wall paper.jpg");
assert.equal(ctx.currentWallpaperForOutput(output, "missing"), "/tmp/first.jpg");
assert.equal(ctx.currentWallpaperForOutput("", "DP-1"), "");
assert(ctx.themeRowsInRoots("/a\\t/b\\t/home/test/.config/quickshell/themes/theme\\n", "/home/test"));
assert(!ctx.themeRowsInRoots("/a\\t/b\\t/home/test/.config/other/themes/theme\\n", "/home/test"));'''
        subprocess.run(["node", "-e", script, str(ROOT / "panels/ImagePickerModel.js")], check=True)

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
            for variant in ("panels",):
                root = {"themeRoot": str(template), "wallpaperSourcePaths": []}
                result = subprocess.run(["node", "-e", javascript, str(ROOT / variant / "ImagePickerModel.js"),
                                         temporary, json.dumps(root)], capture_output=True, text=True, check=True)
                self.assertNotIn(str(home / "missing") + "/theme", result.stdout)
                subprocess.run(["bash", "-c", result.stdout], env=dict(os.environ, HOME=temporary),
                               capture_output=True, text=True, check=True)
                themes = home / ".config/quickshell/themes"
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
                            str(template), str(themes), str(home / "missing-image")],
                           capture_output=True, text=True, check=True)
            for variant in ("panels",):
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
                                         (".config/quickshell/themes/wallpaper-123456abcdef", "bmp"),
                                         (".config/quickshell/themes/existing", "jpg")):
                backgrounds = home / directory / "backgrounds"
                backgrounds.mkdir(parents=True)
                (backgrounds / ("wallpaper." + extension)).write_bytes(b"image")
            cache = home / ".cache/quickshell-theme-picker"
            cache.mkdir(parents=True)
            (cache / "existing.jpg").symlink_to(home / "missing.jpg")
            for variant in ("panels",):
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

    def test_generated_picker_theme_does_not_apply_wallpaper(self):
        with tempfile.TemporaryDirectory() as temporary:
            home = Path(temporary)
            template = home / ".config/aether/theme"
            (template / "backgrounds").mkdir(parents=True)
            (template / "colors.toml").write_text('background = "#111111"\n')
            wallpaper = template / "backgrounds/wall paper.jpg"
            wallpaper.write_bytes(b"image")
            themes = home / ".config/quickshell/themes"
            matugen = home / "matugen"
            palette = {"base%02x" % index: {"dark": {"color": "#%06x" % index}} for index in range(16)}
            matugen.write_text("#!" + sys.executable + "\nprint(" + repr(json.dumps({"base16": palette})) + ")\n")
            matugen.chmod(0o755)
            executable = home / "aether"
            executable.write_text('#!/bin/sh\nprintf "%s\\n" "$@" > "$AETHER_TEST_ARGS"\nprintf "Theme applied successfully\\n"\n')
            executable.chmod(0o755)
            awww = home / "awww"
            awww.write_text('#!/bin/sh\nprintf "%s\\n" "$@" > "$AWWW_TEST_ARGS"\n')
            awww.chmod(0o755)
            arguments = home / "arguments"
            environment = dict(os.environ, HOME=temporary,
                               PATH=temporary + os.pathsep + os.environ.get("PATH", ""),
                               AETHER_TEST_ARGS=str(arguments), AWWW_TEST_ARGS=str(home / "awww-arguments"))
            generated = subprocess.run([sys.executable, str(ROOT / "services/wallpaper-theme.py"), "generate",
                                        str(wallpaper), str(template), str(themes)], env=environment,
                                       capture_output=True, text=True, check=True)
            theme = themes / json.loads(generated.stdout)["name"]
            source = (ROOT / "panels/ImageCarouselPanel.qml").read_text()
            section = source.split('function buildScanCmd(', 1)[1].split('} else {', 1)[0]
            lines = re.findall(r'^\s*("(?:[^"\\]|\\.)*")\s*,?$', section, re.MULTILINE)
            scan = subprocess.run(["bash", "-c", " ".join(json.loads(line) for line in lines)],
                                  env=environment, capture_output=True, text=True, check=True)
            preview = next(row.split("\t")[0] for row in scan.stdout.splitlines()
                           if Path(row.split("\t")[2]) == theme)
            result = subprocess.run([sys.executable, str(ROOT / "services/wallpaper-theme.py"), "apply-picker",
                                     str(theme), str(preview)],
                                    env=environment,
                                    capture_output=True, text=True, check=True)
            self.assertEqual(json.loads(result.stdout)["name"], theme.name)
            self.assertEqual(arguments.read_text().splitlines(),
                             ["--import-colors-toml", str(theme / "colors.toml")])
            self.assertFalse((home / "awww-arguments").exists())


if __name__ == "__main__":
    unittest.main()