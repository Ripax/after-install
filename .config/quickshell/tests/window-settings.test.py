import importlib.util
import re
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest import mock


spec = importlib.util.spec_from_file_location("window_settings", Path(__file__).parents[1] / "services/window-settings.py")
settings = importlib.util.module_from_spec(spec)
spec.loader.exec_module(settings)


class WindowSettingsTest(unittest.TestCase):
    def test_roundtrip_and_missing_file(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "settings.json"
            value = settings.load(path)
            self.assertEqual(value, settings.DEFAULTS)
            value["opacity_classes"] = ["firefox", "org.example.*"]
            settings.save(path, value)
            self.assertEqual(settings.load(path), value)

    def test_invalid_inputs_do_not_replace_saved_settings(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "settings.json"
            settings.save(path, settings.DEFAULTS.copy())
            for key, bad in [("opacity_classes", ["foo; touch /tmp/x"]),
                             ("blur_classes", [".*"]), ("gaps_in", -1),
                             ("active_opacity", float("nan")), ("blur_mode", "all")]:
                value = settings.DEFAULTS.copy()
                value[key] = bad
                with self.assertRaises(ValueError):
                    settings.save(path, value)
                self.assertEqual(settings.load(path), settings.DEFAULTS)

    def test_rule_modes_and_effects_are_independent(self):
        self.assertEqual(settings.class_match([], "exclude"), (".*", False))
        self.assertEqual(settings.class_match([], "only"), (".*", True))
        self.assertEqual(settings.class_match(["firefox", "org.example.*"], "only"),
                         ("negative:(firefox|org[.]example[.].*)", True))
        value = settings.DEFAULTS.copy()
        value.update(opacity_mode="only", opacity_classes=["firefox"],
                     blur_mode="exclude", blur_classes=["org.example.*"])
        code = settings.lua_code(value)
        self.assertIn('class="negative:(firefox)"', code)
        self.assertIn('class="(org[.]example[.].*)"', code)
        self.assertIn("opacity.opacity='1.0 override 1.0 override 1.0 override'", code)
        self.assertIn("blur.no_blur=true", code)
        value["blur"] = False
        self.assertIn('enabled=true,match={class=".*"}', settings.lua_code(value))

    def test_match_semantics(self):
        def matches(classes, mode, candidate):
            pattern, enabled = settings.class_match(classes, mode)
            if not enabled:
                return False
            negative = pattern.startswith("negative:")
            if negative:
                pattern = pattern[len("negative:"):]
            return bool(re.fullmatch(pattern, candidate)) != negative

        for mode, classes, candidate, expected in [
            ("exclude", [], "firefox", False), ("only", [], "firefox", True),
            ("exclude", ["org.example.*"], "org.example.app", True),
            ("exclude", ["org.example.*"], "orgXexample.app", False),
            ("only", ["firefox"], "firefox", False),
            ("only", ["firefox"], "Firefox", True),
        ]:
            self.assertEqual(matches(classes, mode, candidate), expected)

    def test_generated_lua_executes_and_does_not_duplicate_effects(self):
        code = settings.lua_code(settings.DEFAULTS.copy())
        stub = """
local rules = {}
hl = {config = function(config) assert(config.general.gaps_in == 5) end,
      window_rule = function(spec)
          local rule = rules[spec.name]
          if not rule then
              rule = {count = 0, is_enabled = function(self) return self.enabled end}
              rules[spec.name] = rule
          end
          rule.enabled = spec.enabled
          if spec.opacity or spec.no_blur then rule.count = rule.count + 1 end
          return rule
      end}
"""
        check = """
assert(rules['qs-window-opacity'].count == 1)
assert(rules['qs-window-blur'].count == 1)
assert(rules['qs-window-opacity'].enabled == false)
assert(rules['qs-window-blur'].enabled == false)
"""
        result = subprocess.run(["lua", "-"], input=stub + "\ndo " + code + " end\n do " + code + " end\n" + check,
                                text=True, capture_output=True, check=False)
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_apply_checks_global_blur_and_uses_argument_vectors(self):
        def result(output, status=0):
            return subprocess.CompletedProcess([], status, stdout=output, stderr="")

        with mock.patch.object(settings.subprocess, "run", side_effect=[result('{"bool": true}'), result("ok\n")]) as runner:
            settings.apply(settings.DEFAULTS.copy())
            self.assertEqual(runner.call_args_list[0].args[0],
                             ["hyprctl", "-j", "getoption", "decoration:blur:enabled"])
            self.assertEqual(runner.call_args_list[1].args[0][:2], ["hyprctl", "eval"])
            self.assertNotIn("shell", runner.call_args_list[1].kwargs)
        with mock.patch.object(settings.subprocess, "run", return_value=result('{"bool": false}')) as runner:
            with self.assertRaisesRegex(ValueError, "requires global"):
                settings.apply(settings.DEFAULTS.copy())
            self.assertEqual(runner.call_count, 1)
        value = settings.DEFAULTS.copy()
        value["blur"] = False
        with mock.patch.object(settings.subprocess, "run", return_value=result("ok")) as runner:
            settings.apply(value)
            self.assertEqual(runner.call_args.args[0][:2], ["hyprctl", "eval"])


if __name__ == "__main__":
    unittest.main()