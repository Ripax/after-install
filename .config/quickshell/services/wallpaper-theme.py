#!/usr/bin/env python3
import argparse
import configparser
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import shlex
import shutil
import stat
import subprocess
import sys
import tempfile
import tomllib
import uuid


COLOR = re.compile(r"#[0-9a-fA-F]{6}(?![0-9a-fA-F])")
HYPR_HEX = re.compile(r"\b(rgb|rgba)\(([0-9a-fA-F]{6})([0-9a-fA-F]{2})?\)")
HYPR_DECIMAL = re.compile(r"\b(rgba?)\(\s*(\d{1,3})\s*,\s*(\d{1,3})\s*,\s*(\d{1,3})(\s*,\s*[^)]+)?\)")
SLOTS = {
    "background": "00", "bg": "00", "dark_bg": "00", "darker_bg": "00",
    "lighter_bg": "01", "selection": "02", "muted": "03", "dark_fg": "04",
    "foreground": "05", "fg": "05", "light_fg": "06", "bright_fg": "07",
    "cursor": "05", "selection_foreground": "00", "selection_background": "02",
    "accent": "0d", "red": "08", "orange": "09", "yellow": "0a",
    "green": "0b", "cyan": "0c", "blue": "0d", "magenta": "0e", "brown": "0f",
    "bright_red": "08", "bright_green": "0b", "bright_yellow": "0a",
    "bright_blue": "0d", "bright_magenta": "0e", "bright_cyan": "0c",
}
ANSI = ["00", "08", "0b", "0a", "0d", "0e", "0c", "05",
        "03", "08", "0b", "0a", "0d", "0e", "0c", "07"]
SLOTS.update({"color%d" % index: value for index, value in enumerate(ANSI)})
REQUIRED_COLORS = ["background", "foreground", "accent", *["color%d" % index for index in range(16)]]
IMAGE_EXTENSIONS = {".jpg", ".jpeg", ".png", ".webp", ".bmp", ".gif"}
PRESETS = {
    "qs-preset-ember": ["#241b20", "#352830", "#50404a", "#88737c", "#b9a5a9", "#f1ded6", "#f8e9de", "#fff4e8", "#ec8077", "#e69b68", "#e2bf79", "#a9b980", "#79b9aa", "#85aeca", "#bf96bc", "#ba8b73"],
    "qs-preset-forest": ["#17241e", "#25362d", "#3b5143", "#718a77", "#a7bba8", "#dce9d9", "#e8f2e3", "#f3f8e9", "#dd8580", "#dba77d", "#d9c783", "#9bc58b", "#7fc4af", "#85b9cf", "#b8a5d2", "#b99b80"],
    "qs-preset-tide": ["#16242e", "#223744", "#385260", "#718c98", "#a6bdc5", "#dbe9eb", "#e8f3f2", "#f3f9f5", "#e78d87", "#dda178", "#d9c37f", "#9cc29a", "#78c4bf", "#82b9e0", "#b9a2d4", "#ba9985"],
}


