import io
import os
from pathlib import Path
import runpy
import subprocess
import unittest
from unittest.mock import patch


SCRIPT = Path(__file__).resolve().parents[1] / "python/copilot_usage"
module = runpy.run_path(str(SCRIPT))
get_token = module["get_token"]
fetch_usage = module["fetch_usage"]
normalize_usage = module["normalize_usage"]


class CopilotUsageNormalizationTest(unittest.TestCase):
    def test_current_quota_fields(self):
        usage = normalize_usage({"quota_snapshots": {"premium_interactions": {
            "entitlement": 2000,
            "credits_used": 496.7,
            "quota_remaining": 1503.3,
            "percent_remaining": 75.165,
            "quota_reset_at": "2027-01-01T00:00:00Z",
        }}})
        self.assertEqual(usage[0]["limit"], 2000)
        self.assertEqual(usage[0]["used"], 496.7)
        self.assertEqual(usage[0]["remaining"], 1503.3)
        self.assertEqual(usage[0]["remaining_percentage"], 75.17)
        self.assertEqual(usage[0]["reset_date"], "2027-01-01T00:00:00Z")


class CopilotUsageAuthenticationTest(unittest.TestCase):
    def test_explicit_stdin_takes_priority(self):
        with patch.dict(os.environ, {"GH_TOKEN": "environment-token"}), \
                patch("sys.stdin", io.StringIO("input-token\n")):
            self.assertEqual(get_token(token_stdin=True), "input-token")

    def test_empty_stdin_does_not_fall_back(self):
        with patch.dict(os.environ, {"GH_TOKEN": "environment-token"}), \
                patch("sys.stdin", io.StringIO("\n")):
            with self.assertRaisesRegex(RuntimeError, "standard input"):
                get_token(token_stdin=True)

    def test_gpg_decrypts_selected_file(self):
        with patch.dict(os.environ, {"GH_TOKEN": "environment-token"}), \
                patch("shutil.which", return_value="/usr/bin/gpg"), \
                patch("subprocess.check_output", return_value="secret-token\n") as decrypt:
            self.assertEqual(get_token(token_gpg="token.gpg"), "secret-token")
        self.assertEqual(decrypt.call_args.args[0],
                         ["gpg", "--quiet", "--decrypt", "--", "token.gpg"])
        self.assertEqual(decrypt.call_args.kwargs["stdin"], subprocess.DEVNULL)

    def test_gpg_failure_does_not_leak_or_fall_back(self):
        with patch.dict(os.environ, {"GH_TOKEN": "environment-token"}), \
                patch("shutil.which", return_value="/usr/bin/gpg"), \
                patch("subprocess.check_output", side_effect=subprocess.CalledProcessError(1, "gpg")):
            with self.assertRaisesRegex(RuntimeError, "Unable to decrypt"):
                get_token(token_gpg="token.gpg")

    def test_environment_and_gh_fallback(self):
        with patch.dict(os.environ, {"GH_TOKEN": "first", "GITHUB_TOKEN": "second"}, clear=True):
            self.assertEqual(get_token(), "first")
        with patch.dict(os.environ, {}, clear=True), \
                patch("shutil.which", return_value="/usr/bin/gh"), \
                patch("subprocess.check_output", return_value="gh-token\n"):
            self.assertEqual(get_token(), "gh-token")

    def test_request_uses_selected_token(self):
        response = io.BytesIO(b'{"quota_snapshots": {}}')
        with patch("sys.stdin", io.StringIO("input-token\n")), \
                patch("urllib.request.urlopen", return_value=response) as urlopen:
            self.assertEqual(fetch_usage(token_stdin=True), {"quota_snapshots": {}})
        request = urlopen.call_args.args[0]
        self.assertEqual(request.get_header("Authorization"), "Bearer input-token")


if __name__ == "__main__":
    unittest.main()