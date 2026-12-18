#!/usr/bin/env python3
import json
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path


DEFAULTS = {
    "gaps_in": 5, "gaps_out": 20, "border_size": 2, "rounding": 10,
    "active_opacity": 0.96, "inactive_opacity": 0.94, "fullscreen_opacity": 0.96,
    "blur": True, "blur_size": 3, "blur_passes": 1, "opacity_mode": "exclude", "blur_mode": "exclude",
    "opacity_classes": [], "blur_classes": [],
}
CLASS = re.compile(r"[A-Za-z0-9][A-Za-z0-9_.-]*(?:\*[A-Za-z0-9_.-]*)*\Z", re.ASCII)


def validate(value):
    if not isinstance(value, dict) or set(value) != set(DEFAULTS):
        raise ValueError("Invalid settings fields")
    for key in ("gaps_in", "gaps_out", "border_size", "rounding"):
        if type(value[key]) is not int or not 0 <= value[key] <= 100:
            raise ValueError(f"{key} must be an integer from 0 to 100")
    for key in ("active_opacity", "inactive_opacity", "fullscreen_opacity"):
        if type(value[key]) not in (int, float) or not 0 <= value[key] <= 1:
            raise ValueError(f"{key} must be between 0 and 1")
    if type(value["blur"]) is not bool:
        raise ValueError("blur must be true or false")
    if type(value["blur_size"]) is not int or not 1 <= value["blur_size"] <= 20:
        raise ValueError("blur_size must be an integer from 1 to 20")
    if type(value["blur_passes"]) is not int or not 1 <= value["blur_passes"] <= 4:
        raise ValueError("blur_passes must be an integer from 1 to 4")
    for key in ("opacity_mode", "blur_mode"):
        if value[key] not in ("exclude", "only"):
            raise ValueError(f"Invalid {key}")
    for key in ("opacity_classes", "blur_classes"):
        items = value[key]
        if not isinstance(items, list) or len(items) > 100 or any(
            not isinstance(item, str) or len(item) > 128 or not CLASS.fullmatch(item)
            for item in items
        ):
            raise ValueError(f"{key} accepts class names and * wildcards only")
    return value


def settings_path():
    return Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config") / "quickshell" / "window-settings.json"


def load(path):
    try:
        with path.open(encoding="utf-8") as source:
            value = json.load(source)
            if isinstance(value, dict):
                for key in ("blur_size", "blur_passes"):
                    value.setdefault(key, DEFAULTS[key])
            return validate(value)
    except FileNotFoundError:
        return DEFAULTS.copy()


def save(path, value):
    validate(value)
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, temporary = tempfile.mkstemp(prefix=".window-settings-", dir=path.parent)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as target:
            json.dump(value, target, allow_nan=False, sort_keys=True)
            target.write("\n")
        os.replace(temporary, path)
    finally:
        if os.path.exists(temporary):
            os.unlink(temporary)


def class_match(classes, mode):
    patterns = [item.replace(".", "[.]").replace("*", ".*") for item in classes]
    if not patterns:
        return (".*", mode == "only")
    pattern = "(" + "|".join(patterns) + ")"
    return (("negative:" if mode == "only" else "") + pattern, True)


def lua_code(value):
    validate(value)
    opacity_match, opacity_enabled = class_match(value["opacity_classes"], value["opacity_mode"])
    blur_match, blur_enabled = class_match(value["blur_classes"], value["blur_mode"])
    if not value["blur"]:
        blur_match, blur_enabled = ".*", True
    boolean = lambda item: "true" if item else "false"
    return (
        "hl.config({general={gaps_in=%d,gaps_out=%d,border_size=%d},"
        "decoration={rounding=%d,active_opacity=%.6f,inactive_opacity=%.6f,"
        "fullscreen_opacity=%.6f,blur={size=%d,passes=%d}}});"
        "local opacity={name='qs-window-opacity',enabled=%s,match={class=%s}};"
        "local blur={name='qs-window-blur',enabled=%s,match={class=%s}};"
        "local previous=rawget(_G,'__quickshell_window_settings_v1');"
        "if not previous or previous[1]:is_enabled()==nil or previous[2]:is_enabled()==nil then "
        "opacity.opacity='1.0 override 1.0 override 1.0 override';blur.no_blur=true end;"
        "_G.__quickshell_window_settings_v1={hl.window_rule(opacity),hl.window_rule(blur)}"
        % (value["gaps_in"], value["gaps_out"], value["border_size"], value["rounding"],
           value["active_opacity"], value["inactive_opacity"], value["fullscreen_opacity"], value["blur_size"], value["blur_passes"],
           boolean(opacity_enabled), json.dumps(opacity_match),
           boolean(blur_enabled), json.dumps(blur_match))
    )


def apply(value):
    code = lua_code(value)
    if value["blur"]:
        blur = subprocess.run(["hyprctl", "-j", "getoption", "decoration:blur:enabled"],
                              text=True, capture_output=True, check=False)
        try:
            enabled = json.loads(blur.stdout).get("bool") if blur.returncode == 0 else None
        except (ValueError, AttributeError):
            enabled = None
        if enabled is not True:
            raise ValueError("Window blur requires global Hyprland blur to be enabled")
    result = subprocess.run(["hyprctl", "eval", code], text=True, capture_output=True, check=False)
    if result.returncode or result.stdout.strip() != "ok":
        raise ValueError("Hyprland did not apply settings: " + (result.stderr.strip() or result.stdout.strip() or "unknown error"))


def windows():
    result = subprocess.run(["hyprctl", "-j", "clients"], text=True, capture_output=True, check=False)
    if result.returncode:
        raise ValueError("Could not list windows: " + (result.stderr.strip() or "Hyprland request failed"))
    try:
        clients = json.loads(result.stdout)
        if not isinstance(clients, list):
            raise ValueError
    except ValueError as error:
        raise ValueError("Could not read the Hyprland window list") from error
    entries = []
    for client in clients:
        if not isinstance(client, dict) or not client.get("mapped"):
            continue
        window_class = client.get("class")
        if not isinstance(window_class, str) or len(window_class) > 128 or not CLASS.fullmatch(window_class) or "*" in window_class:
            continue
        title = client.get("title")
        if not isinstance(title, str):
            title = ""
        title = " ".join(title.split())[:160]
        entries.append({"class": window_class, "title": title})
    return entries


def main():
    try:
        if sys.argv[1:] == ["load"]:
            print(json.dumps(load(settings_path()), allow_nan=False))
        elif sys.argv[1:] == ["windows"]:
            print(json.dumps(windows(), allow_nan=False))
        elif len(sys.argv) == 3 and sys.argv[1] == "save":
            value = validate(json.loads(sys.argv[2]))
            save(settings_path(), value)
            try:
                apply(value)
            except (ValueError, OSError) as error:
                raise ValueError(f"Settings saved but not applied: {error}") from error
            print(json.dumps(value, allow_nan=False))
        elif sys.argv[1:] == ["restore"]:
            if settings_path().exists():
                apply(load(settings_path()))
        else:
            raise ValueError("Expected load, save, restore, or windows")
    except (ValueError, OSError, json.JSONDecodeError) as error:
        print(str(error), file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())