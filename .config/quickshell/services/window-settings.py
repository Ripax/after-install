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
    "blur": True, "opacity_mode": "exclude", "blur_mode": "exclude",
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
            return validate(json.load(source))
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
        "fullscreen_opacity=%.6f}});"
        "local opacity={name='qs-window-opacity',enabled=%s,match={class=%s}};"
        "local blur={name='qs-window-blur',enabled=%s,match={class=%s}};"
        "local previous=rawget(_G,'__quickshell_window_settings_v1');"
        "if not previous or previous[1]:is_enabled()==nil or previous[2]:is_enabled()==nil then "
        "opacity.opacity='1.0 override 1.0 override 1.0 override';blur.no_blur=true end;"
        "_G.__quickshell_window_settings_v1={hl.window_rule(opacity),hl.window_rule(blur)}"
        % (value["gaps_in"], value["gaps_out"], value["border_size"], value["rounding"],
           value["active_opacity"], value["inactive_opacity"], value["fullscreen_opacity"],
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


def main():
    try:
        if sys.argv[1:] == ["load"]:
            print(json.dumps(load(settings_path()), allow_nan=False))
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
            raise ValueError("Expected load, save, or restore")
    except (ValueError, OSError, json.JSONDecodeError) as error:
        print(str(error), file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())