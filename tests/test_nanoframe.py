#!/usr/bin/env python3
"""Darstellung der Baustellen (client/nanoframe_test.gd) headless, mit Platzhaltern und mit assets-extern.
Ohne Netz. Godot: Umgebungsvariable GODOT oder `godot` im PATH. Frischer Klon: vorher `--import`."""
import os, shutil, subprocess, unittest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
GODOT = os.environ.get("GODOT") or shutil.which("godot") or shutil.which("godot4")

class Nanoframe(unittest.TestCase):
    def run_test(self, assets):
        self.assertTrue(GODOT, "Godot fehlt: GODOT=<Pfad> setzen")
        p = subprocess.run([GODOT, "--headless", "--path", os.path.join(ROOT, "client"),
                            "-s", "res://nanoframe_test.gd", "--", assets],
                           capture_output=True, text=True, timeout=180)
        out = p.stdout + p.stderr
        print(out)
        self.assertEqual(p.returncode, 0)
        self.assertIn("NANO OK:", out)
        for bad in ("SCRIPT ERROR", "NANO FAIL", "Parse Error", "SHADER ERROR"):
            self.assertNotIn(bad, out)

    def test_placeholders(self):
        self.run_test("--no-assets")

    @unittest.skipUnless(os.path.exists(os.path.join(ROOT, "assets-extern", "manifest.json")), "ohne assets-extern")
    def test_models(self):
        self.run_test("--assets=" + os.path.join(ROOT, "assets-extern"))

if __name__ == "__main__":
    unittest.main()
