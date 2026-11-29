#!/usr/bin/env python3
"""Player list and sharing (G7-007, G7-010): both widgets with the real host (client/host_test/share_run.gd,
headless, without a bridge) and the share block of the bridge with plain Lua 5.1 (tests/share_bridge.lua),
which stubs the engine: no engine run (tests/share_check.py).
Godot: environment variable GODOT or `godot` in PATH. Lua: environment variable LUA or `lua5.1` in PATH,
without it the bridge test is skipped."""
import os, shutil, subprocess, tempfile, unittest

from test_client import GODOT, ROOT, user_env

LUA = os.environ.get("LUA") or shutil.which("lua5.1")
BAD = ("SCRIPT ERROR", "SHARE FAIL", "Parse Error", "ERROR: ", "ObjectDB instances leaked", "resources still in use")

class Share(unittest.TestCase):
    def test_widgets(self):
        self.assertTrue(GODOT, "Godot missing: set GODOT=<path>")
        with tempfile.TemporaryDirectory(prefix="zkg-home-") as home:
            run = subprocess.run([GODOT, "--headless", "--path", os.path.join(ROOT, "client"), "--script",
                                  "res://host_test/share_run.gd"], capture_output=True, text=True, timeout=120,
                                 env=user_env(home))
        out = run.stdout + run.stderr
        print("\n".join(l for l in out.splitlines() if l.startswith(("SHARE", "SCRIPT", "ERROR", "WARNING"))))
        self.assertEqual(run.returncode, 0, "share test ended with an error")
        for bad in BAD:
            self.assertNotIn(bad, out)
        self.assertIn("SHARE OK:", out)

    @unittest.skipUnless(LUA, "no Lua 5.1: set LUA=<path>")
    def test_bridge(self):
        run = subprocess.run([LUA, os.path.join(ROOT, "tests", "share_bridge.lua"),
                              os.path.join(ROOT, "bridge", "recoil", "zkg_bridge.lua")],
                             capture_output=True, text=True, timeout=60)
        print(run.stdout + run.stderr)
        self.assertEqual(run.returncode, 0, run.stderr)
        self.assertIn("SHARE OK:", run.stdout)

if __name__ == "__main__":
    unittest.main()