def file_hash(path):
    digest = hashlib.sha256()
    with Path(path).open("rb") as source:
        for chunk in iter(lambda: source.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def matugen_palette(wallpaper, mode, config):
    result = subprocess.run(
        ["matugen", "image", "--config", str(config), "--dry-run", "--json", "hex",
         "--source-color-index", "0", "--mode", mode, str(wallpaper)],
        check=True, capture_output=True, text=True,
    )
    data = json.loads(result.stdout)
    return {key: data["base16"]["base" + key][mode]["color"]
            for key in ["%02x" % number for number in range(16)]}


def generate(wallpaper, template, themes, mode, palette=None, name=None):
    wallpaper = Path(wallpaper).expanduser().resolve(strict=True)
    template = Path(template).expanduser().resolve(strict=True)
    themes = Path(themes).expanduser()
    if not wallpaper.is_file():
        raise ValueError("Wallpaper is not a file")
    colors_file = template / "colors.toml"
    if not colors_file.is_file():
        raise ValueError("Current theme has no colors.toml to use as a template")
    old_colors = tomllib.loads(colors_file.read_text(encoding="utf-8"))
    if palette is None:
        with tempfile.TemporaryDirectory(prefix="qs-matugen-") as temporary:
            config = Path(temporary) / "config.toml"
            config.write_text("[config]\n[templates]\n", encoding="utf-8")
            palette = matugen_palette(wallpaper, mode, config)
    if any(not isinstance(value, str) or not re.fullmatch(r"#[0-9a-fA-F]{6}", value)
           for value in palette.values()):
        raise ValueError("matugen returned an invalid palette")
    replacements = {}
    for key, slot in SLOTS.items():
        old = old_colors.get(key)
        if isinstance(old, str) and re.fullmatch(r"#[0-9a-fA-F]{6}", old):
            replacements.setdefault(old.lower(), palette[slot])
    if not replacements:
        raise ValueError("Current theme has no supported colors in colors.toml")
    themes.mkdir(parents=True, exist_ok=True)
    staging = Path(tempfile.mkdtemp(prefix=".qs-theme-", dir=themes))
    preset = name is not None
    name = name or "wallpaper-" + uuid.uuid4().hex[:12]
    try:
        shutil.copytree(template, staging, dirs_exist_ok=True,
                        ignore=shutil.ignore_patterns(".git", "backgrounds", *(["preview.png", "preview.jpg", "preview.jpeg"] if preset else [])))
        for path in staging.rglob("*"):
            if not path.is_file() or path.suffix.lower() not in {".toml", ".conf", ".theme", ".json", ".css"}:
                continue
            try:
                original = path.read_text(encoding="utf-8")
            except UnicodeError:
                continue
            updated = COLOR.sub(lambda match: replacements.get(match.group().lower(), match.group()), original)
            if path.name in {"hyprland.conf", "hyprlock.conf"}:
                def replace_hypr_hex(match):
                    color = replacements.get("#" + match.group(2).lower())
                    return match.group(0) if color is None else match.group(1) + "(" + color[1:] + (match.group(3) or "") + ")"

                def replace_hypr_decimal(match):
                    values = [int(match.group(index)) for index in range(2, 5)]
                    if any(value > 255 for value in values):
                        return match.group(0)
                    color = replacements.get("#%02x%02x%02x" % tuple(values))
                    if color is None:
                        return match.group(0)
                    channels = [str(int(color[index:index + 2], 16)) for index in (1, 3, 5)]
                    return match.group(1) + "(" + ", ".join(channels) + (match.group(5) or "") + ")"

                updated = HYPR_HEX.sub(replace_hypr_hex, updated)
                updated = HYPR_DECIMAL.sub(replace_hypr_decimal, updated)
            if path.name == "colors.toml":
                for key, slot in SLOTS.items():
                    updated = re.sub(r'(?m)^(\s*' + re.escape(key) + r'\s*=\s*")[^"\n]*(")',
                                     lambda match: match.group(1) + palette[slot] + match.group(2), updated)
                updated = re.sub(r'(?m)^(\s*mode\s*=\s*")[^"\n]*(")',
                                 lambda match: match.group(1) + mode + match.group(2), updated)
                missing = [key for key in REQUIRED_COLORS if key not in old_colors]
                updated = "".join('%s = "%s"\n' % (key, palette[SLOTS[key]]) for key in missing) + updated
            if updated != original:
                path.write_text(updated, encoding="utf-8")
        backgrounds = staging / "backgrounds"
        backgrounds.mkdir()
        image = backgrounds / ("wallpaper" + wallpaper.suffix.lower())
        shutil.copy2(wallpaper, image)
        manifest = {"name": name, "mode": mode, "colors": [palette[slot] for slot in ANSI],
                "wallpaper_sha256": file_hash(image),
                    "wallpaper": str(themes / name / "backgrounds" / image.name)}
        (staging / "quickshell-preview.json").write_text(json.dumps(manifest), encoding="utf-8")
        if preset:
            destination = themes / name
            destination.mkdir()
            try:
                shutil.copytree(staging, destination, dirs_exist_ok=True)
            except BaseException:
                shutil.rmtree(destination)
                raise
        else:
            os.rename(staging, themes / name)
        return manifest
    finally:
        if staging.exists():
            shutil.rmtree(staging)


def prepare_presets(template, wallpaper, themes):
    themes = Path(themes).expanduser()
    themes.mkdir(parents=True, exist_ok=True)
    with (themes / ".quickshell-generation.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        for name, colors in PRESETS.items():
            if (themes / name).exists() or (themes / name).is_symlink():
                continue
            palette = {"%02x" % index: color for index, color in enumerate(colors)}
            try:
                generate(wallpaper, template, themes, "dark", palette, name)
            except FileExistsError:
                continue


def prepare_available_presets(template, current, roots, themes):
    themes = Path(themes).expanduser()
    if all((themes / name).exists() or (themes / name).is_symlink() for name in PRESETS):
        return
    template = Path(template).expanduser()
    current = Path(current).expanduser()
    if current.is_file():
        wallpaper = current.resolve()
    else:
        wallpaper = next(discover_wallpapers([*roots, template / "backgrounds"]), None)
    if wallpaper is None:
        raise ValueError("No local wallpaper is available for built-in presets")
    prepare_presets(template, wallpaper, themes)


def list_previews(themes):
    previews = []
    for manifest in sorted(Path(themes).expanduser().glob("wallpaper-*/quickshell-preview.json"), reverse=True):
        try:
            data = json.loads(manifest.read_text(encoding="utf-8"))
            if data.get("name") == manifest.parent.name and isinstance(data.get("colors"), list):
                previews.append(data)
        except (OSError, ValueError, AttributeError):
            continue
    return previews


def existing_wallpapers(themes):
    existing = {}
    root = Path(themes).expanduser().resolve()
    for data in list_previews(root):
        try:
            name = data["name"]
            if not re.fullmatch(r"wallpaper-[0-9a-f]{12}", name) or data.get("mode") not in {"dark", "light"}:
                continue
            directory = (root / name).resolve(strict=True)
            image = Path(data["wallpaper"]).resolve(strict=True)
            if directory.parent != root or image.parent != directory / "backgrounds" or not image.is_file():
                continue
            colors = data["colors"]
            if len(colors) != 16 or any(not isinstance(color, str) or not re.fullmatch(r"#[0-9a-fA-F]{6}", color) for color in colors):
                continue
            palette = tomllib.loads((directory / "colors.toml").read_text(encoding="utf-8"))
            if not any(isinstance(palette.get(key), str) and re.fullmatch(r"#[0-9a-fA-F]{6}", palette[key]) for key in SLOTS):
                continue
            digest = file_hash(image)
            if "wallpaper_sha256" in data and data["wallpaper_sha256"] != digest:
                continue
            existing[(data["mode"], digest)] = data
        except (OSError, ValueError, KeyError, TypeError):
            continue
    return existing


def discover_wallpapers(roots):
    seen = set()
    for root in roots:
        path = Path(root).expanduser()
        if not path.is_dir():
            continue
        for image in sorted(path.iterdir()):
            if image.suffix.lower() not in IMAGE_EXTENSIONS or not image.is_file():
                continue
            resolved = image.resolve(strict=True)
            if resolved not in seen:
                seen.add(resolved)
                yield image


def generate_missing(wallpapers, template, themes, mode, palette=None):
    themes = Path(themes).expanduser()
    themes.mkdir(parents=True, exist_ok=True)
    generated = 0
    skipped = 0
    failures = []
    previews = []
    with (themes / ".quickshell-generation.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        existing = existing_wallpapers(themes)
        for wallpaper in wallpapers:
            try:
                with tempfile.TemporaryDirectory(prefix="qs-wallpaper-") as temporary:
                    snapshot = Path(temporary) / ("wallpaper" + Path(wallpaper).suffix.lower())
                    shutil.copyfile(wallpaper, snapshot)
                    key = (mode, file_hash(snapshot))
                    cached_colors = {}
                    if key in existing and palette is not None:
                        cached_colors = tomllib.loads((themes / existing[key]["name"] / "colors.toml").read_text(encoding="utf-8"))
                    matches = palette is None or (all(name in cached_colors for name in REQUIRED_COLORS)
                        and all(isinstance(cached_colors[name], str) and cached_colors[name].lower() == palette[slot].lower()
                                for name, slot in SLOTS.items() if name in cached_colors))
                    if key in existing and matches:
                        skipped += 1
                        previews.append(existing[key])
                        continue
                    existing[key] = generate(snapshot, template, themes, mode, palette)
                    previews.append(existing[key])
                    generated += 1
            except (OSError, ValueError, KeyError, shutil.Error, subprocess.CalledProcessError) as error:
                detail = error.stderr.strip() if isinstance(error, subprocess.CalledProcessError) and error.stderr else str(error)
                failures.append("%s: %s" % (wallpaper, detail))
    return {"generated": generated, "skipped": skipped, "failures": failures, "previews": previews}


def aether_executable():
    executable = shutil.which("aether")
    if executable:
        return executable
    data_home = Path(os.environ.get("XDG_DATA_HOME") or Path.home() / ".local/share")
    data_dirs = os.environ.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share"
    for data_dir in [data_home, *(Path(path) for path in data_dirs.split(os.pathsep) if path)]:
        desktop = data_dir / "applications/aether.desktop"
        try:
            parser = configparser.ConfigParser(interpolation=None)
            parser.read(desktop, encoding="utf-8")
            command = shlex.split(parser["Desktop Entry"]["Exec"])
            if command:
                executable = shutil.which(command[0])
                if executable:
                    return executable
        except (OSError, KeyError, ValueError, configparser.Error):
            continue
    return None


def matugen_output_links(config):
    settings = tomllib.loads(config.read_text(encoding="utf-8"))
    templates = settings.get("templates", {})
    if not isinstance(templates, dict):
        raise ValueError("Invalid Matugen templates configuration")
    links = []
    seen = set()
    home = Path.home().resolve()
    for template in templates.values():
        if not isinstance(template, dict) or not isinstance(template.get("output_path"), str):
            raise ValueError("Invalid Matugen template output_path")
        output_path = template["output_path"]
        if (not output_path or "$" in output_path or ".." in Path(output_path).parts
            or (output_path.startswith("~") and not output_path.startswith("~/"))):
            raise ValueError("Unsupported Matugen template output_path: " + output_path)
        output = Path(os.path.abspath(os.path.expanduser(output_path)))
        if output in seen:
            continue
        seen.add(output)
        if output.is_relative_to(home) and not output.parent.resolve().is_relative_to(home):
            raise ValueError("Matugen output parent resolves outside home: " + str(output))
        if output.is_symlink():
            trusted = False
            for relative in (Path(".config/kitty/htmldigger.conf"), Path(".config/hypr/colors.lua")):
                if output != home / relative:
                    continue
                try:
                    target = output.resolve(strict=True)
                except (OSError, RuntimeError):
                    break
                if not target.is_relative_to(home):
                    break
                for root in target.parents:
                    if target == root / relative and (root / ".git").exists():
                        try:
                            info = target.stat()
                            trusted = (stat.S_ISREG(info.st_mode) and info.st_uid == os.getuid()
                                       and info.st_nlink == 1 and os.access(target, os.W_OK))
                        except OSError:
                            pass
                        break
            if not trusted:
                links.append(output)
        elif output.exists():
            info = output.stat()
            if not stat.S_ISREG(info.st_mode) or info.st_uid != os.getuid() or info.st_nlink != 1 or not os.access(output, os.W_OK):
                raise ValueError("Matugen output is not a writable, user-owned regular file: " + str(output))
    return links


def detach_matugen_links(links):
    backups = []
    try:
        for output in links:
            backup = output.with_name(output.name + ".backup." + uuid.uuid4().hex)
            os.link(output, backup, follow_symlinks=False)
            try:
                original_info = output.lstat()
                backup_info = backup.lstat()
                if (not stat.S_ISLNK(backup_info.st_mode)
                        or (original_info.st_dev, original_info.st_ino) != (backup_info.st_dev, backup_info.st_ino)):
                    raise ValueError("Matugen output changed during preparation: " + str(output))
            except BaseException:
                backup.unlink()
                raise
            backups.append((output, backup))
            output.unlink()
            descriptor = os.open(output, os.O_CREAT | os.O_EXCL | os.O_WRONLY | os.O_NOFOLLOW, 0o600)
            os.close(descriptor)
    except BaseException:
        restore_matugen_links(backups)
        raise
    return backups


def restore_matugen_links(backups):
    for output, backup in reversed(backups):
        os.replace(backup, output)


def apply_system_colors(colors):
    config = Path.home() / ".config/matugen/config.toml"
    if not config.is_file():
        raise ValueError("Matugen system configuration is not installed: " + str(config))
    keys = [
        ("background", "bg", "color0"), ("lighter_bg", "background", "bg", "color0"),
        ("selection", "selection_background", "background", "bg", "color0"),
        ("muted", "color8", "foreground", "fg"), ("dark_fg", "foreground", "fg"),
        ("foreground", "fg", "color7"), ("light_fg", "foreground", "fg", "color7"),
        ("bright_fg", "color15", "foreground", "fg", "color7"),
        ("color1", "red"), ("orange", "color3", "yellow"), ("color3", "yellow"),
        ("color2", "green"), ("color6", "cyan"), ("color4", "blue", "accent"),
        ("color5", "magenta"), ("brown", "orange", "color3", "yellow"),
    ]
    foreground = next((colors[key] for key in ("foreground", "fg", "color7")
                       if isinstance(colors.get(key), str) and re.fullmatch(r"#[0-9a-fA-F]{6}", colors[key])), None)
    if foreground is None:
        raise ValueError("Theme has no valid foreground color")
    if not any(isinstance(colors.get(key), str) and re.fullmatch(r"#[0-9a-fA-F]{6}", colors[key])
               for key in ("background", "bg", "color0")):
        raise ValueError("Theme has no valid background color")
    palette = {}
    for index, alternatives in enumerate(keys):
        color = next((colors[key] for key in alternatives
                      if isinstance(colors.get(key), str) and re.fullmatch(r"#[0-9a-fA-F]{6}", colors[key])), foreground)
        palette["base%02x" % index] = {"default": {"hex": color, "hex_stripped": color[1:]}}
    lock_path = Path.home() / ".config/quickshell/.wallpaper-apply.lock"
    lock_path.parent.mkdir(parents=True, exist_ok=True)
    with lock_path.open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        with tempfile.TemporaryDirectory(prefix="qs-theme-apply-") as temporary:
            data = Path(temporary) / "palette.json"
            data.write_text(json.dumps({"base16": palette}), encoding="utf-8")
            backups = detach_matugen_links(matugen_output_links(config))
            try:
                subprocess.run(["matugen", "json", "--config", str(config), str(data)],
                               check=True, capture_output=True, text=True)
            except BaseException:
                restore_matugen_links(backups)
                raise


def apply_wallpaper(wallpaper):
    image = Path(wallpaper).expanduser().resolve(strict=True)
    if not image.is_file():
        raise ValueError("Wallpaper is not a file")
    template = Path.home() / ".config/aether/theme"
    themes = Path.home() / ".config/quickshell/themes"
    config = Path.home() / ".config/matugen/config.toml"
    if not config.is_file():
        raise ValueError("Matugen system configuration is not installed: " + str(config)
                         + "; deploy the Matugen config and templates to ~/.config/matugen")
    themes.parent.mkdir(parents=True, exist_ok=True)
    with (themes.parent / ".wallpaper-apply.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        matugen_output_links(config)
        with tempfile.TemporaryDirectory(prefix="qs-wallpaper-apply-") as temporary:
            snapshot = Path(temporary) / ("wallpaper" + image.suffix.lower())
            shutil.copyfile(image, snapshot)
            palette = matugen_palette(snapshot, "dark", config)
            generated = generate_missing([snapshot], template, themes, "dark", palette)
        if generated["failures"]:
            raise ValueError(generated["failures"][0])
        result = apply(generated["previews"][0]["name"], themes, wallpaper=True)
        try:
            backups = detach_matugen_links(matugen_output_links(config))
        except (OSError, ValueError) as error:
            raise ValueError("Aether theme applied, but Matugen output preparation failed: " + str(error)) from error
        try:
            subprocess.run(["matugen", "image", "--config", str(config), "--source-color-index", "0",
                            "--mode", "dark", generated["previews"][0]["wallpaper"]],
                           check=True, capture_output=True, text=True)
        except BaseException as error:
            restore_matugen_links(backups)
            if not isinstance(error, subprocess.CalledProcessError):
                raise
            raise ValueError("Aether theme applied, but Matugen system outputs failed: "
                             + (error.stderr.strip() if error.stderr else str(error))) from error
        pkill = shutil.which("pkill")
        if pkill:
            reload_result = subprocess.run([pkill, "-USR1", "-u", str(os.getuid()), "-x", "kitty"],
                                           check=False, capture_output=True, text=True)
            if reload_result.returncode not in (0, 1):
                raise ValueError("Aether and Matugen themes applied, but Kitty reload failed: "
                                 + (reload_result.stderr.strip() or "pkill exited with status %d" % reload_result.returncode))
        name_path = themes.parent / "theme.name"
        with tempfile.NamedTemporaryFile(mode="w", encoding="utf-8", dir=name_path.parent, delete=False) as output:
            temporary = Path(output.name)
            try:
                output.write(result["name"] + "\n")
                output.flush()
                os.replace(temporary, name_path)
            finally:
                temporary.unlink(missing_ok=True)
        return result


def apply_directory(directory, wallpaper=""):
    directory = Path(directory).expanduser().resolve(strict=True)
    colors_file = directory / "colors.toml"
    colors = tomllib.loads(colors_file.read_text(encoding="utf-8"))
    aether = aether_executable()
    if not aether:
        raise ValueError("Aether is not installed or executable")
    command = [aether, "--import-colors-toml", str(colors_file)]
    background_dir = directory / "backgrounds"
    selected = Path(wallpaper).resolve(strict=True) if wallpaper else None
    if selected and selected.parent != background_dir.resolve():
        selected = next((path for path in sorted(background_dir.glob("*"))
                         if path.is_file() and path.suffix.lower() in IMAGE_EXTENSIONS), None)
    awww = shutil.which("awww") if selected else None
    if selected and not awww:
        raise ValueError("awww is not installed or executable")
    if selected:
        command.extend(["--wallpaper", str(selected)])
    result = subprocess.run(command, check=True, capture_output=True, text=True)
    if "Theme applied successfully" not in result.stdout:
        raise ValueError("Aether did not confirm the theme was applied")
    if selected:
        try:
            subprocess.run([awww, "img", str(selected)], check=True, capture_output=True, text=True)
        except subprocess.CalledProcessError as error:
            raise ValueError("Aether theme applied, but awww wallpaper update failed: "
                             + (error.stderr.strip() if error.stderr else str(error))) from error
    return {"name": directory.name, "colors": colors}


def apply(name, themes, wallpaper=False):
    if not re.fullmatch(r"wallpaper-[0-9a-f]{12}", name):
        raise ValueError("Invalid generated theme name")
    if not (Path(themes).expanduser() / name / "quickshell-preview.json").is_file():
        raise ValueError("Generated theme is no longer available")
    directory = Path(themes).expanduser() / name
    manifest = json.loads((directory / "quickshell-preview.json").read_text(encoding="utf-8"))
    return apply_directory(directory, manifest.get("wallpaper", "") if wallpaper else "")


def main():
    parser = argparse.ArgumentParser()
    commands = parser.add_subparsers(dest="action", required=True)
    generate_parser = commands.add_parser("generate")
    generate_parser.add_argument("wallpaper")
    generate_parser.add_argument("template")
    generate_parser.add_argument("themes")
    generate_parser.add_argument("--mode", choices=["dark", "light"], default="dark")
    generate_parser.add_argument("--fallback-template", default="")
    batch_parser = commands.add_parser("generate-missing")
    batch_parser.add_argument("template")
    batch_parser.add_argument("themes")
    batch_parser.add_argument("roots", nargs="*")
    batch_parser.add_argument("--mode", choices=["dark", "light"], default="dark")
    batch_parser.add_argument("--fallback-template", default="")
    list_parser = commands.add_parser("list")
    list_parser.add_argument("themes")
    presets_parser = commands.add_parser("prepare-presets")
    presets_parser.add_argument("template")
    presets_parser.add_argument("themes")
    presets_parser.add_argument("current")
    presets_parser.add_argument("roots", nargs="*")
    apply_parser = commands.add_parser("apply")
    apply_parser.add_argument("name")
    apply_parser.add_argument("themes")
    picker_parser = commands.add_parser("apply-picker")
    picker_parser.add_argument("directory")
    picker_parser.add_argument("wallpaper")
    wallpaper_parser = commands.add_parser("apply-wallpaper")
    wallpaper_parser.add_argument("wallpaper")
    arguments = parser.parse_args()
    try:
        if arguments.action in {"generate", "generate-missing"}:
            template = arguments.template
            if not (Path(template).expanduser() / "colors.toml").is_file() and arguments.fallback_template:
                template = arguments.fallback_template
            if arguments.action == "generate":
                result = generate_missing([arguments.wallpaper], template, arguments.themes, arguments.mode)
                if result["failures"]:
                    raise ValueError(result["failures"][0])
                print(json.dumps(result["previews"][0]))
            else:
                result = generate_missing(discover_wallpapers(arguments.roots), template, arguments.themes, arguments.mode)
                del result["previews"]
                print(json.dumps(result))
                if result["failures"]:
                    return 1
        elif arguments.action == "list":
            print(json.dumps(list_previews(arguments.themes)))
        elif arguments.action == "prepare-presets":
            prepare_available_presets(arguments.template, arguments.current,
                                      arguments.roots, arguments.themes)
        elif arguments.action == "apply":
            print(json.dumps(apply(arguments.name, arguments.themes)))
        elif arguments.action == "apply-wallpaper":
            print(json.dumps(apply_wallpaper(arguments.wallpaper)))
        else:
            result = apply_directory(arguments.directory)
            try:
                apply_system_colors(result["colors"])
            except (OSError, ValueError, subprocess.CalledProcessError) as error:
                detail = error.stderr.strip() if isinstance(error, subprocess.CalledProcessError) and error.stderr else str(error)
                raise ValueError("Aether theme applied, but Matugen system outputs failed: " + detail) from error
            print(json.dumps(result))
    except (OSError, ValueError, KeyError, shutil.Error, subprocess.CalledProcessError) as error:
        detail = error.stderr.strip() if isinstance(error, subprocess.CalledProcessError) and error.stderr else str(error)
        print(detail, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())