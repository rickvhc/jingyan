"""Exercise the isolated bridge in a disposable personal home."""
import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


class PersonalLibraryTests(unittest.TestCase):
    bridge = Path(__file__).resolve().parents[1] / "scripts" / "jingyan_bridge.py"

    def request(self, home, operation, **arguments):
        request = dict(version=1, home=str(home), operation=operation, arguments=arguments)
        result = subprocess.run([sys.executable, "-I", str(self.bridge)], input=json.dumps(request),
                                text=True, capture_output=True, cwd=home, check=False)
        self.assertEqual(result.returncode, 0, result.stderr)
        return json.loads(result.stdout)

    def test_snapshot_and_idempotent_setup(self):
        with tempfile.TemporaryDirectory() as directory:
            home = Path(directory)
            initial = self.request(home, "snapshot")["result"]
            self.assertTrue(initial["setup_needed"])
            self.assertFalse((home / ".jingyan").exists())
            ready = self.request(home, "setup")["result"]
            self.assertFalse(ready["setup_needed"])
            self.assertEqual(ready["remote"]["push_urls"], [])
            self.assertEqual(ready, self.request(home, "setup")["result"])

    def test_policy_and_endpoint_consent(self):
        with tempfile.TemporaryDirectory() as directory:
            home = Path(directory)
            self.request(home, "setup")
            url = "https://example.org/sample.git"
            snapshot = self.request(home, "connect", url=url)["result"]
            fingerprint = snapshot["remote"]["fingerprint"]
            self.assertFalse(snapshot["remote"]["approved"])
            self.assertFalse(self.request(home, "configure", auto_update=True)["ok"])
            approved = self.request(home, "approve_remote", fingerprint=fingerprint)["result"]
            self.assertTrue(approved["remote"]["approved"])
            enabled = self.request(home, "configure", auto_update=True, fingerprint=fingerprint)["result"]
            self.assertTrue(enabled["policies"]["auto_update"])
            subprocess.run(["git", "-C", enabled["checkout"], "remote", "set-url", "--push",
                            "origin", "https://example.org/other.git"], check=True)
            changed = self.request(home, "snapshot")["result"]
            self.assertFalse(changed["policies"]["auto_update"])
            self.assertFalse(changed["remote"]["approved"])
            self.assertNotEqual(changed["remote"]["fingerprint"], fingerprint)
            self.assertFalse(self.request(home, "check", fingerprint=fingerprint)["ok"])

    def test_invalid_request_is_fixed_error(self):
        with tempfile.TemporaryDirectory() as directory:
            result = self.request(Path(directory), "private-secret")
            self.assertFalse(result["ok"])
            self.assertNotIn("private-secret", str(result))
