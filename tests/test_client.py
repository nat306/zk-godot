#!/usr/bin/env python3
"""Anzeigeclient headless gegen die Mock-Bridge: client/play_test.gd (Szene skirmish), formation_test.gd (army).
Godot: Umgebungsvariable GODOT oder `godot` im PATH. Nur ein Lauf gleichzeitig (Port 47800).
Der Mock ist stark vereinfacht: ein gruener Lauf sagt nichts ueber die echte Engine."""
import os, re, shutil, socket, subprocess, sys, tempfile, unittest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PORT = 47800
GODOT = os.environ.get("GODOT") or shutil.which("godot") or shutil.which("godot4")

def port_free():
    with socket.socket() as s:
        s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        try:
            s.bind(("127.0.0.1", PORT))
        except OSError:
            return False
    return True

class ClientPlay(unittest.TestCase):
    def run_client(self, flag, scene, extra):
        """Client headless gegen den Mock; Ausgabe, wenn er mit TEST OK und ohne Fehler endet."""
        self.assertTrue(GODOT, "Godot fehlt: GODOT=<Pfad> setzen")
        self.assertTrue(port_free(), "Port %d ist belegt" % PORT)
        client = os.path.join(ROOT, "client")
        mock = None
        with tempfile.TemporaryFile("w+") as log:
            game = subprocess.Popen([GODOT, "--headless", "--path", client, "--", flag, "--no-assets"],
                                    stdout=log, stderr=subprocess.STDOUT)
            try:
                # Der Mock verbindet selbst und wartet auf den lauschenden Client.
                mock = subprocess.Popen([sys.executable, "-B", os.path.join(ROOT, "tests", "mock_bridge.py"),
                                         "--scene", scene, "--wait", "60", "--frames", "2400", *extra])
                code = game.wait(timeout=240)
            finally:
                for process in (game, mock):
                    if process and process.poll() is None:
                        process.kill()
                        process.wait()
                log.seek(0)
                out = log.read()
                # Je Befehl eine Zeile: bei grossen Gruppen nur die Testausgabe zeigen.
                print("\n".join(l for l in out.splitlines() if " gesendet: " not in l and not l.startswith("status: ")))
        self.assertEqual(code, 0, "Client-Test endet mit Fehler")
        self.assertIn("TEST OK:", out)
        for bad in ("SCRIPT ERROR", "TEST FAIL", "Parse Error", "ERROR: "):
            self.assertNotIn(bad, out)
        return out

    def test_play(self):
        out = self.run_client("--play-test", "skirmish", ["--end-after", "600", "--result", "won", "--speed", "40"])
        # Leistungszeile je Sekunde, mit laufendem Spiel (Einheiten und Alter des letzten Snapshots).
        lines = re.findall(r"^perf: fps=[\d.]+ worst_ms=[\d.]+ units=(\d+) snapshot_age_ms=(-?\d+)$", out, re.M)
        self.assertTrue(any(int(units) > 0 and 0 <= int(age) < 1000 for units, age in lines), "perf-Zeile fehlt")

    def test_formation(self):
        """Befehlslinien und Bauzeile (client/formation_test.gd) mit mehr als 256 Einheiten."""
        self.run_client("--formation-test", "army", ["--speed", "400"])

if __name__ == "__main__":
    unittest.main()
