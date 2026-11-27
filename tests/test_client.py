#!/usr/bin/env python3
"""Anzeigeclient headless gegen die Mock-Bridge: client/play_test.gd (Szene skirmish), formation_test.gd (army),
commander_test.gd (skirmish mit Vorspielphase), start_test.gd (ebenso, mit Startposition und Pause).
Godot: Umgebungsvariable GODOT oder `godot` im PATH. Je Port nur ein Lauf gleichzeitig (47800, sonst ZKG_TEST_PORT).
Jeder Lauf bekommt ein leeres HOME, damit eigene keys.cfg und widgets.cfg ihn nicht veraendern.
Der Mock ist stark vereinfacht: ein gruener Lauf sagt nichts ueber die echte Engine."""
import os, re, shutil, socket, subprocess, sys, tempfile, unittest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PORT = int(os.environ.get("ZKG_TEST_PORT") or 47800)
GODOT = os.environ.get("GODOT") or shutil.which("godot") or shutil.which("godot4")

def port_free():
    with socket.socket() as s:
        s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        try:
            s.bind(("127.0.0.1", PORT))
        except OSError:
            return False
    return True

# user:// des Clients in einem eigenen Ordner (Linux: XDG_DATA_HOME, macOS: HOME).
def user_env(home):
    return dict(os.environ, HOME=home, XDG_DATA_HOME=os.path.join(home, "data"),
                XDG_CONFIG_HOME=os.path.join(home, "config"), XDG_CACHE_HOME=os.path.join(home, "cache"))

class ClientPlay(unittest.TestCase):
    def run_client(self, flag, scene, extra):
        """Client headless gegen den Mock; Ausgabe, wenn er mit TEST OK und ohne Fehler endet."""
        self.assertTrue(GODOT, "Godot fehlt: GODOT=<Pfad> setzen")
        self.assertTrue(port_free(), "Port %d ist belegt" % PORT)
        client = os.path.join(ROOT, "client")
        mock = None
        with tempfile.TemporaryFile("w+") as log, tempfile.TemporaryDirectory(prefix="zkg-home-") as home:
            game = subprocess.Popen([GODOT, "--headless", "--path", client, "--", flag, "--no-assets",
                                     "--port=%d" % PORT], stdout=log, stderr=subprocess.STDOUT, env=user_env(home))
            try:
                # Der Mock verbindet selbst und wartet auf den lauschenden Client.
                mock = subprocess.Popen([sys.executable, "-B", os.path.join(ROOT, "tests", "mock_bridge.py"),
                                         "--scene", scene, "--port", str(PORT), "--wait", "60", "--frames", "2400", *extra])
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

    def test_host(self):
        """Widget-Host, Einstellungsspeicher und Tastenbelegung (client/host_test/run.gd), ohne Bridge."""
        with tempfile.TemporaryDirectory(prefix="zkg-home-") as home:
            run = subprocess.run([GODOT, "--headless", "--path", os.path.join(ROOT, "client"),
                                  "--script", "res://host_test/run.gd"], capture_output=True, text=True, timeout=120,
                                 env=user_env(home))
        out = run.stdout + run.stderr
        print("\n".join(l for l in out.splitlines() if l.startswith(("HOST", "SCRIPT", "ERROR"))))
        self.assertEqual(run.returncode, 0, "Host-Test endet mit Fehler")
        self.assertIn("HOST OK:", out)
        for bad in ("SCRIPT ERROR", "HOST FAIL", "Parse Error", "ObjectDB instances leaked"):
            self.assertNotIn(bad, out)

    def test_play(self):
        out = self.run_client("--play-test", "skirmish", ["--end-after", "600", "--result", "won", "--speed", "40"])
        # Leistungszeile je Sekunde, mit laufendem Spiel (Einheiten und Alter des letzten Snapshots).
        lines = re.findall(r"^perf: fps=[\d.]+ worst_ms=[\d.]+ units=(\d+) snapshot_age_ms=(-?\d+)$", out, re.M)
        self.assertTrue(any(int(units) > 0 and 0 <= int(age) < 1000 for units, age in lines), "perf-Zeile fehlt")

    def test_commander(self):
        """Commanderwahl vor Spielbeginn (client/commander_test.gd): genaue Nachrichten ueber das Widget."""
        self.run_client("--commander-test", "skirmish", ["--pregame", "240"])

    def test_start(self):
        """Start position, start countdown and pause (client/start_test.gd): exact messages, display follows the reported state."""
        self.run_client("--start-test", "skirmish", ["--pregame", "240", "--startpos", "--countdown", "5"])

    def test_formation(self):
        """Befehlslinien und Bauzeile (client/formation_test.gd) mit mehr als 256 Einheiten."""
        self.run_client("--formation-test", "army", ["--speed", "400"])

    def test_targets(self):
        """Target commands (client/targets_test.gd): buttons, keys, target selection, cancel, Shift queue and
        the jump arc."""
        self.run_client("--targets-test", "targets", [])

if __name__ == "__main__":
    unittest.main()
