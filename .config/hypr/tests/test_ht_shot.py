"""Regression tests for the screenshot command and its Hyprland bindings."""

import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]
SCRIPT = Path.home() / 'tools/bin/ht-shot'
MOCK = '''#!/usr/bin/python3
import json
import os
from pathlib import Path
import sys

name = Path(sys.argv[0]).name
with open(os.environ['MOCK_LOG'], 'a') as log:
    log.write(json.dumps([name, *sys.argv[1:]]) + '\\n')
if name == 'hyprctl':
    print(os.environ['MOCK_WINDOW' if sys.argv[-1] == 'activewindow' else 'MOCK_MONITORS'])
elif name == 'niri' and sys.argv[1:] == ['msg', '--json', 'focused-output']:
    print(os.environ['MOCK_NIRI_OUTPUT'])
elif name == 'slurp':
    if os.environ.get('MOCK_CANCEL'):
        sys.exit(1)
    print('10,20 30x40')
elif name in ('grim', 'wl-paste'):
    sys.stdout.write('image')
    if os.environ.get('MOCK_CAPTURE_FAIL'):
        sys.exit(1)
'''


class ScreenshotTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.directory = Path(self.temp.name)
        for name in ('hyprctl', 'niri', 'slurp', 'grim', 'satty', 'wl-paste', 'sleep'):
            path = self.directory / name
            path.write_text(MOCK)
            path.chmod(0o755)
        self.log = self.directory / 'calls'
        self.env = {key: value for key, value in os.environ.items() if not key.startswith('BASH_FUNC_')}
        self.env.pop('HYPRLAND_INSTANCE_SIGNATURE', None)
        self.env.update({
            'PATH': f'{self.directory}:/usr/bin:/bin',
            'HOME': str(self.directory / 'home%test'),
            'MOCK_LOG': str(self.log),
            'MOCK_WINDOW': json.dumps({'at': [-1920, 20], 'size': [800, 600]}),
            'MOCK_MONITORS': json.dumps([
                {'name': 'DP-1', 'focused': False},
                {'name': 'DP-2', 'focused': True},
            ]),
            'MOCK_NIRI_OUTPUT': json.dumps({'name': 'NIRI-1'}),
            'XDG_PICTURES_DIR': str(self.directory),
        })

    def run_shot(self, mode, hyprland=True):
        if hyprland:
            self.env['HYPRLAND_INSTANCE_SIGNATURE'] = 'test'
        else:
            self.env.pop('HYPRLAND_INSTANCE_SIGNATURE', None)
        result = subprocess.run([str(SCRIPT), mode], env=self.env, capture_output=True, text=True)
        calls = [json.loads(line) for line in self.log.read_text().splitlines()] if self.log.exists() else []
        return result, calls

    def test_hyprland_window_geometry(self):
        result, calls = self.run_shot('window')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(['hyprctl', '-j', 'activewindow'], calls)
        self.assertIn(['grim', '-g', '-1920,20 800x600', '-'], calls)

    def test_invalid_window_geometry_is_rejected(self):
        for window in ({}, {'at': ['$(touch /tmp/injected)', 0], 'size': [100, 100]},
                       {'at': [0, 0], 'size': [0, 100]}, {'at': [0.5, 0], 'size': [100, 100]}):
            with self.subTest(window=window):
                self.log.unlink(missing_ok=True)
                self.env['MOCK_WINDOW'] = json.dumps(window)
                result, calls = self.run_shot('window')
                self.assertNotEqual(result.returncode, 0)
                self.assertIn('Could not get valid active window geometry', result.stderr)
                self.assertFalse(any(call[0] == 'grim' for call in calls))

    def test_focused_monitor_does_not_depend_on_active_window(self):
        self.env['MOCK_WINDOW'] = '{}'
        result, calls = self.run_shot('monitor-focused')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(['hyprctl', '-j', 'monitors'], calls)
        self.assertIn(['grim', '-o', 'DP-2', '-'], calls)
        self.assertNotIn(['hyprctl', '-j', 'activewindow'], calls)

    def test_monitor_name_is_a_single_argument(self):
        self.env['MOCK_MONITORS'] = json.dumps([{'name': 'DP-2; touch /tmp/injected', 'focused': True}])
        result, calls = self.run_shot('monitor-focused')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(['grim', '-o', 'DP-2; touch /tmp/injected', '-'], calls)

    def test_missing_or_ambiguous_focused_monitor_is_rejected(self):
        for monitors in ([], [{'name': 'A', 'focused': True}, {'name': 'B', 'focused': True}]):
            with self.subTest(monitors=monitors):
                self.log.unlink(missing_ok=True)
                self.env['MOCK_MONITORS'] = json.dumps(monitors)
                result, calls = self.run_shot('monitor-focused')
                self.assertNotEqual(result.returncode, 0)
                self.assertFalse(any(call[0] == 'grim' for call in calls))

    def test_niri_window(self):
        result, calls = self.run_shot('window', hyprland=False)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(['niri', 'msg', 'action', 'screenshot-window'], calls)
        self.assertIn(['wl-paste', '--type', 'image/png'], calls)
        self.assertFalse(any(call[0] == 'hyprctl' for call in calls))

    def test_niri_focused_monitor(self):
        result, calls = self.run_shot('monitor-focused', hyprland=False)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(['niri', 'msg', '--json', 'focused-output'], calls)
        self.assertIn(['grim', '-o', 'NIRI-1', '-'], calls)

    def test_region_and_all_monitors(self):
        for mode, expected in (('region', ['grim', '-g', '10,20 30x40', '-']),
                               ('monitor-all', ['grim', '-'])):
            with self.subTest(mode=mode):
                self.log.unlink(missing_ok=True)
                result, calls = self.run_shot(mode)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertIn(expected, calls)

    def test_cancelled_region_does_not_capture(self):
        self.env['MOCK_CANCEL'] = '1'
        result, calls = self.run_shot('region')
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse(any(call[0] in ('grim', 'satty') for call in calls))
        self.assertFalse((Path(self.env['HOME']) / 'Pictures/screenshots').exists())

    def test_original_and_edited_paths(self):
        result, calls = self.run_shot('monitor-all')
        self.assertEqual(result.returncode, 0, result.stderr)
        directory = Path(self.env['HOME']) / 'Pictures/screenshots'
        originals = list(directory.glob('hts_*.png'))
        self.assertEqual(len(originals), 1)
        original = originals[0]
        self.assertEqual(original.read_bytes(), b'image')
        edited = str(original.with_name(original.stem + '_edited.png'))
        self.assertIn(['satty', '--filename', str(original), '--output-filename',
                       edited.replace('%', '%%')], calls)

    def test_capture_failure_removes_partial_original(self):
        self.env['MOCK_CAPTURE_FAIL'] = '1'
        result, calls = self.run_shot('monitor-all')
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse(any(call[0] == 'satty' for call in calls))
        directory = Path(self.env['HOME']) / 'Pictures/screenshots'
        self.assertEqual(list(directory.iterdir()), [])

    def test_multiple_captures_have_unique_names(self):
        for _ in range(2):
            result, _ = self.run_shot('monitor-all')
            self.assertEqual(result.returncode, 0, result.stderr)
        directory = Path(self.env['HOME']) / 'Pictures/screenshots'
        self.assertEqual(len(list(directory.glob('hts_*.png'))), 2)

    def test_lua_bindings(self):
        check = '''
local dummy = setmetatable({}, {__index = function(self) return self end, __call = function() return {} end})
local bindings = {}
hl = {dsp = setmetatable({exec_cmd = function(command) return command end}, {__index = function() return dummy end}),
      bind = function(key, command) bindings[key] = command end}
require("modules.keybindings")
assert(bindings["PRINT"] == "/home/rion/tools/bin/ht-shot monitor-focused")
assert(bindings["SUPER + S"] == "/home/rion/tools/bin/ht-shot region")
assert(bindings["SUPER + SHIFT + S"] == "/home/rion/tools/bin/ht-shot window")
'''
        result = subprocess.run(['lua', '-e', check], cwd=ROOT, capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)


if __name__ == '__main__':
    unittest.main()