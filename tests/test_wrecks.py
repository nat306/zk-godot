#!/usr/bin/env python3
"""Wrecks and debris headless (client/host_test/wrecks_run.gd), without a bridge: input checks of
snapshot.features, batching, fallbacks, every converted model, the same model names drawn by the client as sent
by the bridge (all names of the game, feature_models.txt). Godot: environment variable GODOT or `godot` in
PATH."""
import json, os, re, subprocess, tempfile, unittest

from test_client import GODOT, ROOT, user_env

SCRIPT = [GODOT, "--headless", "--path", os.path.join(ROOT, "client"), "--script", "res://host_test/wrecks_run.gd",
          "--", "--assets=" + os.path.join(ROOT, "assets-extern")]
NAMES = os.path.join(ROOT, "tests", "feature_models.txt")
BAD = ("SCRIPT ERROR", "SHADER ERROR", "Parse Error", "WRECKS FAIL", "ERROR: ", "ObjectDB instances leaked")

def bridge_words():
    """The bridge sends only names matching Features.WORDS (Lua patterns that mean the same in Python)."""
    with open(os.path.join(ROOT, "bridge", "recoil", "zkg_bridge.lua"), encoding="utf-8") as f:
        return re.findall(r'"([^"]+)"', re.search(r"WORDS = \{([^}]*)\}", f.read()).group(1))

def game_names():
    with open(NAMES, encoding="utf-8") as f:
        return [line.strip() for line in f if line.strip() and not line.startswith("#")]

class Wrecks(unittest.TestCase):
    def run_godot(self, *extra):
        self.assertTrue(GODOT, "Godot missing: set GODOT=<path>")
        with tempfile.TemporaryDirectory(prefix="zkg-home-") as home:
            run = subprocess.run(SCRIPT + list(extra), capture_output=True, text=True, timeout=120, env=user_env(home))
        out = run.stdout + run.stderr
        print("\n".join(l for l in out.splitlines() if l.startswith(("WRECKS", "SCRIPT", "ERROR"))
                        and not l.startswith("WRECKS DRAWN")))
        for bad in BAD:
            self.assertEqual(out.count(bad), 0, "output contains '%s'" % bad)
        self.assertEqual(run.returncode, 0, "the test run fails")
        self.assertIn("WRECKS OK:", out)
        return out

    def test_bridge_reports_every_converted_model(self):
        words = bridge_words()
        with open(os.path.join(ROOT, "assets-extern", "manifest.json"), encoding="utf-8") as f:
            names = json.load(f)["wrecks"]
        self.assertTrue(names)
        self.assertEqual([n for n in names if not any(re.search(w, n) for w in words)], [])
        self.assertEqual([n for n in ("pinetree", "rock2", "ad0_bush") if any(re.search(w, n) for w in words)], [])

    def test_client_draws_what_the_bridge_sends(self):
        """Both filters against every name of the game, with the asset folder and without it."""
        words, names = bridge_words(), game_names()
        sent = {n for n in names if any(re.search(w, n) for w in words)}
        with open(os.path.join(ROOT, "assets-extern", "manifest.json"), encoding="utf-8") as f:
            converted = set(json.load(f)["wrecks"])
        self.assertTrue(converted <= set(names))
        self.assertTrue({"flea_d", "gnat_d", "licho_d"} <= sent - converted)
        self.assertTrue(set(names) - sent)
        out = self.run_godot("--names=" + NAMES)
        drawn = dict(re.findall(r"^WRECKS DRAWN (assets|plain) (.*)$", out, re.M))
        self.assertEqual(sorted(drawn), ["assets", "plain"])
        for case, line in drawn.items():
            with self.subTest(case):
                self.assertEqual(sorted(json.loads(line)), sorted(sent))

    def test_wrecks(self):
        self.run_godot()

if __name__ == "__main__":
    unittest.main()
