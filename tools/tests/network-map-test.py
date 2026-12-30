import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest


SCRIPT = Path(__file__).resolve().parents[1] / "python/networkMAP"


class NetworkMapTest(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.bin = self.root / "bin"
        self.bin.mkdir()
        self.calls = self.root / "calls"
        self.environment = dict(os.environ, PATH=str(self.bin), TEST_ROOT=str(self.root))

    def executable(self, name, body):
        path = self.bin / name
        path.write_text(f"#!{sys.executable}\n" + body)
        path.chmod(0o755)

    def run_script(self, *args, **environment):
        return subprocess.run([sys.executable, str(SCRIPT), *args], text=True,
                              capture_output=True, env=dict(self.environment, **environment))

    def mock_ip(self):
        self.executable("ip", "import json, os, sys\n"
            "with open(os.environ['TEST_ROOT'] + '/calls', 'a') as calls: calls.write('ip ' + ' '.join(sys.argv[1:]) + '\\n')\n"
            "if 'route' in sys.argv: print(os.environ.get('ROUTES', '[{\"dev\":\"wlan0\",\"prefsrc\":\"10.2.3.4\"}]'))\n"
            "else: print(os.environ.get('ADDRESSES', '[{\"addr_info\":[{\"family\":\"inet\",\"scope\":\"global\",\"local\":\"10.2.3.4\",\"prefixlen\":16}]}]'))\n")

    def mock_nmap(self):
        self.executable("nmap", "import json, os, sys\n"
            "with open(os.environ['TEST_ROOT'] + '/nmap-args', 'w') as calls: json.dump(sys.argv[1:], calls)\n"
            "print(os.environ.get('NMAP_XML', '<nmaprun><host><status state=\"up\"/><address addr=\"192.168.1.20\" addrtype=\"ipv4\"/><address addr=\"AA:BB:CC:DD:EE:FF\" addrtype=\"mac\" vendor=\"Example Inc\"/></host><host><status state=\"up\"/><address addr=\"192.168.1.2\" addrtype=\"ipv4\"/></host><host><status state=\"down\"/><address addr=\"192.168.1.3\" addrtype=\"ipv4\"/></host><runstats><finished exit=\"success\"/></runstats></nmaprun>'))\n"
            "sys.exit(int(os.environ.get('NMAP_STATUS', '0')))\n")

    def test_explicit_preview_needs_no_dependencies(self):
        result = self.run_script("--show-scope", "192.168.1.42/24")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("Scope: 192.168.1.0/24", result.stdout)
        self.assertFalse((self.root / "nmap-args").exists())

    def test_rejects_large_invalid_and_ipv6_targets(self):
        for target in ("10.0.0.0/16", "not-a-host", "2001:db8::/64"):
            with self.subTest(target=target):
                result = self.run_script(target)
                self.assertNotEqual(result.returncode, 0)
                self.assertFalse((self.root / "nmap-args").exists())

    def test_automatic_scope_and_narrow_prefix(self):
        self.mock_ip()
        result = self.run_script("--show-scope")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("10.2.3.0/24 (default-route interface: wlan0)", result.stdout)
        addresses = json.dumps([{"addr_info": [{"family": "inet", "scope": "global",
                                                "local": "10.2.3.4", "prefixlen": 29}]}])
        result = self.run_script("--show-scope", ADDRESSES=addresses)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("10.2.3.0/29", result.stdout)

    def test_missing_route_and_dependencies(self):
        result = self.run_script("--show-scope")
        self.assertIn("Missing ip", result.stderr)
        self.mock_ip()
        result = self.run_script("--show-scope", ROUTES="[]")
        self.assertIn("Cannot determine an IPv4 scope", result.stderr)
        result = self.run_script("192.168.1.1")
        self.assertIn("Missing nmap", result.stderr)
        self.assertNotEqual(result.returncode, 0)

    def test_discovery_outputs_sorted_hosts_and_bounded_arguments(self):
        self.mock_nmap()
        result = self.run_script("192.168.1.42/24")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("Responsive hosts: 2", result.stdout)
        self.assertIn("AA:BB:CC:DD:EE:FF", result.stdout)
        self.assertIn("Example Inc", result.stdout)
        self.assertLess(result.stdout.index("192.168.1.2 "), result.stdout.index("192.168.1.20 "))
        args = json.loads((self.root / "nmap-args").read_text())
        self.assertEqual(args, ["-sn", "-n", "--max-retries", "2", "--host-timeout", "15s",
                                "-oX", "-", "192.168.1.0/24"])

    def test_failed_or_incomplete_scans_are_errors(self):
        self.mock_nmap()
        for environment in ({"NMAP_STATUS": "2"}, {"NMAP_XML": "<broken"},
                            {"NMAP_XML": "<nmaprun/>"}):
            with self.subTest(environment=environment):
                result = self.run_script("192.168.1.1", **environment)
                self.assertNotEqual(result.returncode, 0)
                self.assertNotIn("Responsive hosts:", result.stdout)


if __name__ == "__main__":
    unittest.main()