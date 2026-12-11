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


def generate(wallpaper, template, themes, mode, palette=None, name=None):
    wallpaper = Path(wallpaper).expanduser().resolve(strict=True)
    template = Path(template).expanduser().resolve(strict=True)
    themes = Path(themes).expanduser()
    if not wallpaper.is_file():
        raise ValueError("Wallpaper is not a file")
    colors_file = template / "colors.toml"
    if not colors_file.is_file():
        raise ValueError("Current Omarchy theme has no colors.toml to use as a template")
    old_colors = tomllib.loads(colors_file.read_text(encoding="utf-8"))
    if palette is None:
        with tempfile.TemporaryDirectory(prefix="qs-matugen-") as temporary:
            config = Path(temporary) / "config.toml"
            config.write_text("[config]\n[templates]\n", encoding="utf-8")
            result = subprocess.run(
                ["matugen", "image", "--config", str(config), "--dry-run", "--json", "hex",
                 "--source-color-index", "0", "--mode", mode, str(wallpaper)],
                check=True, capture_output=True, text=True,
            )
        data = json.loads(result.stdout)
        palette = {key: data["base16"]["base" + key][mode]["color"]
                   for key in ["%02x" % number for number in range(16)]}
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
                if preset:
                    missing = [key for key in ["background", "foreground", *["color%d" % index for index in range(1, 7)]]
                               if key not in old_colors]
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


def prepare_available_presets(template, fallback, current, roots, themes):
    themes = Path(themes).expanduser()
    if all((themes / name).exists() or (themes / name).is_symlink() for name in PRESETS):
        return
    template = Path(template).expanduser()
    if not (template / "colors.toml").is_file():
        template = Path(fallback).expanduser()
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


def generate_missing(wallpapers, template, themes, mode):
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
                    if key in existing:
                        skipped += 1
                        previews.append(existing[key])
                        continue
                    existing[key] = generate(snapshot, template, themes, mode)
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


def apply_wallpaper(wallpaper, install_root):
    image = Path(wallpaper).expanduser().resolve(strict=True)
    if not image.is_file():
        raise ValueError("Wallpaper is not a file")
    executable = shutil.which("omarchy-theme-bg-set")
    if not executable:
        candidate = Path(install_root) / "bin" / "omarchy-theme-bg-set"
        if candidate.is_file() and os.access(candidate, os.X_OK):
            executable = str(candidate)
    if executable:
        environment = os.environ.copy()
        environment["OMARCHY_PATH"] = install_root
        environment["PATH"] = str(Path(install_root) / "bin") + os.pathsep + environment.get("PATH", "")
        subprocess.run([executable, str(image)], check=True, capture_output=True, text=True, env=environment)
    else:
        executable = shutil.which("awww")
        if not executable:
            raise ValueError("No supported wallpaper command found (omarchy-theme-bg-set or awww)")
        subprocess.run([executable, "img", str(image)], check=True, capture_output=True, text=True)


def apply_directory(directory, install_root, wallpaper=""):
    directory = Path(directory).expanduser().resolve(strict=True)
    colors_file = directory / "colors.toml"
    colors = tomllib.loads(colors_file.read_text(encoding="utf-8"))
    executable = shutil.which("omarchy-theme-set")
    if not executable:
        candidate = Path(install_root) / "bin" / "omarchy-theme-set"
        if candidate.is_file() and os.access(candidate, os.X_OK):
            executable = str(candidate)
    aether_root = (Path.home() / ".config/aether/themes").resolve()
    if directory.parent == aether_root or not executable:
        aether = aether_executable()
        if not aether:
            raise ValueError("Neither omarchy-theme-set nor Aether is installed or executable")
        command = [aether, "--import-colors-toml", str(colors_file)]
        background_dir = directory / "backgrounds"
        selected = Path(wallpaper).resolve(strict=True) if wallpaper else None
        if selected and selected.parent != background_dir.resolve():
            selected = next((path for path in sorted(background_dir.glob("*"))
                             if path.is_file() and path.suffix.lower() in {".jpg", ".jpeg", ".png", ".webp", ".bmp", ".gif"}), None)
        if selected:
            command.extend(["--wallpaper", str(selected)])
        result = subprocess.run(command, check=True, capture_output=True, text=True)
        if "Theme applied successfully" not in result.stdout:
            raise ValueError("Aether did not confirm the theme was applied")
    else:
        environment = os.environ.copy()
        environment["OMARCHY_PATH"] = install_root
        environment["PATH"] = str(Path(install_root) / "bin") + os.pathsep + environment.get("PATH", "")
        subprocess.run([executable, directory.name], check=True, capture_output=True, text=True, env=environment)
    return {"name": directory.name, "colors": colors}


def apply(name, themes, install_root):
    if not re.fullmatch(r"wallpaper-[0-9a-f]{12}", name):
        raise ValueError("Invalid generated theme name")
    if not (Path(themes).expanduser() / name / "quickshell-preview.json").is_file():
        raise ValueError("Generated theme is no longer available")
    directory = Path(themes).expanduser() / name
    manifest = json.loads((directory / "quickshell-preview.json").read_text(encoding="utf-8"))
    return apply_directory(directory, install_root, manifest.get("wallpaper", ""))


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
    presets_parser.add_argument("fallback")
    presets_parser.add_argument("themes")
    presets_parser.add_argument("current")
    presets_parser.add_argument("roots", nargs="*")
    apply_parser = commands.add_parser("apply")
    apply_parser.add_argument("name")
    apply_parser.add_argument("themes")
    apply_parser.add_argument("install_root")
    picker_parser = commands.add_parser("apply-picker")
    picker_parser.add_argument("directory")
    picker_parser.add_argument("install_root")
    picker_parser.add_argument("wallpaper")
    wallpaper_parser = commands.add_parser("apply-wallpaper")
    wallpaper_parser.add_argument("wallpaper")
    wallpaper_parser.add_argument("install_root")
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
            prepare_available_presets(arguments.template, arguments.fallback, arguments.current,
                                      arguments.roots, arguments.themes)
        elif arguments.action == "apply":
            print(json.dumps(apply(arguments.name, arguments.themes, arguments.install_root)))
        elif arguments.action == "apply-wallpaper":
            apply_wallpaper(arguments.wallpaper, arguments.install_root)
        else:
            print(json.dumps(apply_directory(arguments.directory, arguments.install_root, arguments.wallpaper)))
    except (OSError, ValueError, KeyError, shutil.Error, subprocess.CalledProcessError) as error:
        detail = error.stderr.strip() if isinstance(error, subprocess.CalledProcessError) and error.stderr else str(error)
        print(detail, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())