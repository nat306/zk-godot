#!/usr/bin/env python3
"""Block compression of run-time textures headless (client/host_test/texture_pack_run.gd), without a bridge:
formats per kind of texture, small loss, unfit pictures stay as they are, and the start options (off by default).
Godot: environment variable GODOT or `godot` in PATH."""
import os, subprocess, tempfile, unittest

from test_client import GODOT, ROOT, user_env

SCRIPT = [GODOT, "--headless", "--path", os.path.join(ROOT, "client"), "--script",
          "res://host_test/texture_pack_run.gd"]
BAD = ("SCRIPT ERROR", "SHADER ERROR", "Parse Error", "PACK FAIL", "ERROR: ", "ObjectDB instances leaked")

class TexturePack(unittest.TestCase):
    def test_options_off_by_default(self):
        out = self.run_client([])
        self.assertIn("compression asked false", out)
        self.assertIn("shadow 16 bit asked false", out)

    def test_options_on(self):
        out = self.run_client(["--", "--texture-compression=on", "--shadow-16bit=on"])
        self.assertIn("compression asked true", out)
        self.assertIn("shadow 16 bit asked true", out)

    def run_client(self, options):
        self.assertTrue(GODOT, "Godot missing: set GODOT=<path>")
        with tempfile.TemporaryDirectory(prefix="zkg-home-") as home:
            run = subprocess.run(SCRIPT + options, capture_output=True, text=True, timeout=90, env=user_env(home))
        out = run.stdout + run.stderr
        print("\n".join(l for l in out.splitlines() if l.startswith(("PACK", "SCRIPT", "ERROR", "WARNING"))))
        for bad in BAD:
            self.assertEqual(out.count(bad), 0, "output contains '%s'" % bad)
        self.assertEqual(run.returncode, 0, "the test run fails")
        self.assertIn("PACK OK:", out)
        return out

if __name__ == "__main__":
    unittest.main()
