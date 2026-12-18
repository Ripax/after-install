import importlib.util
import io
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
    def test_matugen_rejects_ambiguous_output_path_expansion(self):
        with tempfile.TemporaryDirectory() as temporary:
            config = Path(temporary) / "config.toml"
            for output in ("$HOME/output.css", "~other/output.css", "~/link/../output.css", ""):
                config.write_text('[templates.test]\noutput_path = ' + json.dumps(output) + '\n')
                with self.assertRaisesRegex(ValueError, "Unsupported Matugen template output_path"):
                    module.matugen_output_links(config)

    def test_matugen_output_links_preserve_custom_and_broken_symlinks(self):
        with tempfile.TemporaryDirectory() as temporary, patch.dict(os.environ, {"HOME": temporary}):
            home = Path(temporary)
            outputs = home / ".config/gtk-4.0"
            outputs.mkdir(parents=True)
            external = home / "external.css"
            external.write_text("custom content")
            external.chmod(0o444)
            linked = outputs / "gtk.css"
            linked.symlink_to(external)
            broken = outputs / "broken.css"
            broken.symlink_to(home / "missing")
            cyclic = outputs / "cyclic.css"
            cyclic.symlink_to(cyclic.name)
            regular = outputs / "regular.css"
            regular.write_text("regular content")
            config = home / "matugen.toml"
            config.write_text("[config]\n" + "".join(
                '[templates.t%d]\noutput_path = %s\n' % (index, json.dumps(str(path)))
                for index, path in enumerate((linked, broken, cyclic, regular))))
            links = module.matugen_output_links(config)
            backups = module.detach_matugen_links(links)
            self.assertEqual(len(backups), 3)
            for output, backup in backups:
                self.assertFalse(output.is_symlink())
                self.assertTrue(backup.is_symlink())
            self.assertEqual(os.readlink(backups[0][1]), str(external))
            self.assertEqual(os.readlink(backups[1][1]), str(home / "missing"))
            self.assertEqual(external.read_text(), "custom content")
            self.assertEqual(regular.read_text(), "regular content")
            module.restore_matugen_links(backups)
            self.assertTrue(linked.is_symlink())
            self.assertTrue(broken.is_symlink())
            self.assertTrue(cyclic.is_symlink())

    def test_matugen_retains_only_trusted_repository_links(self):
        with tempfile.TemporaryDirectory() as temporary, patch.dict(os.environ, {"HOME": temporary}):
            home = Path(temporary)
            repo = home / "repo"
            (repo / ".git").mkdir(parents=True)
            paths = [Path(".config/kitty/htmldigger.conf"), Path(".config/hypr/colors.lua")]
            for relative in paths:
                source = repo / relative
                source.parent.mkdir(parents=True, exist_ok=True)
                source.write_text("source")
                output = home / relative
                output.parent.mkdir(parents=True, exist_ok=True)
                output.symlink_to(source)
            config = home / "matugen.toml"
            config.write_text("[config]\n" + "".join(
                '[templates.t%d]\noutput_path = %s\n' % (index, json.dumps(str(home / path)))
                for index, path in enumerate(paths)))
            self.assertEqual(module.matugen_output_links(config), [])
            (repo / paths[0]).unlink()
            self.assertEqual(module.matugen_output_links(config), [home / paths[0]])

    def test_matugen_preparation_rolls_back_if_an_output_changes(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            first = root / "first.css"
            first.symlink_to("missing")
            second = root / "second.css"
            second.write_text("user replacement")
            with self.assertRaisesRegex(ValueError, "changed during preparation"):
                module.detach_matugen_links([first, second])
            self.assertTrue(first.is_symlink())
            self.assertEqual(os.readlink(first), "missing")
            self.assertEqual(second.read_text(), "user replacement")
            self.assertEqual(list(root.glob("*.backup.*")), [])

    def test_matugen_rejects_external_parent_and_hardlinked_outputs(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            home = root / "home"
            home.mkdir()
            external = root / "external"
            external.mkdir()
            config = home / "matugen.toml"
            config.write_text('[templates.test]\noutput_path = "~/.config/gtk.css"\n')
            (home / ".config").symlink_to(external, target_is_directory=True)
            with patch.dict(os.environ, {"HOME": str(home)}):
                with self.assertRaisesRegex(ValueError, "parent resolves outside home"):
                    module.matugen_output_links(config)
                (home / ".config").unlink()
                (home / ".config").mkdir()
                source = home / "source"
                source.write_text("untouched")
                os.link(source, home / ".config/gtk.css")
                with self.assertRaisesRegex(ValueError, "user-owned regular file"):
                    module.matugen_output_links(config)
                self.assertEqual(source.read_text(), "untouched")

    @unittest.skipUnless(shutil.which("matugen"), "real matugen is required")
    def test_real_matugen_apply_replaces_gtk_symlink_without_touching_target(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            home = root / "home"
            home.mkdir()
            image = ROOT_SERVICE.parents[1] / "themes/qs-preset-forest/backgrounds/wallpaper.jpg"
            theme = home / ".config/aether/theme"
            theme.mkdir(parents=True)
            (theme / "colors.toml").write_text('background = "#111111"\nforeground = "#eeeeee"\n')
            config = home / ".config/matugen/config.toml"
            config.parent.mkdir(parents=True)
            output = home / ".config/gtk-4.0/gtk.css"
            output.parent.mkdir(parents=True)
            target = root / "usr/share/themes/adw-gtk3-dark/gtk-4.0/gtk.css"
            target.parent.mkdir(parents=True)
            target.write_text("system theme must stay unchanged\n")
            target.chmod(0o444)
            output.symlink_to(target)
            template = ROOT_SERVICE.parents[2] / "matugen/templates/gtk.css"
            config.write_text('[config]\n[templates.gtk4]\ninput_path = ' + json.dumps(str(template.resolve()))
                              + '\noutput_path = "~/.config/gtk-4.0/gtk.css"\n')
            environment = dict(os.environ, HOME=str(home), XDG_CONFIG_HOME=str(home / ".config"))
            with patch.dict(os.environ, environment, clear=True), \
                    patch.object(module, "apply", side_effect=lambda name, themes, wallpaper=False: {"name": name}), \
                    patch.object(module.shutil, "which", return_value=None):
                result = module.apply_wallpaper(str(image))
            self.assertTrue(result["name"].startswith("wallpaper-"))
            self.assertFalse(output.is_symlink())
            self.assertIn("@define-color", output.read_text())
            self.assertEqual(target.read_text(), "system theme must stay unchanged\n")
            backups = list(output.parent.glob("gtk.css.backup.*"))
            self.assertEqual(len(backups), 1)
            self.assertTrue(backups[0].is_symlink())
            self.assertEqual(os.readlink(backups[0]), str(target))

    def test_matugen_render_failure_restores_output_symlink(self):
        with tempfile.TemporaryDirectory() as temporary, patch.dict(os.environ, {"HOME": temporary}):
            home = Path(temporary)
            image = home / "wallpaper.png"
            image.touch()
            config = home / ".config/matugen/config.toml"
            config.parent.mkdir(parents=True)
            output = home / "gtk.css"
            output.symlink_to(home / "missing")
            config.write_text('[templates.gtk]\noutput_path = ' + json.dumps(str(output)) + '\n')
            preview = {"name": "wallpaper-123456abcdef", "wallpaper": str(image)}
            failure = subprocess.CalledProcessError(1, "matugen", stderr="render failed")
            with patch.object(module, "matugen_palette", return_value={}), \
                    patch.object(module, "generate_missing", return_value={"failures": [], "previews": [preview]}), \
                    patch.object(module, "apply", return_value={"name": preview["name"]}), \
                    patch.object(module.subprocess, "run", side_effect=failure):
                with self.assertRaisesRegex(ValueError, "Aether theme applied.*render failed"):
                    module.apply_wallpaper(str(image))
            self.assertTrue(output.is_symlink())
            self.assertEqual(os.readlink(output), str(home / "missing"))
            self.assertFalse(list(home.glob("gtk.css.backup.*")))

    @unittest.skipUnless(shutil.which("matugen"), "real matugen is required")
    def test_matugen_templates_match_generated_palette(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            image = ROOT_SERVICE.parents[1] / "themes/qs-preset-forest/backgrounds/wallpaper.jpg"
            template = root / "theme"
            template.mkdir()
            (template / "colors.toml").write_text('background = "#111111"\nforeground = "#eeeeee"\n')
            output = root / "kitty.conf"
            config = root / "matugen.toml"
            kitty_template = ROOT_SERVICE.parents[2] / "matugen/templates/kitty.conf"
            config.write_text('[config]\n[templates.kitty]\ninput_path = ' + json.dumps(str(kitty_template.resolve()))
                              + '\noutput_path = ' + json.dumps(str(output)) + '\n')
            for name, template_name in (("gtk3", "gtk.css"), ("gtk4", "gtk.css"), ("hyprland", "hyprland.lua")):
                with config.open("a") as configuration:
                    configuration.write('[templates.' + name + ']\ninput_path = '
                                        + json.dumps(str((kitty_template.parent / template_name).resolve()))
                                        + '\noutput_path = ' + json.dumps(str(root / name)) + '\n')
            environment = dict(os.environ, HOME=temporary, XDG_CONFIG_HOME=str(root / ".config"))
            with patch.dict(os.environ, environment, clear=True):
                generated = module.generate(image, template, root / "themes", "dark")
            subprocess.run(["matugen", "image", "--config", str(config), "--source-color-index", "0",
                            "--mode", "dark", str(image)], env=environment, capture_output=True, text=True, check=True)
            kitty = dict(line.split(None, 1) for line in output.read_text().splitlines() if line and not line.startswith("#"))
            self.assertEqual(kitty["background"], generated["colors"][0])
            self.assertEqual([kitty["color%d" % index] for index in range(16)], generated["colors"])
            gtk = (root / "gtk3").read_text()
            self.assertEqual(gtk, (root / "gtk4").read_text())
            self.assertIn('@define-color window_bg_color ' + generated["colors"][0] + ';', gtk)
            self.assertIn('@define-color accent_color ' + generated["colors"][4] + ';', gtk)
            hyprland = (root / "hyprland").read_text()
            self.assertIn('primary = "rgba(' + generated["colors"][4][1:] + 'ff)"', hyprland)
            self.assertNotIn('{{', gtk + hyprland)

    def test_wallpaper_apply_generates_and_applies_one_theme(self):
        with tempfile.TemporaryDirectory() as temporary:
            home = Path(temporary)
            image = home / "wallpaper.png"
            image.touch()
            template = home / ".config/aether/theme"
            themes = home / ".config/quickshell/themes"
            config = home / ".config/matugen/config.toml"
            config.parent.mkdir(parents=True)
            config.touch()
            preview = {"name": "wallpaper-123456abcdef", "wallpaper": str(image)}
            applied = {"name": preview["name"], "colors": {"background": "#123456"}}
            palette = {"00": "#123456"}
            with patch.dict(os.environ, {"HOME": temporary}), \
                    patch.object(module, "matugen_palette", return_value=palette), \
                    patch.object(module, "generate_missing", return_value={"failures": [], "previews": [preview]}) as generate, \
                    patch.object(module, "apply", return_value=applied) as apply, \
                    patch.object(module.shutil, "which", return_value="/usr/bin/pkill"), \
                    patch.object(module.subprocess, "run") as render:
                render.return_value.returncode = 0
                result = module.apply_wallpaper(str(image))
            self.assertEqual(generate.call_args.args[1:], (template, themes, "dark", palette))
            apply.assert_called_once_with(preview["name"], themes, wallpaper=True)
            self.assertEqual(render.call_args_list[0].args[0][-1], str(image))
            self.assertEqual(render.call_args_list[1].args[0],
                             ["/usr/bin/pkill", "-USR1", "-u", str(os.getuid()), "-x", "kitty"])
            self.assertEqual((themes.parent / "theme.name").read_text().strip(), preview["name"])
            self.assertEqual(result, applied)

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
                module.prepare_available_presets(template, root / "missing.png", [], themes)
                run.assert_not_called()
            theme = themes / "qs-preset-tide"
            image = theme / "backgrounds/wallpaper.png"
            with patch.object(module.shutil, "which", return_value="/usr/bin/awww"), patch.object(module, "aether_executable", return_value="/usr/bin/aether"), patch.object(module.subprocess, "run") as run:
                run.return_value.stdout = "Theme applied successfully\n"
                module.apply_directory(theme, str(image))
                self.assertEqual(run.call_args_list[0].args[0], ["/usr/bin/aether", "--import-colors-toml", str(theme / "colors.toml"), "--wallpaper", str(image)])
                self.assertEqual(run.call_args_list[1].args[0], ["/usr/bin/awww", "img", str(image)])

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
                with self.assertRaisesRegex(ValueError, "Aether"):
                    module.apply(theme.name, root)
                run.assert_not_called()

    def test_apply_invokes_existing_tool_only_on_request(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            theme = root / "wallpaper-123456abcdef"
            theme.mkdir()
            (theme / "quickshell-preview.json").write_text('{}')
            (theme / "colors.toml").write_text('background = "#111111"\n')
            with patch.object(module, "aether_executable", return_value="/usr/bin/aether"), patch.object(module.subprocess, "run") as run:
                run.return_value.stdout = "Theme applied successfully\n"
                module.apply(theme.name, root)
                self.assertEqual(run.call_args.args[0], ["/usr/bin/aether", "--import-colors-toml", str(theme / "colors.toml")])

    def test_apply_only_changes_wallpaper_when_explicitly_requested(self):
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
                result = module.apply(theme.name, root)
                run.assert_called_once_with(["/usr/bin/aether", "--import-colors-toml", str(theme / "colors.toml")], check=True, capture_output=True, text=True)
            self.assertEqual(result["colors"]["background"], "#112233")
            with patch.object(module.shutil, "which", return_value="/usr/bin/awww"), patch.object(module, "aether_executable", return_value="/usr/bin/aether"), patch.object(module.subprocess, "run") as run:
                run.return_value.stdout = "Theme applied successfully\n"
                result = module.apply(theme.name, root, wallpaper=True)
            self.assertEqual(run.call_args_list[0].args[0], ["/usr/bin/aether", "--import-colors-toml", str(theme / "colors.toml"), "--wallpaper", str(wallpaper)])
            self.assertEqual(run.call_args_list[1].args[0], ["/usr/bin/awww", "img", str(wallpaper)])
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
            with patch.object(module.shutil, "which", return_value="/usr/bin/awww"), patch.object(module, "aether_executable", return_value="/usr/bin/aether"), patch.object(module.subprocess, "run") as run:
                run.return_value.stdout = "Theme applied successfully\n"
                module.apply_directory(root, str(preview))
            self.assertEqual(run.call_args_list[0].args[0][-2:], ["--wallpaper", str(wallpaper)])
            self.assertEqual(run.call_args_list[1].args[0], ["/usr/bin/awww", "img", str(wallpaper)])

    def test_wallpaper_backend_errors_are_reported(self):
        with tempfile.TemporaryDirectory() as temporary:
            theme = Path(temporary)
            (theme / "backgrounds").mkdir()
            image = theme / "backgrounds/wallpaper.png"
            image.touch()
            (theme / "colors.toml").write_text('background = "#112233"\n')
            with patch.object(module, "aether_executable", return_value="/usr/bin/aether"), \
                    patch.object(module.shutil, "which", return_value=None), \
                    patch.object(module.subprocess, "run") as run:
                with self.assertRaisesRegex(ValueError, "awww is not installed"):
                    module.apply_directory(theme, str(image))
                run.assert_not_called()
            failure = subprocess.CalledProcessError(1, "awww", stderr="daemon unavailable")
            with patch.object(module, "aether_executable", return_value="/usr/bin/aether"), \
                    patch.object(module.shutil, "which", return_value="/usr/bin/awww"), \
                    patch.object(module.subprocess, "run") as run:
                run.side_effect = [subprocess.CompletedProcess([], 0, stdout="Theme applied successfully"), failure]
                with self.assertRaisesRegex(ValueError, "Aether theme applied.*daemon unavailable"):
                    module.apply_directory(theme, str(image))

    def test_aether_discovery_uses_desktop_entry(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            desktop = root / "applications/aether.desktop"
            desktop.parent.mkdir()
            desktop.write_text('[Desktop Entry]\nExec="/example/aether" %u\n')
            with patch.dict(os.environ, {"XDG_DATA_HOME": str(root), "XDG_DATA_DIRS": str(root / "empty")}), patch.object(module.shutil, "which", side_effect=lambda name: name if name == "/example/aether" else None):
                self.assertEqual(module.aether_executable(), "/example/aether")

    def test_picker_cli_applies_aether_theme_without_wallpaper(self):
        with tempfile.TemporaryDirectory() as temporary:
            home = Path(temporary)
            theme = home / ".config/aether/themes/example theme"
            (theme / "backgrounds").mkdir(parents=True)
            wallpaper = theme / "backgrounds/wall paper.jpg"
            wallpaper.touch()
            (theme / "colors.toml").write_text('background = "#112233"\nforeground = "#eeeeee"\n')
            executable = home / "aether"
            executable.write_text('#!/bin/sh\nprintf "%s\\n" "$@" > "$AETHER_TEST_ARGS"\nprintf "Theme applied successfully\\n"\n')
            executable.chmod(0o755)
            awww = home / "awww"
            awww.write_text('#!/bin/sh\nprintf "%s\\n" "$@" > "$AWWW_TEST_ARGS"\n')
            awww.chmod(0o755)
            matugen = home / "matugen"
            matugen.write_text('#!/bin/sh\nexit 0\n')
            matugen.chmod(0o755)
            config = home / ".config/matugen/config.toml"
            config.parent.mkdir(parents=True)
            config.write_text('[config]\n[templates]\n')
            desktop = home / ".local/share/applications/aether.desktop"
            desktop.parent.mkdir(parents=True)
            desktop.write_text('[Desktop Entry]\nExec="' + str(executable) + '" %u\n')
            arguments = home / "arguments"
            environment = dict(os.environ, HOME=temporary, PATH=temporary,
                               XDG_DATA_HOME=str(home / ".local/share"), XDG_DATA_DIRS=str(home / "empty"),
                               AETHER_TEST_ARGS=str(arguments), AWWW_TEST_ARGS=str(home / "awww-arguments"))
            result = subprocess.run([sys.executable, str(ROOT_SERVICE), "apply-picker", str(theme),
                                     str(wallpaper)], env=environment,
                                    capture_output=True, text=True, check=True)
            self.assertEqual(json.loads(result.stdout)["colors"]["background"], "#112233")
            self.assertEqual(arguments.read_text().splitlines(),
                             ["--import-colors-toml", str(theme / "colors.toml")])
            self.assertFalse((home / "awww-arguments").exists())

    def test_picker_applies_selected_colors_to_system_outputs(self):
        with tempfile.TemporaryDirectory() as temporary, patch.dict(os.environ, {"HOME": temporary}):
            theme = Path(temporary) / "theme"
            theme.mkdir()
            (theme / "colors.toml").write_text('background = "#112233"\nforeground = "#eeeeee"\n')
            with patch.object(module, "aether_executable", return_value="/usr/bin/aether"), \
                    patch.object(module.subprocess, "run") as run, \
                    patch.object(module, "apply_system_colors") as apply_system:
                run.return_value.stdout = "Theme applied successfully\n"
                with patch.object(sys, "argv", [str(ROOT_SERVICE), "apply-picker", str(theme), ""]):
                    self.assertEqual(module.main(), 0)
            apply_system.assert_called_once_with({"background": "#112233", "foreground": "#eeeeee"})

    @unittest.skipUnless(shutil.which("matugen"), "real matugen is required")
    def test_selected_colors_render_to_system_templates(self):
        with tempfile.TemporaryDirectory() as temporary, patch.dict(os.environ, {"HOME": temporary}):
            home = Path(temporary)
            config = home / ".config/matugen/config.toml"
            config.parent.mkdir(parents=True)
            templates = ROOT_SERVICE.parents[2] / "matugen/templates"
            config.write_text('[config]\n' + ''.join(
                '[templates.%s]\ninput_path = %s\noutput_path = %s\n' %
                (name, json.dumps(str(templates / template)), json.dumps(str(home / name)))
                for name, template in (("kitty", "kitty.conf"), ("gtk", "gtk.css"), ("hyprland", "hyprland.lua"))))
            module.apply_system_colors({"background": "#112233", "foreground": "#eeeeee",
                                        "color1": "#aa0000", "color4": "#123456"})
            self.assertIn("background #112233", (home / "kitty").read_text())
            self.assertIn("color1 #aa0000", (home / "kitty").read_text())
            self.assertIn("@define-color accent_color #123456;", (home / "gtk").read_text())
            self.assertIn('primary = "rgba(123456ff)"', (home / "hyprland").read_text())

    def test_selected_colors_restore_links_when_render_fails(self):
        with tempfile.TemporaryDirectory() as temporary, patch.dict(os.environ, {"HOME": temporary}):
            home = Path(temporary)
            config = home / ".config/matugen/config.toml"
            config.parent.mkdir(parents=True)
            output = home / "gtk.css"
            output.symlink_to(home / "missing")
            config.write_text('[templates.gtk]\noutput_path = ' + json.dumps(str(output)) + '\n')
            with patch.object(module.subprocess, "run", side_effect=subprocess.CalledProcessError(1, "matugen")):
                with self.assertRaises(subprocess.CalledProcessError):
                    module.apply_system_colors({"background": "#112233", "foreground": "#eeeeee"})
            self.assertTrue(output.is_symlink())
            self.assertFalse(list(home.glob("gtk.css.backup.*")))

    def test_selected_colors_require_background_before_rendering(self):
        with tempfile.TemporaryDirectory() as temporary, patch.dict(os.environ, {"HOME": temporary}):
            config = Path(temporary) / ".config/matugen/config.toml"
            config.parent.mkdir(parents=True)
            config.touch()
            with patch.object(module.subprocess, "run") as run:
                with self.assertRaisesRegex(ValueError, "valid background"):
                    module.apply_system_colors({"foreground": "#eeeeee"})
                run.assert_not_called()

    def test_picker_reports_system_output_failure(self):
        with patch.object(module, "apply_directory", return_value={"colors": {}}), \
                patch.object(module, "apply_system_colors", side_effect=ValueError("render failed")), \
                patch.object(sys, "argv", [str(ROOT_SERVICE), "apply-picker", "theme", ""]), \
                patch("sys.stderr", new_callable=io.StringIO) as error:
            self.assertEqual(module.main(), 1)
            self.assertIn("Aether theme applied, but Matugen system outputs failed: render failed", error.getvalue())

    def test_missing_template_does_not_create_themes(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            (root / "wall.png").touch()
            with self.assertRaises((ValueError, OSError)):
                module.generate(root / "wall.png", root / "missing", root / "themes", "dark")
            self.assertFalse((root / "themes").exists())


if __name__ == "__main__":
    unittest.main()