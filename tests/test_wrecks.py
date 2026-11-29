#!/usr/bin/env python3
"""Wrecks and debris headless (client/host_test/wrecks_run.gd), without a bridge: input checks of
snapshot.features, batching, fallbacks, every converted model. Godot: environment variable GODOT or `godot` in
PATH."""
import json, os, re, subprocess, tempfile, unittest

from test_client import GODOT, ROOT, user_env

SCRIPT = [GODOT, "--headless", "--path", os.path.join(ROOT, "client"), "--script", "res://host_test/wrecks_run.gd",
          "--", "--assets=" + os.path.join(ROOT, "assets-extern")]
BAD = ("SCRIPT ERROR", "SHADER ERROR", "Parse Error", "WRECKS FAIL", "ERROR: ", "ObjectDB instances leaked")

class Wrecks(unittest.TestCase):
    def test_bridge_reports_every_converted_model(self):
        """The bridge sends only names matching Features.WORDS (Lua patterns that mean the same in Python)."""
        with open(os.path.join(ROOT, "bridge", "recoil", "zkg_bridge.lua"), encoding="utf-8") as f:
            words = re.findall(r'"([^"]+)"', re.search(r"WORDS = \{([^}]*)\}", f.read()).group(1))
        with open(os.path.join(ROOT, "assets-extern", "manifest.json"), encoding="utf-8") as f:
            names = json.load(f)["wrecks"]
        self.assertTrue(names)
        self.assertEqual([n for n in names if not any(re.search(w, n) for w in words)], [])
        self.assertEqual([n for n in ("pinetree", "rock2", "ad0_bush") if any(re.search(w, n) for w in words)], [])

    def test_wrecks(self):
        self.assertTrue(GODOT, "Godot missing: set GODOT=<path>")
        with tempfile.TemporaryDirectory(prefix="zkg-home-") as home:
            run = subprocess.run(SCRIPT, capture_output=True, text=True, timeout=120, env=user_env(home))
        out = run.stdout + run.stderr
        print("\n".join(l for l in out.splitlines() if l.startswith(("WRECKS", "SCRIPT", "ERROR"))))
        for bad in BAD:
            self.assertEqual(out.count(bad), 0, "output contains '%s'" % bad)
        self.assertEqual(run.returncode, 0, "the test run fails")
        self.assertIn("WRECKS OK:", out)

if __name__ == "__main__":
    unittest.main()
