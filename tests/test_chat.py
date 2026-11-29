#!/usr/bin/env python3
"""Chat (G7-008): the widget with the real host (client/host_test/chat_run.gd, headless, without a bridge) and the
chat block of the bridge with plain Lua 5.1 (tests/chat_bridge.lua), which stubs the engine: no engine run.
Godot: environment variable GODOT or `godot` in PATH. Lua: environment variable LUA or `lua5.1` in PATH,
without it the bridge test is skipped."""
import os, shutil, subprocess, tempfile, unittest

from test_client import GODOT, ROOT, user_env

LUA = os.environ.get("LUA") or shutil.which("lua5.1")
BAD = ("SCRIPT ERROR", "CHAT FAIL", "Parse Error", "ERROR: ", "ObjectDB instances leaked", "resources still in use")

class Chat(unittest.TestCase):
    def test_widget(self):
        self.assertTrue(GODOT, "Godot missing: set GODOT=<path>")
        with tempfile.TemporaryDirectory(prefix="zkg-home-") as home:
            run = subprocess.run([GODOT, "--headless", "--path", os.path.join(ROOT, "client"), "--script",
                                  "res://host_test/chat_run.gd"], capture_output=True, text=True, timeout=120,
                                 env=user_env(home))
        out = run.stdout + run.stderr
        print("\n".join(l for l in out.splitlines() if l.startswith(("CHAT", "SCRIPT", "ERROR", "WARNING"))))
        self.assertEqual(run.returncode, 0, "chat test ended with an error")
        for bad in BAD:
            self.assertNotIn(bad, out)
        self.assertIn("CHAT OK:", out)

    @unittest.skipUnless(LUA, "no Lua 5.1: set LUA=<path>")
    def test_bridge(self):
        run = subprocess.run([LUA, os.path.join(ROOT, "tests", "chat_bridge.lua"),
                              os.path.join(ROOT, "bridge", "recoil", "zkg_bridge.lua")],
                             capture_output=True, text=True, timeout=60)
        print(run.stdout + run.stderr)
        self.assertEqual(run.returncode, 0, run.stderr)
        self.assertIn("CHAT OK:", run.stdout)

if __name__ == "__main__":
    unittest.main()
