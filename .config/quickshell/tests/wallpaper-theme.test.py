import importlib.util
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch


ROOT_SERVICE = Path(__file__).parents[1] / "services/wallpaper-theme.py"
spec = importlib.util.spec_from_file_location("wallpaper_theme", ROOT_SERVICE)
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)


class WallpaperThemeTest(unittest.TestCase):
    def test_builtin_presets_are_distinct_and_never_overwrite_existing_themes(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            template = root / "template"
            template.mkdir()
            (template / "colors.toml").write_text('background = "#111111"\nforeground = "#eeeeee"\ncolor1 = "#ff0000"\n')
            (template / "kitty.conf").write_text('background #111111\n')
            (template / "preview.png").write_bytes(b"old preview")
            wallpaper = root / "wallpaper.jpg"
            wallpaper.write_bytes(b"wallpaper")
            themes = root / "themes"
            existing = themes / "qs-preset-ember"
            existing.mkdir(parents=True)
            (existing / "custom").write_text("leave untouched")

            module.prepare_presets(template, wallpaper, themes)
            module.prepare_presets(template, wallpaper, themes)

            self.assertEqual((existing / "custom").read_text(), "leave untouched")
            self.assertEqual(sorted(path.name for path in themes.glob("qs-preset-*")),
                             ["qs-preset-ember", "qs-preset-forest", "qs-preset-tide"])
            palettes = []
            for name in ("qs-preset-forest", "qs-preset-tide"):
                theme = themes / name
                palettes.append(module.tomllib.loads((theme / "colors.toml").read_text()))
                self.assertTrue(all("color%d" % index in palettes[-1] for index in range(1, 7)))
                self.assertEqual((theme / "backgrounds/wallpaper.jpg").read_bytes(), b"wallpaper")
                self.assertFalse((theme / "preview.png").exists())
                self.assertIn(palettes[-1]["background"], (theme / "kitty.conf").read_text())
            self.assertNotEqual(palettes[0]["background"], palettes[1]["background"])

    def test_preset_backend_application_is_explicit(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            template = root / "template"
            (template / "backgrounds").mkdir(parents=True)
            (template / "colors.toml").write_text('background = "#111111"\nforeground = "#eeeeee"\n')
            wallpaper = template / "backgrounds/wallpaper.png"
            wallpaper.write_bytes(b"wallpaper")
            themes = root / "themes"
            with patch.object(module.subprocess, "run") as run:
                module.prepare_available_presets(root / "missing", template, root / "missing.png", [], themes)
                run.assert_not_called()
            theme = themes / "qs-preset-tide"
            image = theme / "backgrounds/wallpaper.png"
            with patch.object(module.shutil, "which", return_value="/usr/bin/omarchy-theme-set"), patch.object(module.subprocess, "run") as run:
                module.apply_directory(theme, root / "install", str(image))
                self.assertEqual(run.call_args.args[0], ["/usr/bin/omarchy-theme-set", theme.name])
            with patch.object(module.shutil, "which", return_value=None), patch.object(module, "aether_executable", return_value="/usr/bin/aether"), patch.object(module.subprocess, "run") as run:
                run.return_value.stdout = "Theme applied successfully\n"
                module.apply_directory(theme, root / "install", str(image))
                self.assertEqual(run.call_args.args[0], ["/usr/bin/aether", "--import-colors-toml", str(theme / "colors.toml"), "--wallpaper", str(image)])

    def test_wallpaper_apply_uses_available_backend_and_propagates_failures(self):
        with tempfile.TemporaryDirectory() as temporary:
            image = Path(temporary) / "wall ' #100%.png"
            image.touch()
            with patch.object(module.shutil, "which", side_effect=lambda name: "/usr/bin/awww" if name == "awww" else None), patch.object(module.subprocess, "run") as run:
                module.apply_wallpaper(str(image), str(Path(temporary) / "missing"))
                self.assertEqual(run.call_args.args[0], ["/usr/bin/awww", "img", str(image)])
                run.side_effect = subprocess.CalledProcessError(1, "awww", stderr="daemon unavailable")
                with self.assertRaises(subprocess.CalledProcessError):
                    module.apply_wallpaper(str(image), str(Path(temporary) / "missing"))
            with patch.object(module.shutil, "which", return_value=None):
                with self.assertRaisesRegex(ValueError, "No supported wallpaper command"):
                    module.apply_wallpaper(str(image), str(Path(temporary) / "missing"))

    def test_wallpaper_apply_cli_uses_omarchy_or_awww_and_reports_errors(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            image = root / "wall ' #100%.png"
            image.touch()
            bindir = root / "bin"
            bindir.mkdir()
            arguments = root / "arguments.json"
            executable = bindir / "awww"
            executable.write_text('#!' + sys.executable + '\nimport json, os, sys\nwith open(os.environ["TEST_ARGS"], "w") as output: json.dump(sys.argv[1:], output)\nif os.environ.get("TEST_FAIL"): print("daemon unavailable", file=sys.stderr); sys.exit(7)\n')
            executable.chmod(0o755)
            environment = dict(os.environ, PATH=str(bindir), TEST_ARGS=str(arguments))
            command = [sys.executable, str(ROOT_SERVICE), "apply-wallpaper", str(image), str(root / "missing")]
            result = subprocess.run(command, env=environment, capture_output=True, text=True)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(json.loads(arguments.read_text()), ["img", str(image)])
            result = subprocess.run(command, env=dict(environment, TEST_FAIL="1"), capture_output=True, text=True)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("daemon unavailable", result.stderr)
            omarchy = root / "omarchy/bin/omarchy-theme-bg-set"
            omarchy.parent.mkdir(parents=True)
            shutil.copyfile(executable, omarchy)
            omarchy.chmod(0o755)
            command[-1] = str(root / "omarchy")
            result = subprocess.run(command, env=environment, capture_output=True, text=True)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(json.loads(arguments.read_text()), [str(image)])
            image.unlink()
            arguments.unlink()
            result = subprocess.run(command, env=environment, capture_output=True, text=True)
            self.assertNotEqual(result.returncode, 0)
            self.assertFalse(arguments.exists())

    def test_batch_is_idempotent_mode_aware_and_handles_symlinks(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            template = root / "template"
            template.mkdir()
            (template / "colors.toml").write_text('background = "#111111"\n')
            first = root / "first"
            second = root / "second"
            first.mkdir()
            second.mkdir()
            image = first / "wall\n'paper.PNG"
            image.write_bytes(b"first image")
            (second / image.name).write_bytes(b"different image")
            (second / "alias.png").symlink_to(image)
            extensionless = root / "image-data"
            extensionless.write_bytes(b"third image")
            (second / "linked.webp").symlink_to(extensionless)
            (second / "broken.jpg").symlink_to(root / "missing")
            (second / "ignored.txt").write_bytes(b"ignored")
            directory_link = root / "linked directory"
            directory_link.symlink_to(first, target_is_directory=True)
            palette = {"base%02x" % index: {mode: {"color": "#%06x" % index} for mode in ("dark", "light")} for index in range(16)}
            with patch.object(module.subprocess, "run") as run:
                run.return_value.stdout = json.dumps({"base16": palette})
                roots = [first, second, directory_link, root / "missing"]
                def batch(mode):
                    return module.generate_missing(module.discover_wallpapers(roots), template, root / "themes", mode)
                initial = batch("dark")
                self.assertEqual((initial["generated"], initial["skipped"]), (3, 0))
                self.assertTrue(any(preview["wallpaper"].endswith(".webp") for preview in initial["previews"]))
                self.assertEqual((batch("dark")["generated"], run.call_count), (0, 3))
                self.assertEqual(batch("light")["generated"], 3)
                image.write_bytes(b"changed image")
                self.assertEqual(batch("dark")["generated"], 1)
                self.assertEqual(batch("dark")["generated"], 0)
                self.assertEqual(run.call_count, 7)

    def test_legacy_manifest_and_invalid_manifest_matching(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            template = root / "template"
            template.mkdir()
            (template / "colors.toml").write_text('background = "#111111"\n')
            image = root / "image.png"
            image.write_bytes(b"image content")
            palette = {"base%02x" % index: {"dark": {"color": "#%06x" % index}} for index in range(16)}
            with patch.object(module.subprocess, "run") as run:
                run.return_value.stdout = json.dumps({"base16": palette})
                original = module.generate(image, template, root / "themes", "dark")
                manifest = root / "themes" / original["name"] / "quickshell-preview.json"
                legacy = dict(original)
                del legacy["wallpaper_sha256"]
                manifest.write_text(json.dumps(legacy))
                result = module.generate_missing([image], template, root / "themes", "dark")
                self.assertEqual((result["generated"], result["skipped"]), (0, 1))
                legacy["wallpaper"] = str(image)
                manifest.write_text(json.dumps(legacy))
                self.assertEqual(module.generate_missing([image], template, root / "themes", "dark")["generated"], 1)
                self.assertEqual(run.call_count, 2)

    def test_batch_reports_failure_and_continues(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            template = root / "template"
            template.mkdir()
            (template / "colors.toml").write_text('background = "#111111"\n')
            broken = root / "missing.png"
            valid = root / "valid.png"
            valid.write_bytes(b"valid")
            palette = {"base%02x" % index: {"dark": {"color": "#%06x" % index}} for index in range(16)}
            with patch.object(module.subprocess, "run") as run:
                run.return_value.stdout = json.dumps({"base16": palette})
                result = module.generate_missing([broken, valid], template, root / "themes", "dark")
            self.assertEqual(result["generated"], 1)
            self.assertEqual(len(result["failures"]), 1)
            self.assertIn("missing.png", result["failures"][0])

    def test_concurrent_manual_and_batch_generation_share_lock(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            template = root / "template"
            template.mkdir()
            (template / "colors.toml").write_text('background = "#111111"\n')
            wallpapers = root / "wallpapers"
            wallpapers.mkdir()
            image = wallpapers / "image.png"
            image.write_bytes(b"image")
            executable = root / "matugen"
            palette = {"base%02x" % index: {"dark": {"color": "#%06x" % index}} for index in range(16)}
            executable.write_text('#!' + sys.executable + '\nimport os\nwith open(os.environ["MATUGEN_CALLS"], "a") as calls: calls.write("call\\n")\nprint(' + repr(json.dumps({"base16": palette})) + ')\n')
            executable.chmod(0o755)
            calls = root / "calls"
            environment = dict(os.environ, PATH=str(root) + os.pathsep + os.environ.get("PATH", ""), MATUGEN_CALLS=str(calls))
            themes = root / "themes"
            commands = [[sys.executable, str(ROOT_SERVICE), "generate", str(image), str(template), str(themes)],
                        [sys.executable, str(ROOT_SERVICE), "generate-missing", str(template), str(themes), str(wallpapers),
                         "--mode", "dark", "--fallback-template", str(root / "fallback")]]
            processes = [subprocess.Popen(command, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, env=environment) for command in commands]
            for process in processes:
                stdout, stderr = process.communicate(timeout=30)
                self.assertEqual(process.returncode, 0, stderr)
                json.loads(stdout)
            self.assertEqual(calls.read_text().splitlines(), ["call"])
            self.assertEqual(len(module.list_previews(themes)), 1)

    @unittest.skipUnless(os.environ.get("QS_TEST_WALLPAPER") and shutil.which("matugen"), "real matugen and a test wallpaper are required")
    def test_real_matugen(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            template = root / "current"
            template.mkdir()
            (template / "colors.toml").write_text('background = "#111111"\nforeground = "#eeeeee"\ncolor1 = "#ff0000"\n')
            for mode in ("dark", "light"):
                result = module.generate(os.environ["QS_TEST_WALLPAPER"], template, root / "themes", mode)
                self.assertEqual(len(result["colors"]), 16)
                self.assertTrue(Path(result["wallpaper"]).is_file())
                self.assertIn('mode', result)
                self.assertEqual(result["mode"], mode)
                batch = module.generate_missing([os.environ["QS_TEST_WALLPAPER"]], template, root / "batch", mode)
                self.assertEqual(batch["generated"], 1)
                repeated = module.generate_missing([os.environ["QS_TEST_WALLPAPER"]], template, root / "batch", mode)
                self.assertEqual((repeated["generated"], repeated["skipped"]), (0, 1))

    def test_generation_is_isolated_and_preserves_template(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            template = root / "current"
            template.mkdir()
            (template / "colors.toml").write_text('background = "#111111"\nforeground = "#eeeeee"\ncolor1 = "#ff0000"\n')
            (template / "kitty.conf").write_text('background #111111\ncolor1 #ff0000\n')
            (template / "hyprland.conf").write_text('rgb(ff0000) rgba(ff0000cc)\n')
            (template / "hyprlock.conf").write_text('rgba(255, 0, 0, 0.7)\n')
            wallpaper = root / "wall paper.png"
            wallpaper.write_bytes(b"wallpaper")
            palette = {"base%02x" % index: {"dark": {"color": "#%06x" % index}} for index in range(16)}
            with patch.object(module.subprocess, "run") as run:
                run.return_value.stdout = json.dumps({"base16": palette})
                result = module.generate(wallpaper, template, root / "themes", "dark")
            self.assertEqual(run.call_count, 1)
            self.assertIn("--dry-run", run.call_args.args[0])
            generated = root / "themes" / result["name"]
            self.assertEqual(Path(result["wallpaper"]).read_bytes(), b"wallpaper")
            self.assertIn('color1 = "#000008"', (generated / "colors.toml").read_text())
            self.assertIn("color1 #000008", (generated / "kitty.conf").read_text())
            self.assertEqual((generated / "hyprland.conf").read_text(), 'rgb(000008) rgba(000008cc)\n')
            self.assertEqual((generated / "hyprlock.conf").read_text(), 'rgba(0, 0, 8, 0.7)\n')
            self.assertIn('#ff0000', (template / "colors.toml").read_text())
            self.assertEqual(json.loads((generated / "quickshell-preview.json").read_text()), result)
            self.assertEqual(module.list_previews(root / "themes"), [result])

    def test_apply_requires_installed_command(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            theme = root / "wallpaper-123456abcdef"
            theme.mkdir()
            (theme / "quickshell-preview.json").write_text('{}')
            (theme / "colors.toml").write_text('background = "#111111"\n')
            with patch.object(module.shutil, "which", return_value=None), patch.object(module, "aether_executable", return_value=None), patch.object(module.subprocess, "run") as run:
                with self.assertRaisesRegex(ValueError, "omarchy-theme-set"):
                    module.apply(theme.name, root, root / "missing")
                run.assert_not_called()

    def test_apply_invokes_existing_tool_only_on_request(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            theme = root / "wallpaper-123456abcdef"
            theme.mkdir()
            (theme / "quickshell-preview.json").write_text('{}')
            (theme / "colors.toml").write_text('background = "#111111"\n')
            with patch.object(module.shutil, "which", return_value="/usr/bin/omarchy-theme-set"), patch.object(module.subprocess, "run") as run:
                module.apply(theme.name, root, str(root))
                self.assertEqual(run.call_args.args[0], ["/usr/bin/omarchy-theme-set", theme.name])

    def test_apply_uses_aether_with_wallpaper_when_omarchy_is_unavailable(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            theme = root / "wallpaper-123456abcdef"
            theme.mkdir()
            (theme / "backgrounds").mkdir()
            wallpaper = theme / "backgrounds" / "wallpaper.jpg"
            wallpaper.touch()
            (theme / "colors.toml").write_text('background = "#112233"\n')
            (theme / "quickshell-preview.json").write_text(json.dumps({"wallpaper": str(wallpaper)}))
            with patch.object(module.shutil, "which", return_value=None), patch.object(module, "aether_executable", return_value="/usr/bin/aether"), patch.object(module.subprocess, "run") as run:
                run.return_value.stdout = "Theme applied successfully\n"
                result = module.apply(theme.name, root, str(root))
            self.assertEqual(run.call_args.args[0], ["/usr/bin/aether", "--import-colors-toml", str(theme / "colors.toml"), "--wallpaper", str(wallpaper)])
            self.assertEqual(result["colors"]["background"], "#112233")

    def test_aether_apply_uses_background_instead_of_preview(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            (root / "backgrounds").mkdir()
            wallpaper = root / "backgrounds" / "wallpaper.jpg"
            wallpaper.touch()
            preview = root / "preview.png"
            preview.touch()
            (root / "colors.toml").write_text('background = "#112233"\n')
            with patch.object(module.shutil, "which", return_value=None), patch.object(module, "aether_executable", return_value="/usr/bin/aether"), patch.object(module.subprocess, "run") as run:
                run.return_value.stdout = "Theme applied successfully\n"
                module.apply_directory(root, root / "missing", str(preview))
            self.assertEqual(run.call_args.args[0][-2:], ["--wallpaper", str(wallpaper)])

    def test_aether_discovery_uses_desktop_entry(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            desktop = root / "applications/aether.desktop"
            desktop.parent.mkdir()
            desktop.write_text('[Desktop Entry]\nExec="/example/aether" %u\n')
            with patch.dict(os.environ, {"XDG_DATA_HOME": str(root), "XDG_DATA_DIRS": str(root / "empty")}), patch.object(module.shutil, "which", side_effect=lambda name: name if name == "/example/aether" else None):
                self.assertEqual(module.aether_executable(), "/example/aether")

    def test_picker_cli_applies_aether_theme_with_local_paths(self):
        with tempfile.TemporaryDirectory() as temporary:
            home = Path(temporary)
            theme = home / ".config/aether/themes/example theme"
            (theme / "backgrounds").mkdir(parents=True)
            wallpaper = theme / "backgrounds/wall paper.jpg"
            wallpaper.touch()
            (theme / "colors.toml").write_text('background = "#112233"\n')
            executable = home / "aether"
            executable.write_text('#!/bin/sh\nprintf "%s\\n" "$@" > "$AETHER_TEST_ARGS"\nprintf "Theme applied successfully\\n"\n')
            executable.chmod(0o755)
            desktop = home / ".local/share/applications/aether.desktop"
            desktop.parent.mkdir(parents=True)
            desktop.write_text('[Desktop Entry]\nExec="' + str(executable) + '" %u\n')
            arguments = home / "arguments"
            environment = dict(os.environ, HOME=temporary, PATH=temporary,
                               XDG_DATA_HOME=str(home / ".local/share"), XDG_DATA_DIRS=str(home / "empty"),
                               AETHER_TEST_ARGS=str(arguments))
            result = subprocess.run([sys.executable, str(ROOT_SERVICE), "apply-picker", str(theme),
                                     str(home / "missing"), str(wallpaper)], env=environment,
                                    capture_output=True, text=True, check=True)
            self.assertEqual(json.loads(result.stdout)["colors"]["background"], "#112233")
            self.assertEqual(arguments.read_text().splitlines(),
                             ["--import-colors-toml", str(theme / "colors.toml"), "--wallpaper", str(wallpaper)])

    def test_missing_template_does_not_create_themes(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            (root / "wall.png").touch()
            with self.assertRaises((ValueError, OSError)):
                module.generate(root / "wall.png", root / "missing", root / "themes", "dark")
            self.assertFalse((root / "themes").exists())


if __name__ == "__main__":
    unittest.main()