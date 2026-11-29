#!/usr/bin/env python3
"""Linux-Tests fuer launcher/macos/zkg-spiel.command und den Einrichtungsblock (ZKG-57).

Die Datei laeuft in einer Kopie, in der nur die festen Orte, Ports und Wartezeiten ersetzt sind. Mac-Befehle
(stat -f, ls -lde, find -acl, ps, netstat, codesign, file, chflags, chmod -N, cp -X) und Engine/Godot sind
nachgebaut. Belegt die Skriptlogik, nicht das Verhalten von macOS, Zero-K oder Godot.
Aufruf: python3 tests/test_zkg_spiel.py [-k Name]   (ZKG_BASH=<Pfad> fuer eine andere bash; ZKG_ZSH=<Pfad>
fuehrt den Einrichtungsblock zusaetzlich in zsh aus, wie im Terminal des Macs; ohne ZKG_ZSH uebersprungen;
ZKG_ENGINE_ARCHIVE=<spring-headless-...-macos-arm64.tar.gz aus ZKG-80> prueft zusaetzlich den echten Paketbau,
ohne die Variable uebersprungen)
"""
import csv
import gzip
import hashlib
import io
import json
import os
import re
import shutil
import signal
import socket
import subprocess
import sys
import tarfile
import tempfile
import time
import unittest

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
START = os.path.join(REPO, "launcher", "macos", "zkg-spiel.command")
README = os.path.join(REPO, "launcher", "macos", "README.md")
BASH = os.environ.get("ZKG_BASH", "/bin/bash")
ZSH = os.environ.get("ZKG_ZSH")
ENGINE_ARCHIVE = os.environ.get("ZKG_ENGINE_ARCHIVE")
sys.path.insert(0, os.path.dirname(START))
sys.dont_write_bytecode = True
import paket  # noqa: E402
import content_check  # noqa: E402  (paket puts launcher/ on the path)
from test_content_check import GAME_FILES, package, pool_path  # noqa: E402

COMMON = r'''#!/usr/bin/python3 -I
import os, sys, json
T = %(T)r
def lines(name):
    try:
        return open(T + "/fake/" + name).read().splitlines()
    except FileNotFoundError:
        return []
def table(name):
    return dict(l.split("\t", 1) for l in lines(name))
def gesperrt(p, eintrag=False):
    # uchg wie auf dem Mac: Pfad selbst nicht aenderbar; im gesperrten Ordner nichts anlegen oder loeschen
    cur = lines("uchg")
    return p in cur or (eintrag and os.path.dirname(p) in cur)
'''

FAKES = {
    "stat": r'''
fmt, p = sys.argv[2], sys.argv[3]
st = os.lstat(p)
inside = p.startswith(T + "/")
if fmt == "%u":
    print(table("owner").get(p, st.st_uid if p.startswith(T + "/home") else 0))
elif fmt == "%Lp":
    print(oct(st.st_mode & 0o777)[2:] if inside else "755")
elif fmt == "%Sf":
    print("uchg" if p in lines("uchg") else "-")
else:
    sys.exit(1)
''',
    "ls": r'''
acl = [l.split("\t", 1) for l in lines("acl")]
for p in sys.argv[2:]:
    print("drwx------  2 u  g  64 " + p)
    for q, a in acl:
        if q == p:
            print(" 0: " + a)
''',
    "find": r'''
args = sys.argv[1:]
if "-acl" in args:
    for q in [l.split("\t", 1)[0] for l in lines("acl")]:
        if q == args[0] or q.startswith(args[0] + "/"):
            os.system("%s/bin/ls -lde '%s'" % (T, q))
    sys.exit(0)
for i in range(len(args) - 1):
    if args[i] == "-user" and args[i + 1] == "0":
        args[i + 1] = str(os.getuid())
# Eintrag eines anderen Kontos nachstellen: "! -user <ich>" trifft dann genau diesen Pfad
for p in lines("find_fremd"):
    if p.startswith(args[0] + "/") and args[1:4] == ["(", "!", "-user"]:
        args[3:5] = ["-path", p]
        args[2:3] = ["!", "!"]
os.execv("/usr/bin/find", ["find"] + args)
''',
    "ps": r'''
if sys.argv[1:] == ["-xww", "-o", "command="]:
    # Einrichtungsblock: Befehlszeilen der eigenen Prozesse
    if lines("psfail"):
        sys.exit(1)
    print("\n".join(["-zsh"] + lines("ps_cmd")))
    sys.exit(0)
if sys.argv[1].startswith("-ax"):
    if lines("psfail"):
        sys.exit(1)
    # Zeilen "pid ppid uid pfad" fuer die Suche nach verwaisten Simulationen; nur solange der Prozess lebt
    def lebend(pid):
        try:
            return open("/proc/%s/stat" % pid).read().rsplit(")", 1)[1].split()[0] != "Z"
        except OSError:
            return False
    voll = [l.split(" ", 3) for l in lines("ps_voll")]
    voll = [v for v in voll if lebend(v[0])]
    if sys.argv[-1] == "pid=,ppid=,uid=,comm=":
        for v in voll:
            l = "%5s %5s %5s %s" % tuple(v)
            print(l if "ww" in sys.argv[1] else l[:79])
        sys.exit(0)
    if sys.argv[-1] != "pid=,user=,comm=":
        sys.exit(1)
    rows = ["    1 root /sbin/launchd"] + lines("ps")
    rows += [l for l in lines("ps_godot") if os.path.exists("/proc/" + l.split()[0])]
    rows += ["%s tester %s" % (v[0], v[3]) for v in voll]
    for l in rows:
        # wie macOS: ohne -ww wird die Zeile auf die Fensterbreite gekuerzt
        print(l if "ww" in sys.argv[1] else l[:79])
    sys.exit(0)
os.execv("/usr/bin/ps", ["ps"] + sys.argv[1:])
''',
    "netstat": r'''
print("Active Internet connections")
print("udp4       0      0  *.5353                 *.*")
for l in lines("netstat"):
    print(l)
''',
    "codesign": r'''
if lines("codesign_fail"):
    sys.exit(1)
if sys.argv[1] == "-dv":
    sys.stderr.write("Identifier=org.godotengine.godot\nTeamIdentifier=%s\n" % (lines("team") or ["6K46PWY5DM"])[0])
''',
    "file": r'''
print((lines("arch") or ["Mach-O 64-bit dynamically linked shared library arm64"])[0])
''',
    "id": r'''
if lines("root"):
    print(0)
else:
    os.execv("/usr/bin/id", ["id"] + sys.argv[1:])
''',
    "chflags": r'''
flag, paths = sys.argv[1], sys.argv[2:]
if flag == "-R":
    flag, paths = paths[0], paths[1:]
    for p in list(paths):
        if not os.path.exists(p):
            sys.exit(1)
        for d, dirs, files in os.walk(p):
            paths += [os.path.join(d, n) for n in dirs + files]
cur = set(lines("uchg"))
for p in paths:
    if not os.path.exists(p):
        sys.exit(1)
    cur.add(p) if flag == "uchg" else cur.discard(p)
open(T + "/fake/uchg", "w").write("".join(p + "\n" for p in sorted(cur)))
''',
    "chmod": r'''
args = sys.argv[1:]
rekursiv = args[:2] == ["-R", "-N"]
if rekursiv:
    args = args[1:]
paths = args[1:]
if rekursiv:
    for p in list(paths):
        for d, dirs, files in os.walk(p):
            paths += [os.path.join(d, n) for n in dirs + files]
if any(gesperrt(p) for p in paths):
    sys.exit(1)
if args[0] == "-N":
    rest = [l for l in lines("acl") if l.split("\t", 1)[0] not in paths]
    open(T + "/fake/acl", "w").write("".join(l + "\n" for l in rest))
else:
    os.execv("/usr/bin/chmod", ["chmod"] + sys.argv[1:])
''',
    "cp": r'''
import subprocess
dest = sys.argv[-1]
if gesperrt(dest, eintrag=True):
    sys.exit(1)
rc = subprocess.call(["/usr/bin/cp"] + [a for a in sys.argv[1:] if a != "-X"])
if rc == 0 and "-X" in sys.argv:
    # unguenstigster Fall: die neue Kopie traegt eine geerbte ACL
    open(T + "/fake/acl", "a").write(dest + "\tuser:teambuild inherited allow write\n")
sys.exit(rc)
''',
    "rm": r'''
if any(gesperrt(p, eintrag=True) for p in sys.argv[1:] if not p.startswith("-") and os.path.lexists(p)):
    sys.exit(1)
os.execv("/usr/bin/rm", ["rm"] + sys.argv[1:])
''',
    "open": "",
}

GODOT = r'''
import signal, socket, time
mode = (lines("godot_mode") or ["run"])[0]
json.dump({"argv": sys.argv, "env": dict(os.environ), "pid": os.getpid()}, open(T + "/fake/godot.json", "w"))
print("Assets: fake")
if mode == "exit":
    sys.exit(1)
if mode == "ignoreterm":
    signal.signal(signal.SIGTERM, signal.SIG_IGN)
if mode == "zk_appears":
    open(T + "/fake/ps", "a").write("  77 stefafn /Applications/Zero-K.app/Contents/MacOS/Zero-K\n")
# wie auf dem Mac erscheint auch das eigene Godot in der Prozessliste
open(T + "/fake/ps_godot", "w").write("%%d tester %%s\n" %% (os.getpid(), sys.argv[0]))
s = socket.socket()
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
if mode != "nolisten":
    s.bind(("127.0.0.1", %(PORT)d))
    s.listen(4)
end = time.time() + (2.5 if mode in ("closes", "fails", "killed") else 60)
# ohne Vorgabe wie ein Nutzer: die Simulation ohne Fenster endet nie selbst, also schliesst er das 3D-Fenster
nutzer = not lines("godot_mode") and (lines("spring_mode") or ["touches"]) == ["touches"]
while time.time() < end:
    time.sleep(0.1)
    if nutzer:
        try:
            if json.load(open(T + "/fake/spring.json"))["argv"][0].endswith("/spring-headless"):
                end, nutzer = time.time() + 2.5, False
        except (OSError, ValueError):
            pass
if mode == "fails":
    sys.exit(7)
if mode == "killed":
    os.kill(os.getpid(), signal.SIGKILL)
'''

SPRING = r'''
import signal, socket, time
mode = (lines("spring_mode") or ["auto"])[0]
headless = sys.argv[0].endswith("/spring-headless")
a = sys.argv[1:]
w = a[a.index("--write-dir") + 1]
json.dump({"argv": sys.argv, "env": dict(os.environ), "pid": os.getpid(), "cwd": os.getcwd(),
           "script": open(a[-1]).read()}, open(T + "/fake/spring.json", "w"))
if mode == "ignoreterm":
    signal.signal(signal.SIGTERM, signal.SIG_IGN)
log = open(w + "/infolog.txt", "w")
if mode == "silent":
    time.sleep(60)
if mode == "crash":
    log.write('Fatal: [ExitSpringProcess] errorMsg="Failed to load FontFile" \x1b[31m\n')
    sys.exit(21)
socket.create_connection(("127.0.0.1", %(PORT)d)).close()
log.write("ZKG Bridge: verbunden mit 127.0.0.1\n")
log.flush()
if mode == "with_godot":
    # beide enden zwischen zwei Abfragen der Startdatei
    time.sleep(0.5)
    g = json.load(open(T + "/fake/godot.json"))["pid"]
    os.kill(g, signal.SIGKILL)
    try:
        while open("/proc/%%d/stat" %% g).read().rsplit(")", 1)[1].split()[0] != "Z":
            time.sleep(0.01)
    except (FileNotFoundError, ProcessLookupError):
        pass
    sys.exit(0)
if (lines("spring_fontcache") or [""])[0]:
    # wie fontconfig 2.18.3: Cache der aktuellen Version plus relative Verknuepfungen fuer aeltere Versionen
    os.makedirs(w + "/fontcache", exist_ok=True)
    for h in ("b0a71e6bf6a8a1a908413a823d76e21f", "84c0f976e30e948e99073af70f4ae876"):
        name = h + "-le64.cache-"
        with open(w + "/fontcache/" + name + "12.NEW", "w") as f:
            f.write("cache")
        os.replace(w + "/fontcache/" + name + "12.NEW", w + "/fontcache/" + name + "12")
        for v in (9, 10, 11):
            if os.path.lexists(w + "/fontcache/" + name + str(v)):
                os.remove(w + "/fontcache/" + name + str(v))
            os.symlink(name + "12", w + "/fontcache/" + name + str(v))
if mode == "touches":
    open(os.path.join(a[a.index("--isolation-dir") + 1], "neu.txt"), "w").write("x")
if mode == "gameover":  # Zero-K's Autoquit widget ends the engine after game over
    with open(w + "/infolog.txt", "a") as f:
        f.write("[t=00:01:29][f=0001845] <autoquit> Autoquit sending quit command.\n")
# mit Fenster endet Zero-K nach kurzer Zeit wie durch den Nutzer; ohne Fenster nur mit "quit" oder "gameover"
time.sleep(2.5 if mode in ("quit", "gameover") or (not headless and mode in ("auto", "touches")) else 60)
'''


def write(path, text, mode=0o644):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as f:
        f.write(text)
    os.chmod(path, mode)


def sha(path):
    with open(path, "rb") as f:
        return hashlib.sha256(f.read()).hexdigest()


def alive(pid):
    try:
        with open("/proc/%d/stat" % pid) as f:
            return f.read().rsplit(")", 1)[1].split()[0] != "Z"
    except FileNotFoundError:
        return False


def tree(root):
    out = {}
    for d, _, files in os.walk(root):
        for n in files:
            out[os.path.relpath(os.path.join(d, n), root)] = sha(os.path.join(d, n))
    return out


class Base(unittest.TestCase):
    def setUp(self):
        self.T = tempfile.mkdtemp(prefix="zkg-spiel-")
        T = self.T
        old = os.umask(0o022)
        self.addCleanup(os.umask, old)
        self.addCleanup(self.cleanup)
        with socket.socket() as s:
            s.bind(("127.0.0.1", 0))
            self.port = s.getsockname()[1]
        self.home = T + "/home/Test Nutzer"
        self.hier = self.home + "/ZKG-Spiel"
        self.daten = self.hier + "/daten"
        self.share = T + "/share/zkg-gui"
        self.app = T + "/Applications/Zero-K.app"
        self.zk = self.home + "/Library/Application Support/Zero-K"
        os.makedirs(T + "/fake")
        os.makedirs(T + "/tmp")
        common = COMMON % {"T": T}
        for name, body in FAKES.items():
            write(T + "/bin/" + name, common + body, 0o755)
        self.godot = self.share + "/Godot.app/Contents/MacOS/Godot"
        write(self.godot, common + GODOT % {"PORT": self.port}, 0o755)
        write(self.app + "/Contents/MacOS/spring", common + SPRING % {"PORT": self.port}, 0o755)
        res = self.app + "/Contents/Resources"
        self.portbuild = res + "/port-build.json"
        write(self.portbuild, json.dumps({"app_version": "1", "engine_version": "2026.07.04"}, indent=2))
        write(res + "/fontconfig.conf", "x")
        os.makedirs(res + "/data/base")
        os.makedirs(res + "/data/fonts")
        os.makedirs(res + "/data/AI/Interfaces/C/0.1")
        self.ai = res + "/data/AI/Skirmish/1052188CircuitAINormal64/stable"
        write(self.ai + "/AIInfo.lua", "x")
        write(self.ai + "/libSkirmishAI.dylib", "x")
        write(self.zk + "/packages/p", "paket")
        self.index = hashlib.sha256(package(self.zk, GAME_FILES)).hexdigest()
        files = {"client/project.godot": "alter client", "client/main.gd": "alt",
                 "bridge/recoil/zkg_bridge.lua": "altes widget",
                 "assets-extern/abgeleitet/modelle/a.gltf": "modell",
                 "assets-extern/original/maps/red_comet/red_comet.sd7": "karte"}
        manifest = ""
        for rel, text in files.items():
            write(self.share + "/" + rel, text)
            manifest += "%s  %s\n" % (sha(self.share + "/" + rel), rel)
        write(self.share + "/zkg-manifest.sha256", manifest)
        os.makedirs(self.daten, mode=0o700)
        os.chmod(self.hier, 0o700)
        os.chmod(self.daten, 0o700)
        self.script = self.hier + "/zkg-spiel.command"
        self.prog = self.hier + "/programm"
        daten = {rel[len("assets-extern/"):]: text.encode() for rel, text in files.items()
                 if rel.startswith("assets-extern/")}
        self.programm = {"client/project.godot": b"projekt", "client/main.gd": b"code",
                         "bridge/recoil/zkg_bridge.lua": b"widget", "assets-extern/manifest.json": b"{}",
                         "assets-extern/.gdignore": b"", "daten.sha256": paket.liste(daten),
                         "assets-extern/original/zero-k-v1/unitpics/con.png": b"picture",
                         "assets-extern/abgeleitet/wrecks/w.gltf": b"wreck"}
        self.programm["paket.sha256"] = paket.liste(self.programm)
        for rel, data in self.programm.items():
            write(self.prog + "/" + rel, data.decode(), 0o600)
        self.engine = self.hier + "/engine"
        self.headless = self.engine + "/spring-headless"
        self.enginefiles = {"spring-headless": (common + SPRING % {"PORT": self.port}).encode(),
                            "lib/libstdc++.6.dylib": b"library", "COPYING": b"license",
                            "SOURCE.txt": b"engine, version 2026.07.04, test\n"}
        self.enginefiles["engine.sha256"] = paket.liste(self.enginefiles)
        for rel, data in self.enginefiles.items():
            write(self.engine + "/" + rel, data.decode(), 0o700 if rel == "spring-headless" else 0o600)
        self.match = {"game": {"name": "Zero-K v1.14.10.3", "archive": "packages/game.sdp", "sha256": self.index},
                      "map": {"name": "Red Comet", "archive": "maps/red_comet.sd7",
                              "sha256": hashlib.sha256(b"karte").hexdigest()},
                      "engine": {"version": "2026.07.04"}}
        self.packed = self.hier + "/content.json"
        self.save_match(bind=False)
        self.install_copy(self.script, sha(self.share + "/zkg-manifest.sha256"))
        self.fake("uchg", self.hier, self.script, self.prog, self.engine, self.packed)

    def save_match(self, text=None, path=None, bind=True):
        """Writes a match file. bind: the start file binds the packaged one, as if built with it."""
        path = path or self.packed
        if os.path.lexists(path):
            os.chmod(path, 0o600)
        write(path, json.dumps(self.match) if text is None else text, 0o400)
        if bind and path == self.packed:
            with open(self.script) as f:
                start, n = re.subn(r"(?m)^CONTENT_SUM=.*$", "CONTENT_SUM=" + sha(path), f.read())
            self.assertEqual(n, 1)
            os.chmod(self.script, 0o700)
            write(self.script, start, 0o500)

    def install_copy(self, dest, manifest_sum):
        with open(START) as f:
            text = f.read()
        # without a game folder (setup tests) the package will hold the test values
        match_sum = (sha(self.packed) if os.path.exists(self.packed)
                     else hashlib.sha256(json.dumps(self.match).encode()).hexdigest())
        subst = {"PATH": self.T + "/bin:/usr/bin:/bin:/usr/sbin:/sbin", "SHARE": self.share, "APP": self.app,
                 "MANIFEST_SUM": manifest_sum, "PAKET_SUM": hashlib.sha256(self.programm["paket.sha256"]).hexdigest(),
                 "ENGINE_SUM": hashlib.sha256(self.enginefiles["engine.sha256"]).hexdigest(),
                 "CONTENT_SUM": match_sum, "PORT": self.port, "HOSTPORT": 8452, "WARTE": 6, "NACHLAUF": 3, "GEDULD": 3}
        for k, v in subst.items():
            text, n = re.subn(r"(?m)^%s=.*$" % k, "%s=%s" % (k, v), text)
            self.assertEqual(n, 1, k)
        write(dest, text, 0o500)

    def cleanup(self):
        for name in ("godot.json", "spring.json"):
            j = self.json(name)
            if j and alive(j["pid"]):
                os.kill(j["pid"], signal.SIGKILL)
                self.fail("Prozess blieb zurueck: " + name)
        for d, dirs, files in os.walk(self.T):
            for n in dirs:
                if not os.path.islink(os.path.join(d, n)):
                    os.chmod(os.path.join(d, n), 0o700)
        shutil.rmtree(self.T)

    def fake(self, name, *rows):
        write(self.T + "/fake/" + name, "".join(r + "\n" for r in rows))

    def json(self, name):
        try:
            with open(self.T + "/fake/" + name) as f:
                return json.load(f)
        except (FileNotFoundError, ValueError):
            return None

    def env(self):
        return {"HOME": self.home, "USER": "tester", "LOGNAME": "tester", "TMPDIR": self.T + "/tmp",
                "PATH": "/usr/bin:/bin", "DYLD_INSERT_LIBRARIES": "/boese", "SPRING_WRITEDIR": "/boese",
                "BASH_ENV": self.T + "/boese.sh"}

    def popen(self, stdin=subprocess.DEVNULL):
        def reset():
            for s in (signal.SIGINT, signal.SIGQUIT, signal.SIGHUP, signal.SIGTERM):
                signal.signal(s, signal.SIG_DFL)
        write(self.T + "/boese.sh", "touch '%s/boese.lief'\n" % self.T)
        return subprocess.Popen([BASH, "-p", self.script], env=self.env(), stdin=stdin, stdout=subprocess.PIPE,
                                stderr=subprocess.STDOUT, text=True, errors="replace", preexec_fn=reset)

    def run_start(self, answers=None):
        """answers: what is typed into the Terminal; None: the input is closed."""
        p = self.popen() if answers is None else self.popen(stdin=subprocess.PIPE)
        out = p.communicate(answers, timeout=60)[0]
        return p.returncode, out

    def refused(self, text):
        rc, out = self.run_start()
        self.assertEqual(rc, 1, out)
        self.assertIn("ABBRUCH", out)
        self.assertIn(text, out)
        self.assertIsNone(self.json("godot.json"), out)
        self.assertIsNone(self.json("spring.json"), out)
        return out

    def wait_file(self, name):
        end = time.time() + 30
        while time.time() < end:
            j = self.json(name)
            if j:
                return j
            time.sleep(0.1)
        self.fail("kein " + name)


class Normalfall(Base):
    def test_spiel_ohne_fenster_endet_mit_dem_3d_fenster(self):
        # Standard: die Simulation endet nie selbst; auch nach Spielende beendet sie erst das 3D-Fenster.
        self.fake("godot_mode", "closes")
        self.fake("spring_mode", "wait")
        before = tree(self.zk)
        share_before = tree(self.share)
        rc, out = self.run_start()
        self.assertEqual(rc, 0, out)
        for text in ("Gegner: CircuitAI", "Spiel und 3D-Fenster sind verbunden", "in diesem Lauf: ja",
                     "geaenderte Eintraege: 0", "Fertig."):
            self.assertIn(text, out)
        self.assertNotIn("FEHLER", out)
        self.assertEqual(tree(self.zk), before)
        self.assertEqual(tree(self.share), share_before)
        s, g = self.json("spring.json"), self.json("godot.json")
        w = self.daten + "/zk-write"
        self.assertEqual(s["argv"], [self.headless, "--isolation-dir", self.zk, "--write-dir", w, "--config",
                                     w + "/springsettings-headless.cfg", self.daten + "/script.txt"])
        for text in ("Starte die Zero-K-Simulation ohne Fenster", "Es gibt kein Zero-K-Fenster",
                     "3D-Fenster wurde geschlossen."):
            self.assertIn(text, out)
        self.assertFalse(os.path.exists(w + "/springsettings.cfg"), "Fenstereinstellungen angelegt")
        res = self.app + "/Contents/Resources"
        self.assertEqual(s["env"]["SPRING_DATADIR"], self.zk + ":" + res + "/data")
        self.assertEqual(s["env"]["FONTCONFIG_FILE"], res + "/fontconfig.conf")
        self.assertEqual(s["env"]["XDG_CACHE_HOME"], w + "/cache")
        for e in (s["env"], g["env"]):
            for k in ("SPRING_WRITEDIR", "DYLD_INSERT_LIBRARIES", "BASH_ENV"):
                self.assertNotIn(k, e)
        self.assertFalse(os.path.exists(self.T + "/boese.lief"))
        stand = self.daten + "/stand/assets-extern"
        self.assertEqual(g["argv"][1:4], ["--print-fps", "--path", self.prog + "/client"])
        self.assertEqual(g["argv"][-2:], ["--", "--assets=" + stand])
        # icon and wreck model come from the program folder, next to map and model from the installed setup
        self.assertEqual(sorted(tree(stand)), ["abgeleitet/modelle/a.gltf", "abgeleitet/wrecks/w.gltf", "manifest.json",
                                               "original/maps/red_comet/red_comet.sd7",
                                               "original/zero-k-v1/unitpics/con.png"])
        self.assertEqual(tree(self.prog), {n: hashlib.sha256(v).hexdigest() for n, v in self.programm.items()})
        for text in ("StartPosType=2;", "GameStartDelay=15;", "MapName=Red Comet;", "GameType=Zero-K v1.14.10.3;",
                     "ShortName=1052188CircuitAINormal64;", "Version=stable;"):
            self.assertIn(text, s["script"])
        # mit StartPosType=2 bliebe das Spiel sonst im Vorspiel (protocol/PROTOCOL.md, startbox)
        self.assertNotIn("fixedstartpos", s["script"].lower())
        self.assertEqual(s["script"].count("{"), s["script"].count("}"))
        with open(w + "/maps/red_comet.sd7") as f:
            self.assertEqual(f.read(), "karte")
        with open(w + "/LuaUI/Widgets/zkg_bridge.lua") as f:
            self.assertEqual(f.read(), "widget")
        with open(w + "/LuaUI/Config/ZK_data.lua") as f:
            self.assertIn("useLocalWidgets = true", f.read())
        with open(w + "/springsettings-headless.cfg") as f:
            self.assertIn("LogFlushLevel = 0", f.read())
        self.assertFalse(os.path.exists(self.daten + "/lauf.lock"))
        logs = os.listdir(self.daten + "/logs")
        self.assertEqual(len(logs), 1)
        got = set(os.listdir(self.daten + "/logs/" + logs[0]))
        self.assertLessEqual({"start.log", "godot.log", "zero-k.log", "infolog.txt", "script.txt",
                              "startdatei.sha256", "zero-k-ordner-geaendert.txt"}, got)
        self.assertFalse(alive(g["pid"]))

    def test_memory_options_reach_the_3d_window(self):
        self.fake("godot_mode", "closes")
        self.fake("spring_mode", "wait")
        names = ("texture-compression", "shadow-16bit")
        for chosen in ((), names[:1], names[1:], names):
            with self.subTest(chosen=chosen):
                for n in names:
                    if os.path.exists(self.daten + "/" + n):
                        os.remove(self.daten + "/" + n)
                for n in chosen:
                    write(self.daten + "/" + n, "")
                for n in ("godot.json", "spring.json"):
                    if os.path.exists(self.T + "/fake/" + n):
                        os.remove(self.T + "/fake/" + n)
                rc, out = self.run_start()
                self.assertEqual(rc, 0, out)
                argv = self.json("godot.json")["argv"]
                self.assertEqual(argv[argv.index("--"):], ["--", "--assets=" + self.daten + "/stand/assets-extern"]
                                 + ["--%s=on" % n for n in chosen])
                self.assertEqual(out.count("3D window option:"), len(chosen), out)

    def test_fenstermodus(self):
        write(self.daten + "/zk-fenster", "")
        rc, out = self.run_start()
        self.assertEqual(rc, 0, out)
        for text in ("Starte Zero-K mit eigenem Fenster", "Zero-K wurde beendet (Code 0).", "Fertig."):
            self.assertIn(text, out)
        self.assertNotIn("FEHLER", out)
        self.assertNotIn("ohne Fenster", out)
        w = self.daten + "/zk-write"
        s = self.json("spring.json")
        self.assertEqual(s["argv"], [self.app + "/Contents/MacOS/spring", "--isolation-dir", self.zk, "--write-dir",
                                     w, "--config", w + "/springsettings.cfg", self.daten + "/script.txt"])
        with open(w + "/springsettings.cfg") as f:
            cfg = f.read()
        for text in ("Fullscreen = 0", "LogFlushLevel = 0"):
            self.assertIn(text, cfg)

    def test_fenstermodus_braucht_weder_engine_inhalt_noch_version(self):
        write(self.daten + "/zk-fenster", "")
        write(self.engine + "/lib/libstdc++.6.dylib", "anders", 0o600)
        write(self.portbuild, '{"engine_version": "2099.01.01"}')
        rc, out = self.run_start()
        self.assertEqual(rc, 0, out)

    def test_version_unlesbar_wird_gemeldet(self):
        os.remove(self.portbuild)
        rc, out = self.run_start()
        self.assertEqual(rc, 0, out)
        self.assertIn("Engine-Version von Zero-K.app ist nicht lesbar", out)

    def test_version_in_einer_zeile(self):
        write(self.portbuild, '{"engine_version":"2026.07.04","recoil_commit":"x"}')
        rc, out = self.run_start()
        self.assertEqual(rc, 0, out)
        self.assertNotIn("nicht lesbar", out)

    def waise(self, ppid=1, uid=None, path=None, ignore=False):
        code = "import signal,time\n" + ("signal.signal(signal.SIGTERM, signal.SIG_IGN)\n" if ignore else "")
        p = subprocess.Popen([sys.executable, "-I", "-c", code + "print(1, flush=True)\ntime.sleep(60)"],
                             stdout=subprocess.PIPE)
        self.addCleanup(p.stdout.close)
        self.addCleanup(p.wait)
        self.addCleanup(p.kill)
        p.stdout.readline()
        self.fake("ps_voll", "%d %d %d %s" % (p.pid, ppid, os.getuid() if uid is None else uid,
                                              path or self.headless))
        return p

    def test_verwaiste_simulation_wird_beendet(self):
        p = self.waise()
        rc, out = self.run_start()
        self.assertEqual(rc, 0, out)
        self.assertIn("frueheren Lauf rechnet noch (Prozess %d)" % p.pid, out)
        self.assertNotIn("hart beendet", out)
        self.assertEqual(p.wait(timeout=5), -signal.SIGTERM)

    def test_verwaiste_simulation_ignoriert_term(self):
        p = self.waise(ignore=True)
        rc, out = self.run_start()
        self.assertEqual(rc, 0, out)
        self.assertIn("Prozess %d reagiert nicht, wird hart beendet." % p.pid, out)
        self.assertEqual(p.wait(timeout=5), -signal.SIGKILL)

    def test_verwaiste_simulation_auch_im_fenstermodus(self):
        write(self.daten + "/zk-fenster", "")
        p = self.waise()
        rc, out = self.run_start()
        self.assertEqual(rc, 0, out)
        self.assertEqual(p.wait(timeout=5), -signal.SIGTERM)

    def test_fremde_simulation_bleibt_ohne_signal(self):
        # nicht verwaist, fremdes Konto, anderes Programm: nichts wird beendet, der Start bricht ab
        for case in ({"ppid": 4711}, {"uid": os.getuid() + 1},
                     {"path": self.app + "/Contents/MacOS/spring-headless"},
                     {"path": "/anderswo/ZKG-Spiel/engine/spring-headless"}):
            with self.subTest(case=case):
                p = self.waise(**case)
                out = self.refused("laeuft bereits")
                self.assertNotIn("frueheren Lauf", out)
                self.assertIsNone(p.poll(), "Prozess wurde beendet")
        p = self.waise(path=self.headless + "-alt")
        rc, out = self.run_start()
        self.assertEqual(rc, 0, out)
        self.assertIsNone(p.poll(), "Prozess wurde beendet")

    def test_zweiter_lauf_behaelt_einstellungen(self):
        write(self.daten + "/zk-fenster", "")
        self.assertEqual(self.run_start()[0], 0)
        cfg = self.daten + "/zk-write/springsettings.cfg"
        data = self.daten + "/zk-write/LuaUI/Config/ZK_data.lua"
        write(cfg, "Fullscreen = 1\n", 0o600)
        write(data, 'return { ["Local Widgets Config"] = {}, eigenes = 1 }\n', 0o600)
        rc, out = self.run_start()
        self.assertEqual(rc, 0, out)
        with open(cfg) as f:
            self.assertEqual(f.read(), "Fullscreen = 1\n")
        with open(data) as f:
            self.assertIn("eigenes", f.read())

    def test_aenderung_im_zero_k_ordner_wird_gemeldet(self):
        self.fake("spring_mode", "touches")
        rc, out = self.run_start()
        self.assertEqual(rc, 0, out)
        self.assertRegex(out, "geaenderte Eintraege: [1-9]")

    def cai(self, why):
        rc, out = self.run_start()
        self.assertEqual(rc, 0, out)
        self.assertIn(why, out)
        script = self.json("spring.json")["script"]
        self.assertIn("ShortName=CAI;", script)
        self.assertNotIn("Version=", script)

    def test_cai_wenn_bibliothek_fehlt(self):
        os.remove(self.ai + "/libSkirmishAI.dylib")
        self.cai("nicht gefunden")

    def test_cai_wenn_falsche_architektur(self):
        self.fake("arch", "Mach-O 64-bit dynamically linked shared library x86_64")
        self.cai("nicht gefunden")

    def test_cai_auf_wunsch(self):
        write(self.daten + "/bot-cai", "")
        self.cai("gewaehlt")

    def test_verwaiste_sperre(self):
        p = subprocess.Popen(["true"])
        p.wait()
        write(self.daten + "/lauf.lock/pid", "%d\n" % p.pid)
        os.chmod(self.daten + "/lauf.lock", 0o700)
        rc, out = self.run_start()
        self.assertEqual(rc, 0, out)

    def test_deny_acl_ist_zulaessig(self):
        self.fake("acl", self.hier + "\tgroup:everyone deny delete")
        rc, out = self.run_start()
        self.assertEqual(rc, 0, out)


class Ablehnung(Base):
    def nothing_written(self):
        self.assertEqual(os.listdir(self.daten), [])

    def running(self, row):
        other = subprocess.Popen(["sleep", "30"])
        self.addCleanup(other.wait)
        self.addCleanup(other.kill)
        self.fake("ps", "%d %s" % (other.pid, row))
        out = self.refused("laeuft bereits")
        self.assertIn("Prozess %d" % other.pid, out)
        self.assertIsNone(other.poll(), "fremder Prozess wurde beendet")
        self.nothing_written()

    def test_engine_ordner(self):
        lib = self.engine + "/lib/libstdc++.6.dylib"

        def kaputt(text):
            self.refused(text)
            self.assertEqual(os.listdir(self.daten), [])
        os.chmod(self.headless, 0o600)
        kaputt("nicht ausfuehrbar")
        os.chmod(self.headless, 0o700)
        write(lib, "anders", 0o600)
        kaputt("Pruefsummen weichen ab")
        os.remove(lib)
        kaputt("Pruefsummen weichen ab")
        write(lib, "library", 0o600)
        write(self.engine + "/lib/libSDL3.dylib", "boese", 0o600)
        kaputt("zusaetzliche oder fehlende Dateien")
        os.remove(self.engine + "/lib/libSDL3.dylib")
        os.chmod(lib, 0o620)
        kaputt("fremde oder unsichere Eintraege")
        os.chmod(lib, 0o600)
        os.symlink("/etc/hosts", self.engine + "/lib/x.dylib")
        kaputt("fremde oder unsichere Eintraege")
        os.remove(self.engine + "/lib/x.dylib")
        for p in (self.engine, lib):
            self.fake("acl", p + "\tuser:teambuild inherited allow add_file")
            kaputt("Zusatzrechte")
        self.fake("acl")
        self.fake("owner", self.engine + "\t503")
        kaputt("gehoert nicht dir")
        self.fake("owner")
        self.fake("find_fremd", lib)
        kaputt("fremde oder unsichere Eintraege")
        self.fake("find_fremd")
        self.fake("uchg", self.hier, self.script, self.prog, self.packed)
        kaputt("nicht gesperrt")
        self.fake("uchg", self.hier, self.script, self.prog, self.engine, self.packed)
        # andere Liste, in sich stimmig
        write(self.engine + "/engine.sha256", self.enginefiles["engine.sha256"].decode() + "\n", 0o600)
        kaputt("anderer Stand als diese Startdatei")
        os.remove(self.engine + "/engine.sha256")
        kaputt("Dateiliste fehlt")
        shutil.rmtree(self.engine)
        kaputt("fehlt oder ist eine Verknuepfung")

    def test_andere_engine_version(self):
        write(self.portbuild, '{\n  "engine_version": "2026.08.01"\n}')
        out = self.refused("Zero-K.app hat Engine 2026.08.01")
        self.assertIn("zk-fenster", out)
        self.assertEqual(os.listdir(self.daten), [])

    def test_zero_k_laeuft(self):
        self.running("stefafn /Applications/Zero-K.app/Contents/MacOS/Zero-K")

    def test_engine_anderes_konto(self):
        self.running("teambuild /irgendwo/mit leerzeichen/spring")

    def test_headless_laeuft(self):
        self.running("teambuild spring-headless")

    def test_programm_aus_app(self):
        self.running("stefafn %s/Contents/MacOS/anderes" % self.app)

    def test_testlauf_godot(self):
        self.running("stefafn " + self.godot)

    def test_langer_pfad_wird_nicht_gekuerzt(self):
        self.running("teambuild /Users/teambuild/zk-godot-test/branch/engine/recoil-2026.07.04/macos/spring-headless")

    def test_aehnlicher_name_ist_kein_treffer(self):
        self.fake("ps", "5 x /usr/libexec/springboard", "6 x /Applications/Godot.app/Contents/MacOS/Godot")
        rc, out = self.run_start()
        self.assertEqual(rc, 0, out)

    def test_prozessliste_unlesbar(self):
        self.fake("psfail", "1")
        self.refused("Prozessliste")

    def test_tcp_port_belegt(self):
        with socket.socket() as s:
            s.bind(("127.0.0.1", self.port))
            s.listen(1)
            self.refused("belegt")
        self.nothing_written()

    def test_udp_port_belegt(self):
        for row in ("udp4       0      0  127.0.0.1.8452         *.*", "udp46      0      0  *.8452    *.*"):
            self.fake("netstat", row)
            self.refused("8452")
        self.nothing_written()

    def test_mit_sudo(self):
        self.fake("root", "1")
        self.refused("ohne sudo")
        self.nothing_written()

    def test_nicht_gesperrt(self):
        all_ = (self.hier, self.script, self.prog, self.engine, self.packed)
        for rows in [()] + [tuple(p for p in all_ if p != missing) for missing in all_]:
            self.fake("uchg", *rows)
            self.refused("nicht gesperrt")
        self.nothing_written()

    def test_acl_auf_eigenen_orten(self):
        write(self.daten + "/x", "x")
        for p in (self.hier, self.script, self.daten, self.daten + "/x", self.prog, self.prog + "/client/main.gd",
                  self.engine, self.headless):
            self.fake("acl", p + "\tuser:teambuild inherited allow list,add_file")
            self.refused("Zusatzrechte")

    def test_fremder_eigentuemer(self):
        for p in (self.hier, self.script, self.daten, self.prog, self.engine):
            self.fake("owner", p + "\t503")
            self.refused("gehoert nicht dir")

    def test_schreibbar_fuer_andere(self):
        os.chmod(self.daten, 0o770)
        self.refused("schreibbar")

    def test_verknuepfung_im_spielordner(self):
        os.symlink("/etc", self.daten + "/zk-write")
        self.refused("Verknuepfungen")

    def test_datenordner_ist_verknuepfung(self):
        os.rmdir(self.daten)
        os.symlink(self.T + "/tmp", self.daten)
        self.refused("Verknuepfung")

    def test_aus_fremdem_ordner_gestartet(self):
        other = self.T + "/home/teambuild/start/zkg-spiel.command"
        os.makedirs(os.path.dirname(other))
        shutil.copy(self.script, other)
        self.script = other
        self.refused("fehlt")

    def programm_kaputt(self, text):
        self.refused(text)
        self.nothing_written()

    def test_programm_fehlt(self):
        shutil.rmtree(self.prog)
        self.programm_kaputt("fehlt oder ist eine Verknuepfung")

    def test_programm_veraendert(self):
        write(self.prog + "/client/main.gd", "anders", 0o600)
        self.programm_kaputt("Pruefsummen weichen ab")

    def test_programm_anderer_stand(self):
        with open(self.prog + "/paket.sha256", "a") as f:
            f.write("\n")
        self.programm_kaputt("anderer Stand als diese Startdatei")

    def test_programm_zusaetzliche_datei(self):
        write(self.prog + "/client/override.cfg", "boese", 0o600)
        self.programm_kaputt("zusaetzliche oder fehlende Dateien")

    def test_programm_ds_store_stoert_nicht(self):
        write(self.prog + "/client/.DS_Store", "x", 0o600)
        self.assertEqual(self.run_start()[0], 0)

    def test_programm_verknuepfung(self):
        os.symlink("/etc/hosts", self.prog + "/client/x.gd")
        self.programm_kaputt("fremde oder unsichere Eintraege")

    def test_programm_schreibbar(self):
        os.chmod(self.prog + "/client/main.gd", 0o620)
        self.programm_kaputt("fremde oder unsichere Eintraege")

    def test_daten_passen_nicht(self):
        # Testaufbau in sich stimmig, aber andere Grafikdaten als die vom Paket gebundenen
        rel = "assets-extern/abgeleitet/modelle/a.gltf"
        old = sha(self.share + "/" + rel)
        write(self.share + "/" + rel, "neues modell")
        m = self.share + "/zkg-manifest.sha256"
        with open(m) as f:
            text = f.read().replace(old, sha(self.share + "/" + rel))
        write(m, text)
        os.chmod(self.script, 0o700)
        self.fake("uchg")
        self.install_copy(self.script + ".neu", sha(m))
        os.replace(self.script + ".neu", self.script)
        self.fake("uchg", self.hier, self.script, self.prog, self.engine, self.packed)
        self.refused("Grafikdaten passen nicht")
        self.assertFalse(os.path.exists(self.daten + "/lauf.lock"))

    def test_baum_veraendert(self):
        write(self.share + "/client/main.gd", "anders")
        self.refused("Pruefsummen weichen ab")

    def test_anderer_stand(self):
        with open(self.share + "/zkg-manifest.sha256", "a") as f:
            f.write("\n")
        self.refused("anderer Stand")

    def test_baum_eigentuemer(self):
        for p in (self.share, os.path.dirname(self.share)):
            self.fake("owner", p + "\t501")
            self.refused("gehoert nicht root")

    def test_baum_schreibbar(self):
        os.chmod(self.share + "/client/main.gd", 0o666)
        self.refused("unsichere Rechte")

    def test_baum_acl(self):
        for p in (self.share, self.share + "/client/main.gd"):
            self.fake("acl", p + "\tuser:teambuild allow add_file")
            self.refused("Zusatzrechte")

    def test_baum_fehlt(self):
        shutil.rmtree(self.share)
        self.refused("fehlt oder ist veraendert")

    def test_signatur(self):
        self.fake("codesign_fail", "1")
        self.refused("Signatur ungueltig")

    def test_signatur_anderer_herausgeber(self):
        self.fake("team", "ABCDEFGHIJ")
        self.refused("anderem Herausgeber")

    def test_engine_fehlt(self):
        os.remove(self.app + "/Contents/MacOS/spring")
        self.refused("Zero-K fehlt")

    def test_grunddaten_fehlen(self):
        os.rmdir(self.app + "/Contents/Resources/data/fonts")
        self.refused("Grunddaten")

    def test_fontconfig_fehlt(self):
        os.remove(self.app + "/Contents/Resources/fontconfig.conf")
        self.refused("fontconfig.conf")

    def test_zero_k_ordner_fehlt(self):
        shutil.rmtree(self.zk)
        self.refused("Datenordner fehlt")

    def test_laeuft_schon_selbst(self):
        other = subprocess.Popen(["sleep", "30"])
        self.addCleanup(other.wait)
        self.addCleanup(other.kill)
        write(self.daten + "/lauf.lock/pid", "%d\n" % other.pid)
        os.chmod(self.daten + "/lauf.lock", 0o700)
        self.refused("laeuft bereits")
        self.assertIsNone(other.poll())
        self.assertTrue(os.path.exists(self.daten + "/lauf.lock/pid"), "fremde Sperre entfernt")


HASH = "b0a71e6bf6a8a1a908413a823d76e21f"
ANDERER = "84c0f976e30e948e99073af70f4ae876"
NEU12 = HASH + "-le64.cache-12"


class Fontcache(Base):
    """ZKG-75: nur die Versions-Verknuepfungen von fontconfig in zk-write/fontcache sind erlaubt."""

    def setUp(self):
        super().setUp()
        self.fc = self.daten + "/zk-write/fontcache"
        self.aussen = self.home + "/aussen"
        write(self.aussen + "/" + NEU12, "unberuehrt")

    def bestand(self):
        for d in (self.daten + "/zk-write", self.fc):
            os.makedirs(d, mode=0o700, exist_ok=True)
        write(self.fc + "/" + NEU12, "cache", 0o600)
        write(self.fc + "/CACHEDIR.TAG", "tag", 0o600)

    def links(self):
        return {n: os.readlink(self.fc + "/" + n) for n in os.listdir(self.fc) if os.path.islink(self.fc + "/" + n)}

    def test_erster_und_zweiter_start(self):
        self.fake("spring_fontcache", "ja")
        rc, out = self.run_start()
        self.assertEqual(rc, 0, out)
        vorher = self.links()
        self.assertEqual(len(vorher), 6)
        os.remove(self.T + "/fake/spring.json")
        rc, out = self.run_start()
        self.assertEqual(rc, 0, out)
        self.assertIsNotNone(self.json("spring.json"), out)
        self.assertEqual(self.links(), vorher)

    def test_vorhandener_cache(self):
        self.bestand()
        for v in (9, 10, 11):
            os.symlink(NEU12, "%s/%s-le64.cache-%d" % (self.fc, HASH, v))
        # Kette (aeltere Verknuepfung auf eine juengere) und fehlendes Ziel bleiben im Ordner
        os.symlink(HASH + "-le64.cache-11", self.fc + "/" + HASH + "-le64.cache-8")
        os.symlink(ANDERER + "-le64.cache-12", self.fc + "/" + ANDERER + "-le64.cache-9")
        rc, out = self.run_start()
        self.assertEqual(rc, 0, out)

    def abgelehnt(self, link, ziel):
        os.symlink(ziel, link)
        try:
            self.assertIn(os.path.basename(link), self.refused("Verknuepfungen"))
            self.assertEqual(os.readlink(link), ziel)
        finally:
            os.remove(link)

    def test_boese_ziele(self):
        self.bestand()
        os.mkdir(self.fc + "/sub", 0o700)
        link = self.fc + "/" + HASH + "-le64.cache-9"
        for ziel in (self.aussen + "/" + NEU12, self.fc + "/" + NEU12, "../../../../aussen/" + NEU12,
                     "../fontcache/" + NEU12, "./" + NEU12, "sub/" + NEU12, NEU12 + "/", NEU12 + "/..", "..", ".",
                     NEU12 + "\n", NEU12 + "\n/x", "x" + NEU12, NEU12 + ".NEW", HASH + "-le64.cache-",
                     ANDERER + "-le64.cache-12", HASH + "-le32d8.cache-12", "CACHEDIR.TAG"):
            with self.subTest(ziel=ziel):
                self.abgelehnt(link, ziel)
        self.assertEqual(tree(self.aussen), {NEU12: sha(self.aussen + "/" + NEU12)})
        self.assertFalse(os.path.exists(self.daten + "/lauf.lock"))

    def test_boese_namen_und_orte(self):
        self.bestand()
        os.mkdir(self.fc + "/sub", 0o700)
        os.mkdir(self.daten + "/zk-write/cache", 0o700)
        n = HASH + "-le64.cache-9"
        # .NEW, .LCK und .TMP-* beschreibt fontconfig: dort nie eine Verknuepfung durchlassen
        namen = [NEU12 + ".NEW", NEU12 + ".LCK", NEU12 + ".TMP-abc123", "CACHEDIR.TAG.x", "x" + n, n + "x",
                 n + "\n", HASH[1:] + "-le64.cache-9", HASH.upper() + "-le64.cache-9", HASH + "-le64.cache-"]
        orte = [self.fc + "/" + x for x in namen]
        orte += [d + "/" + n for d in (self.daten, self.daten + "/zk-write", self.daten + "/zk-write/cache",
                                       self.fc + "/sub")]
        for link in orte:
            with self.subTest(link=link):
                self.abgelehnt(link, NEU12)

    def test_fontcache_ist_verknuepfung(self):
        os.makedirs(self.daten + "/zk-write", mode=0o700)
        os.symlink(self.aussen, self.fc)
        self.refused("Verknuepfungen")

    def test_erlaubte_verdeckt_boese_nicht(self):
        self.bestand()
        os.symlink(NEU12, self.fc + "/" + HASH + "-le64.cache-9")
        os.symlink(self.aussen + "/" + NEU12, self.fc + "/" + HASH + "-le64.cache-10")
        out = self.refused("cache-10")
        self.assertNotIn("cache-9", out)

    def test_fremder_eigentuemer(self):
        self.bestand()
        link = self.fc + "/" + HASH + "-le64.cache-9"
        os.symlink(NEU12, link)
        for p in (link, self.fc + "/" + NEU12):
            with self.subTest(p=p):
                self.fake("find_fremd", p)
                self.refused(os.path.basename(p))


class Ende(Base):
    def finished(self):
        for name in ("godot.json", "spring.json"):
            j = self.json(name)
            if j:
                self.assertFalse(alive(j["pid"]), name)
        self.assertFalse(os.path.exists(self.daten + "/lauf.lock"))

    def failing_godot(self, mode, text):
        self.fake("godot_mode", mode)
        rc, out = self.run_start()
        self.assertEqual(rc, 1, out)
        self.assertIn(text, out)
        self.assertIsNone(self.json("spring.json"), out)
        self.finished()

    def test_godot_bricht_ab(self):
        self.failing_godot("exit", "sofort beendet")

    def test_godot_lauscht_nicht(self):
        self.failing_godot("nolisten", "wartet nach")

    def test_zero_k_erscheint_waehrend_start(self):
        self.failing_godot("zk_appears", "Inzwischen laeuft Zero-K")

    def test_simulation_endet_von_selbst(self):
        # ohne Fenster beendet sie niemand von Hand: auch Code 0 ist ein Fehler
        self.fake("spring_mode", "quit")
        rc, out = self.run_start()
        self.assertEqual(rc, 1, out)
        self.assertIn("FEHLER: Die Zero-K-Simulation hat sich selbst beendet (Code 0)", out)
        self.assertIn("zk-fenster", out)
        self.finished()

    def test_simulation_endet_nach_spielende(self):
        self.fake("spring_mode", "gameover")
        rc, out = self.run_start()
        self.assertEqual(rc, 0, out)
        self.assertIn("Das Spiel ist vorbei", out)
        self.assertNotIn("FEHLER", out)
        self.assertIn("Beende das 3D-Fenster", out)
        self.finished()

    def test_hinweis_ohne_verbindung(self):
        self.fake("spring_mode", "silent")
        p = self.popen()
        self.wait_file("spring.json")
        time.sleep(7)
        p.send_signal(signal.SIGINT)
        out = p.communicate(timeout=40)[0]
        self.assertEqual(out.count("Noch keine Verbindung nach 3 s"), 1, out)
        self.assertIn("Beende die Zero-K-Simulation", out)
        self.assertIn("in diesem Lauf: nein", out)
        self.finished()

    def test_fenstermodus_control_c(self):
        write(self.daten + "/zk-fenster", "")
        self.fake("spring_mode", "wait")
        p = self.popen()
        self.wait_file("spring.json")
        p.send_signal(signal.SIGINT)
        out = p.communicate(timeout=40)[0]
        self.assertEqual(p.returncode, 130, out)
        self.assertIn("Beende Zero-K ...", out)
        self.finished()

    def test_engine_absturz(self):
        self.fake("spring_mode", "crash")
        rc, out = self.run_start()
        self.assertEqual(rc, 1, out)
        self.assertIn("Code 21", out)
        self.assertIn("Failed to load FontFile", out)
        self.assertNotIn("\x1b", out)
        self.assertIn("in diesem Lauf: nein", out)
        self.finished()

    def test_3d_fenster_geschlossen(self):
        self.fake("godot_mode", "closes")
        self.fake("spring_mode", "wait")
        rc, out = self.run_start()
        self.assertEqual(rc, 0, out)
        self.assertIn("3D-Fenster wurde geschlossen.", out)
        self.assertNotIn("FEHLER", out)
        self.finished()

    def godot_crash(self, godot, spring, code):
        self.fake("godot_mode", godot)
        self.fake("spring_mode", spring)
        rc, out = self.run_start()
        self.assertEqual(rc, 1, out)
        self.assertIn("FEHLER: Das 3D-Fenster ist abgestuerzt", out)
        self.assertIn("(Code %d)" % code, out)
        self.assertIn("godot.log", out)
        self.assertNotIn("wurde geschlossen", out)
        self.assertIn("Fertig.", out)
        self.finished()
        return out

    def test_3d_fenster_fehlercode(self):
        self.godot_crash("fails", "wait", 7)

    def test_3d_fenster_absturz_durch_signal(self):
        self.godot_crash("killed", "wait", 137)

    def test_beide_enden_gleichzeitig(self):
        self.assertIn("Zero-K-Simulation hat sich selbst beendet (Code 0)", self.godot_crash("run", "with_godot", 137))

    def has_text(self, path, text):
        if not os.path.exists(path):
            return False
        with open(path) as f:
            return text in f.read()

    def signal_case(self, sig, spring="wait", godot="run", hard=False):
        self.fake("spring_mode", spring)
        self.fake("godot_mode", godot)
        other = subprocess.Popen(["sleep", "30"])
        self.addCleanup(other.wait)
        self.addCleanup(other.kill)
        p = self.popen()
        self.wait_file("spring.json")
        end = time.time() + 20
        while not self.has_text(self.daten + "/zk-write/infolog.txt", "verbunden"):
            self.assertLess(time.time(), end)
            time.sleep(0.1)
        p.send_signal(sig)
        out = p.communicate(timeout=40)[0]
        self.assertEqual(p.returncode, 130, out)
        self.assertEqual("hart beendet" in out, hard, out)
        self.assertEqual(out.count("in diesem Lauf: ja"), 1, out)
        self.assertIn("Fertig.", out)
        self.assertIn("geaenderte Eintraege: 0", out)
        logs = self.daten + "/logs/" + os.listdir(self.daten + "/logs")[0]
        with open(logs + "/infolog.txt") as f:
            self.assertIn("ZKG Bridge: verbunden", f.read())
        self.assertIsNone(other.poll())
        self.finished()

    def test_control_c(self):
        self.signal_case(signal.SIGINT)

    def test_terminal_geschlossen(self):
        self.signal_case(signal.SIGHUP)

    def test_term(self):
        self.signal_case(signal.SIGTERM)

    def test_engine_ignoriert_term(self):
        self.signal_case(signal.SIGTERM, spring="ignoreterm", hard=True)

    def test_godot_ignoriert_term(self):
        self.signal_case(signal.SIGINT, godot="ignoreterm", hard=True)

    def test_terminal_weg_ausgabe_bricht(self):
        self.fake("spring_mode", "wait")
        p = self.popen()
        self.wait_file("spring.json")
        p.stdout.close()
        p.send_signal(signal.SIGHUP)
        p.wait(timeout=40)
        self.finished()


class Inhalt(Base):
    """ZKG-166: the start file refuses other Zero-K content before it writes or starts anything."""

    def differs(self, *texts):
        before = tree(self.hier), tree(self.zk)
        out = self.refused("The Zero-K content on this Mac differs")
        for text in texts + ("Please send this message to the team.",):
            self.assertIn(text, out)
        self.assertNotIn("Zero-K content OK", out)
        self.assertEqual((tree(self.hier), tree(self.zk)), before)
        self.assertEqual(os.listdir(self.daten), [] if not os.path.exists(self.daten + "/zk-fenster")
                         else ["zk-fenster"])
        return out

    def python_refuses(self):
        """The same game folder is refused by the rules of launcher/content_check.py."""
        expected = dict(self.match, game=dict(self.match["game"], sha256=self.index))
        write(self.zk + "/maps/red_comet.sd7", "karte")
        try:
            with self.assertRaises(content_check.Refused):
                content_check.check(expected, self.app, [self.zk], env={"HOME": self.T + "/leer"})
        finally:
            os.remove(self.zk + "/maps/red_comet.sd7")

    def new_index(self, raw):
        with open(self.zk + "/packages/game.sdp", "wb") as f:
            f.write(raw)
        self.index = hashlib.sha256(raw).hexdigest()
        self.match["game"]["sha256"] = self.index
        self.save_match()

    def test_matching_content_with_further_archives(self):
        # a normal Zero-K folder: other maps, other game versions and an identical copy of the map
        write(self.zk + "/maps/other.sd7", "x")
        write(self.zk + "/packages/newer.sdp", "x")
        write(self.zk + "/maps/red_comet.sd7", "karte")
        rc, out = self.run_start()
        self.assertEqual(rc, 0, out)
        self.assertIn("Zero-K content OK: Zero-K v1.14.10.3 (2 files) and the map Red Comet.", out)

    def test_game_missing(self):
        os.remove(self.zk + "/packages/game.sdp")
        self.differs("Game: Zero-K v1.14.10.3 is not installed", "/packages/game.sdp")

    def test_index_differs(self):
        package(self.zk, dict(GAME_FILES, **{"units/a.lua": b"unit b"}))
        self.differs("Game: checksum of ", "Expected sha256 " + self.index)

    def test_window_mode_is_checked_too(self):
        write(self.daten + "/zk-fenster", "")
        os.remove(self.zk + "/packages/game.sdp")
        self.differs("is not installed")

    def test_pool_file_other_missing_or_damaged(self):
        path = pool_path(self.zk, b"unit a")
        packed = gzip.compress(b"unit a")
        cases = [(gzip.compress(data), "has other content") for data in (b"unit b", b"unit a longer", b"unit", b"")]
        # not gzip at all (even with the right bytes), cut off, damaged, followed by a second member, absent
        cases += [(data, "not readable") for data in (b"unit a", packed[:-5],
                                                      packed[:10] + b"\xff" * 8 + packed[18:], None)]
        cases.append((packed + gzip.compress(b"more"), "has other content"))
        for data, reason in cases:
            with self.subTest(data=data):
                if data is None:
                    os.remove(path)
                else:
                    with open(path, "wb") as f:
                        f.write(data)
                self.python_refuses()
                self.differs("units/a.lua: pool file ", reason, "code 1")

    def test_pool_file_cut_extended_or_wrong_gzip_trailer(self):
        # ZKG-171: the unpacked bytes are right in several of these, only the gzip file itself is not
        path = pool_path(self.zk, b"unit a")
        packed = gzip.compress(b"unit a")
        cases = [("cut %d" % n, packed[:-n]) for n in range(1, 10)]  # trailer: CRC32 and length, 4 bytes each
        cases += [("wrong " + name, packed[:at] + bytes([packed[at] ^ 1]) + packed[at + 1:])
                  for name, at in (("CRC32", -8), ("length", -1))]
        cases += [("appended " + name, packed + tail) for name, tail in
                  (("byte", b"x"), ("text", b"x" * 40), ("header", packed[:10]), ("cut member", packed[:-8]))]
        mode = os.stat(self.daten).st_mode

        def clear():  # a wrongly accepted case starts the game; the next case must not see its traces
            shutil.rmtree(self.daten)
            os.mkdir(self.daten)
            os.chmod(self.daten, mode)
            for log in ("godot.json", "spring.json"):
                if os.path.exists(self.T + "/fake/" + log):
                    os.remove(self.T + "/fake/" + log)

        for name, data in cases:
            with self.subTest(name):
                clear()
                with open(path, "wb") as f:
                    f.write(data)
                self.python_refuses()
                self.differs("units/a.lua: pool file ", "not readable", "code 1")
        with self.subTest("appended zero bytes"):  # Python's gzip accepts this padding, the start file does not
            clear()
            with open(path, "wb") as f:
                f.write(packed + bytes(16))
            self.differs("units/a.lua: pool file ", "not readable", "code 1")

    def test_size_in_the_index_differs(self):
        for error in (1, -1):
            with self.subTest(error):
                package(self.zk, GAME_FILES, error)
                with open(self.zk + "/packages/game.sdp", "rb") as f:
                    self.new_index(f.read())
                self.python_refuses()
                self.differs("modinfo.lua: pool file ", "has other content")

    def test_at_most_three_files_are_named(self):
        files = {"f%d" % i: b"data %d" % i for i in range(5)}
        self.new_index(package(self.zk, files))
        shutil.rmtree(self.zk + "/pool")
        out = self.differs("f2: pool file")
        self.assertEqual(out.count("not readable"), 3, out)

    def test_broken_index_with_expected_checksum(self):
        good = gzip.compress(b"\x01a" + hashlib.md5(b"").digest() + bytes(8))
        for raw, reason in ((b"no gzip", "index not readable"), (good[:-6], "index not readable"),
                            (good[:-8], "index not readable"),
                            (good[:-8] + bytes([good[-8] ^ 1]) + good[-7:], "index not readable"),
                            (gzip.compress(b""), "index not readable"), (gzip.compress(b"\x05ab"), "index cut off"),
                            (gzip.compress(bytes(16 * 1024 * 1024 + 1)), "index not readable")):
            with self.subTest(reason=reason, size=len(raw)):
                self.new_index(raw)
                self.python_refuses()
                self.differs(reason)

    def test_check_that_cannot_run_or_says_nothing_refuses(self):
        for body, code in (("exit 0", 0), ("echo OK 0", 0), ("echo OK 2; exit 9", 9), ("exit 127", 127)):
            with self.subTest(body):
                # only the pool check is replaced; the match file is read by the real perl
                write(self.T + "/bin/perl", '#!/bin/sh\ncase "$4" in */pool) %s ;; esac\nexec /usr/bin/perl "$@"\n' % body,
                      0o755)
                self.differs("check ended with code %d" % code)

    def test_environment_does_not_reach_the_check(self):
        old = self.env
        self.env = lambda: dict(old(), PERL5OPT="-Mnot_there", PERL5LIB="/boese")
        write(self.T + "/bin/perl", '#!/bin/sh\n[ -z "$PERL5OPT$PERL5LIB" ] || exit 9\nexec /usr/bin/perl "$@"\n',
              0o755)
        # shasum is a Perl script and inherits the environment (unchanged by ZKG-166), so it is shielded here
        write(self.T + "/bin/shasum", '#!/bin/sh\nunset PERL5OPT PERL5LIB\nexec /usr/bin/shasum "$@"\n', 0o755)
        rc, out = self.run_start()
        self.assertEqual(rc, 0, out)

    def test_map_copy_differs(self):
        for path in (self.zk + "/maps/red_comet.sd7", self.app + "/Contents/Resources/data/maps/red_comet.sd7"):
            with self.subTest(path):
                write(path, "andere karte")
                self.differs("Map: checksum of %s differs" % path)
                os.remove(path)
                os.symlink(self.T + "/nirgends", path)
                out = self.refused("Map: checksum of %s differs" % path)  # differs() cannot list a dangling link
                self.assertIn("found nothing (file not readable)", out)
                os.remove(path)

    def test_map_of_the_test_setup_differs_from_the_expected_map(self):
        self.match["map"]["sha256"] = "0" * 64
        self.save_match()
        self.differs("Map: checksum of %s/assets-extern/" % self.share)


def match_cases():
    """(description, change of the match file's data) that must be refused."""
    def put(kind, key, value):
        return lambda m: m[kind].__setitem__(key, value)
    cases = []
    for kind in ("game", "map"):
        folder, ending = ("packages", "sdp") if kind == "game" else ("maps", "sd7")
        for bad in ("a;b", "a}", "{a", "[a]", "a$b", "$(touch x)", "a`b`", 'a"b', "a'b", "a\\b", "a\nMapName=x", "a\tb",
                    "a/b", "a//b", "a=b", "a*", "a?", "a|b", "a&b", "a<b", "a>b", "a#", "a!", " a", "a ", "-a", ".a",
                    "ä", "a\x00", "x" * 81, "", 1, True, None, ["a"]):
            cases.append(("%s name %r" % (kind, bad), put(kind, "name", bad)))
        for bad in ("x.%s" % ending, "%s/../x.%s" % (folder, ending), "%s/sub/x.%s" % (folder, ending),
                    "/%s/x.%s" % (folder, ending), "%s//x.%s" % (folder, ending), "%s/.x.%s" % (folder, ending),
                    "%s/-x.%s" % (folder, ending), "%s/a b.%s" % (folder, ending), "%s/a;b.%s" % (folder, ending),
                    "%s/a$b.%s" % (folder, ending), "%s/a*.%s" % (folder, ending), "%s/a:b.%s" % (folder, ending),
                    "%s/x.%s\n" % (folder, ending), "%s/x.%s/y" % (folder, ending), "%s/x.sdd" % folder,
                    "games/x.%s" % ending, "%s/%s.%s" % (folder, "x" * 97, ending), "", 1, None):
            cases.append(("%s archive %r" % (kind, bad), put(kind, "archive", bad)))
        for bad in ("a" * 63, "a" * 65, "A" * 64, "g" * 64, "a" * 64 + "\n", "", 1, None):
            cases.append(("%s sha256 %r" % (kind, bad), put(kind, "sha256", bad)))
        cases += [("%s extra key" % kind, put(kind, "extra", "x")), (kind + " not an object", lambda m, k=kind: m.__setitem__(k, "x")),
                  (kind + " missing", lambda m, k=kind: m.pop(k)), (kind + " without name", lambda m, k=kind: m[k].pop("name"))]
    for bad in ("2026.7.4", "2026.07.4", "2026.07.041", "12026.07.04", "2026-07-04", "2026.07.04 ", "2026.07.04\n",
                "2026.07.04;x", "$(id)", "", 2026, None):
        cases.append(("engine version %r" % (bad,), put("engine", "version", bad)))
    cases += [("engine extra key", put("engine", "path", "x")), ("engine missing", lambda m: m.pop("engine")),
              ("engine empty", lambda m: m.__setitem__("engine", {})), ("extra entry", lambda m: m.__setitem__("x", {}))]
    return cases


def match_texts(good):
    """(description, text of a match file) that must be refused although a tolerant reader would get good values."""
    text = json.dumps(good)
    return [("empty", ""), ("cut off", text[:-1]), ("followed by more", text + " x"), ("two documents", text + text),
            ("a list", "[%s]" % text), ("byte order mark", "﻿" + text), ("not ASCII", text[:-1] + ', "ä": 1}'),
            ("control byte", text + "\x0c"), ("too large", text + " " * 65536),
            ("game twice", text[:-1] + ', "game": %s}' % json.dumps(good["game"])),
            ("name twice", text.replace('"name": ', '"name": "x;", "name": ', 1)),
            ("version twice", text.replace('"version": ', '"version": "2026.07.04", "version": '))]


def other_map_cases(default):
    """(what, value of "other_maps") that both readers refuse."""
    good = {"name": "Second", "archive": "maps/second.sd7", "sha256": "1" * 64}
    return [("empty list", []), ("not a list", good), ("null", None), ("text entry", ["x"]),
            ("64 entries", [dict(good, name="M%d" % i, archive="maps/m%d.sd7" % i) for i in range(64)]),
            ("extra key", [dict(good, x="y")]), ("missing key", [{"name": "Second"}]),
            ("bad name", [dict(good, name="x;")]), ("package folder", [dict(good, archive="packages/s.sdp")]),
            ("folder", [dict(good, archive="maps/../s.sd7")]), ("short sum", [dict(good, sha256="1")]),
            ("default's name", [dict(good, name=default["name"])]),
            ("default's file", [dict(good, archive=default["archive"].replace("red", "RED"))]),
            ("name twice", [good, dict(good, archive="maps/b.sd7")]),
            ("file twice", [good, dict(good, name="B", archive="maps/SECOND.sd7")])]


class Partie(Base):
    """ZKG-167: game, map and engine version come from the match file."""

    def other_match(self):
        """Another game, map and engine version, with their files."""
        self.match = {"game": {"name": "Own Game 0.1 (test)", "archive": "packages/own.sdp", "sha256": ""},
                      "map": {"name": "Other_Map v2+", "archive": "maps/other-map_v2.sdz",
                              "sha256": hashlib.sha256(b"other map").hexdigest()},
                      "engine": {"version": "2027.01.09"}}
        os.rename(self.zk + "/packages/game.sdp", self.zk + "/packages/own.sdp")
        self.match["game"]["sha256"] = self.index
        write(self.zk + "/maps/other-map_v2.sdz", "other map")
        self.enginefiles["SOURCE.txt"] = b"engine, version 2027.01.09, test\n"
        del self.enginefiles["engine.sha256"]
        self.enginefiles["engine.sha256"] = paket.liste(self.enginefiles)
        for name in ("SOURCE.txt", "engine.sha256"):
            write(self.engine + "/" + name, self.enginefiles[name].decode(), 0o600)
        os.chmod(self.script, 0o700)
        self.install_copy(self.script, sha(self.share + "/zkg-manifest.sha256"))
        write(self.portbuild, '{"engine_version": "2027.01.09"}')

    def played(self, answers=None):
        self.fake("godot_mode", "closes")
        self.fake("spring_mode", "wait")
        rc, out = self.run_start(answers)
        self.assertEqual(rc, 0, out)
        with open(self.daten + "/script.txt") as f:
            return out, f.read()

    def test_other_game_map_and_engine_by_the_file(self):
        self.other_match()
        self.save_match()
        write(self.daten + "/zk-write/maps/red_comet.sd7", "karte", 0o600)
        out, script = self.played()
        self.assertIn("  GameType=Own Game 0.1 (test);\n  MapName=Other_Map v2+;\n", script)
        self.assertIn("Zero-K content OK: Own Game 0.1 (test) (2 files) and the map Other_Map v2+.", out)
        self.assertIn("Match file: " + self.packed, out)
        maps = self.daten + "/zk-write/maps"
        self.assertEqual(os.listdir(maps), ["other-map_v2.sdz"])
        self.assertEqual(sha(maps + "/other-map_v2.sdz"), self.match["map"]["sha256"])

    def test_file_in_the_game_folder_has_no_effect(self):
        # a complete, valid other match whose files are installed, writable for everyone
        write(self.zk + "/maps/planted.sd7", "planted map")
        shutil.copyfile(self.zk + "/packages/game.sdp", self.zk + "/packages/planted.sdp")
        planted = {"game": {"name": "Planted Game", "archive": "packages/planted.sdp", "sha256": self.index},
                   "map": {"name": "Planted Map", "archive": "maps/planted.sd7",
                           "sha256": hashlib.sha256(b"planted map").hexdigest()},
                   "engine": self.match["engine"]}
        own = self.daten + "/match.json"
        write(own, json.dumps(planted), 0o666)
        out, script = self.played()
        self.assertIn("Match file: " + self.packed, out)
        self.assertNotIn("Planted", out)
        self.assertIn("  GameType=Zero-K v1.14.10.3;\n  MapName=Red Comet;\n", script)
        self.assertEqual(os.listdir(self.daten + "/zk-write/maps"), ["red_comet.sd7"])
        logs = self.daten + "/logs"
        with open("%s/%s/match.json" % (logs, os.listdir(logs)[0])) as f:
            self.assertEqual(json.load(f), self.match)

    def test_broken_things_in_the_game_folder_have_no_effect(self):
        own = self.daten + "/match.json"
        write(own, "not json", 0o600)
        self.assertIn("Match file: " + self.packed, self.played()[0])
        os.remove(own)
        os.mkdir(own, 0o700)
        self.assertIn("Match file: " + self.packed, self.played()[0])

    def test_changed_packed_file_is_refused(self):
        good = json.dumps(self.match)
        changed = dict(self.match, map=dict(self.match["map"], name="Other Map"))
        for text in (json.dumps(changed), good + "\n"):
            with self.subTest(text[-40:]):
                self.save_match(text, bind=False)  # locked and protected as before
                self.unusable("differs from the one this start file was built for")
        self.save_match(good, bind=False)
        self.fake("godot_mode", "closes")
        self.assertEqual(self.run_start()[0], 0)

    def test_longest_name_is_accepted(self):
        self.match["map"]["name"] = "x" * 80
        self.save_match()
        self.assertIn("  MapName=%s;\n" % ("x" * 80), self.played()[1])

    def unusable(self, *texts):
        before = tree(self.daten)
        out = self.refused("The match file ")
        for text in texts:
            self.assertIn(text, out)
        self.assertEqual(tree(self.daten), before)
        return out

    def test_unusable_file_stops_the_start(self):
        good = json.dumps(self.match)
        for what, key, value, reason in (
                ("game", "name", "x;\n}", "game name has characters"),
                ("map", "name", "$(touch x)", "map name has characters"),
                ("map", "archive", "maps/../x.sd7", "map archive must be"),
                ("game", "sha256", "a", "game sha256 must be"),
                ("engine", "version", "2026.07.04;", "engine version must look like NNNN.NN.NN")):
            with self.subTest(reason):
                self.match = json.loads(good)
                self.match[what][key] = value
                self.save_match()
                self.unusable("cannot be used (check ended with code 1)", reason)
        os.remove(self.packed)
        os.mkdir(self.packed, 0o700)
        self.unusable("is not a file")

    def test_check_that_cannot_run_or_says_too_little_refuses(self):
        for body, code in (("exit 0", 0), ("echo OK", 0), ("printf 'OK\\n1\\n2\\n3\\n4\\n5\\n6\\n7\\nEND\\n'; exit 9", 9),
                           ("exit 127", 127)):
            with self.subTest(body):
                write(self.T + "/bin/perl", "#!/bin/sh\n%s\n" % body, 0o755)
                self.unusable("check ended with code %d" % code)

    def test_packed_file_must_be_there_and_protected(self):
        os.chmod(self.packed, 0o622)
        self.refused("content.json ist fuer andere schreibbar")
        os.chmod(self.packed, 0o400)
        self.fake("uchg", self.hier, self.script, self.prog, self.engine)
        self.refused("content.json ist nicht gesperrt")
        os.remove(self.packed)
        self.refused("content.json fehlt oder ist eine Verknuepfung")

    def test_engine_version_differs_from_the_bundled_engine(self):
        self.match["engine"]["version"] = "2026.07.05"
        self.save_match()
        write(self.portbuild, '{"engine_version": "2026.07.05"}')
        self.refused("The match needs engine 2026.07.05, the engine in this package has version 2026.07.04.")
        write(self.daten + "/zk-fenster", "")  # the window mode takes the engine of Zero-K.app
        self.assertEqual(self.run_start()[0], 0)

    def test_map_is_not_installed(self):
        self.match["map"] = {"name": "Nowhere", "archive": "maps/nowhere.sd7", "sha256": "0" * 64}
        self.save_match()
        self.refused("Map: Nowhere is not installed. No file nowhere.sd7")

    def test_both_readers_apply_the_same_rules(self):
        with open(START) as f:
            program = re.search(r"(?ms)^MATCH_PL='\n(.*?)^'$", f.read()).group(1)
        path = self.T + "/m.json"

        def readers(text):
            with open(path, "w", encoding="utf-8", newline="") as f:
                f.write(text)
            try:
                python = content_check.load_expected(path)
            except content_check.Refused:
                python = None
            r = subprocess.run(["/usr/bin/perl", "-e", program, path], capture_output=True, text=True, env={})
            self.assertEqual(r.stderr, "")
            self.assertIn(r.returncode, (0, 1), r.stdout)
            return python, r
        good = json.loads(json.dumps(self.match))
        accepted = [good, json.loads(json.dumps(good))]
        accepted[1]["game"].update(name="x" * 80, archive="packages/%s.sdp" % ("x" * 96))
        accepted[1]["map"].update(name="A", archive="maps/A.b-c_d.sdz")
        for data in accepted:
            python, r = readers(json.dumps(data, indent=2))
            self.assertEqual(python, data)
            self.assertEqual(r.stdout.split("\n"), ["OK"] + [data[k][n] for k in ("game", "map")
                             for n in ("name", "archive", "sha256")] + [data["engine"]["version"], "0", "END", ""])
        more = dict(good, other_maps=[{"name": "Second", "archive": "maps/second.sdz", "sha256": "1" * 64},
                                      {"name": "Third", "archive": "maps/third.sd7", "sha256": "2" * 64}])
        for data in (more, dict(good, other_maps=[{"name": "M%d" % i, "archive": "maps/m%d.sd7" % i,
                                                    "sha256": "3" * 64} for i in range(63)])):
            python, r = readers(json.dumps(data, indent=2))
            self.assertEqual(python, data)
            rows = [entry[n] for entry in [data["map"]] + data["other_maps"] for n in ("name", "archive", "sha256")]
            self.assertEqual(r.stdout.split("\n"), ["OK"] + [data["game"][n] for n in ("name", "archive", "sha256")]
                             + rows[:3] + [data["engine"]["version"], str(len(data["other_maps"]))] + rows[3:]
                             + ["END", ""])
        texts = match_texts(good)
        extra = []
        for what, others in other_map_cases(good["map"]):
            extra.append((what, json.dumps(dict(good, other_maps=others))))
        twice = json.dumps(more).replace('"name": "Third"', '"name": "Fourth", "name": "Third"')
        self.assertIn("Fourth", twice)
        texts += extra + [("key twice in a further map", twice)]
        for what, change in match_cases():
            data = json.loads(json.dumps(good))
            change(data)
            texts.append((what, json.dumps(data)))
        for what, text in texts:
            with self.subTest(what):
                python, r = readers(text)
                self.assertIsNone(python)
                self.assertEqual(r.returncode, 1, r.stdout)
                self.assertNotIn("END", r.stdout.split("\n"))


class Kartenwahl(Base):
    """ZKG-168: the player picks one of the maps of the match file."""

    played = Partie.played

    def setUp(self):
        super().setUp()
        self.match["other_maps"] = [
            {"name": name, "archive": "maps/%s.sd7" % file, "sha256": hashlib.sha256(file.encode()).hexdigest()}
            for name, file in (("Second Map", "second"), ("Absent Map", "absent"), ("Third Map", "third"))]
        self.save_match()
        for file in ("second", "third"):
            write(self.zk + "/maps/%s.sd7" % file, file)

    def chosen(self, answers, name, file, text):
        out, script = self.played(answers)
        self.assertIn("  MapName=%s;\n" % name, script)
        self.assertEqual(os.listdir(self.daten + "/zk-write/maps"), [file])
        with open(self.daten + "/zk-write/maps/" + file) as f:
            self.assertEqual(f.read(), text)
        self.assertIn("and the map %s." % name, out)
        return out

    def test_menu_lists_installed_maps_and_takes_the_number(self):
        out = self.chosen("3\n", "Third Map", "third.sd7", "third")
        self.assertIn("Not installed: Absent Map\n", out)
        self.assertIn("Maps:\n  1) Red Comet (flat terrain)\n  2) Second Map (flat terrain)\n"
                      "  3) Third Map (flat terrain)\nMap [1]: ", out)

    def test_empty_answer_takes_the_default(self):
        self.chosen("\n", "Red Comet", "red_comet.sd7", "karte")

    def test_map_with_graphics_has_no_remark(self):
        data = b'{"maps": {"Second Map": {}}}'
        self.programm["assets-extern/manifest.json"] = data
        del self.programm["paket.sha256"]
        self.programm["paket.sha256"] = paket.liste(self.programm)
        for name in ("assets-extern/manifest.json", "paket.sha256"):
            os.chmod(self.prog + "/" + name, 0o600)
            write(self.prog + "/" + name, self.programm[name].decode(), 0o600)
        os.chmod(self.script, 0o700)
        self.install_copy(self.script, sha(self.share + "/zkg-manifest.sha256"))
        out = self.chosen("2\n", "Second Map", "second.sd7", "second")
        self.assertIn("  2) Second Map\n", out)

    def test_wrong_answers_are_asked_again(self):
        out = self.chosen("0\n4\nSecond Map\n01\n$(touch %s/x)\n2\n" % self.T, "Second Map", "second.sd7", "second")
        self.assertEqual(out.count("Enter a number from 1 to 3."), 5)
        self.assertFalse(os.path.exists(self.T + "/x"))

    def test_closed_input_starts_nothing(self):
        for answers in (None, "9\n"):
            with self.subTest(answers):
                rc, out = self.run_start(answers)
                self.assertEqual(rc, 1, out)
                self.assertIn("No map was chosen.", out)
                self.assertIsNone(self.json("godot.json"), out)
                self.assertIsNone(self.json("spring.json"), out)

    def test_one_installed_map_is_taken_without_a_question(self):
        os.remove(self.zk + "/maps/second.sd7")
        os.remove(self.zk + "/maps/third.sd7")
        self.assertNotIn("Map [", self.chosen(None, "Red Comet", "red_comet.sd7", "karte"))

    def test_one_installed_further_map_replaces_a_missing_default(self):
        self.match["map"] = {"name": "Gone", "archive": "maps/gone.sd7", "sha256": "0" * 64}
        self.save_match()
        os.remove(self.zk + "/maps/third.sd7")
        out = self.chosen(None, "Second Map", "second.sd7", "second")
        self.assertIn("Not installed: Gone, Absent Map, Third Map\n", out)

    def test_no_installed_map_names_the_default(self):
        self.match["map"] = {"name": "Gone", "archive": "maps/gone.sd7", "sha256": "0" * 64}
        self.match["other_maps"] = self.match["other_maps"][1:2]
        self.save_match()
        self.refused("Map: Gone is not installed. No file gone.sd7")

    def test_chosen_map_with_another_checksum_stops_the_start(self):
        write(self.zk + "/maps/second.sd7", "changed", 0o600)
        rc, out = self.run_start("2\n")
        self.assertEqual(rc, 1, out)
        self.assertIn("Map: checksum of %s/maps/second.sd7 differs." % self.zk, out)
        self.assertIsNone(self.json("spring.json"), out)
        self.chosen("1\n", "Red Comet", "red_comet.sd7", "karte")

    def test_lists_in_the_game_folder_add_no_map(self):
        write(self.zk + "/maps/planted.sd7", "planted map")
        planted = dict(self.match, other_maps=[{"name": "Planted Map", "archive": "maps/planted.sd7",
                                                "sha256": hashlib.sha256(b"planted map").hexdigest()}])
        for name in ("match.json", "content.json", "maps.json", "matchmaker_maps.json"):
            write(self.daten + "/" + name, json.dumps(planted), 0o600)
        out = self.chosen("2\n", "Second Map", "second.sd7", "second")
        self.assertNotIn("Planted", out)


class Einrichtung(Base):
    """Der Block aus der Anleitung, mit ersetzter Quelle; danach startet die so eingerichtete Datei."""

    def setUp(self):
        super().setUp()
        shutil.rmtree(self.hier)
        self.fake("uchg")
        self.source = self.T + "/home/teambuild/start/zkg-spiel-paket.tar.gz"
        os.makedirs(os.path.dirname(self.source))
        self.startdatei = self.T + "/quelle.command"
        self.install_copy(self.startdatei, sha(self.share + "/zkg-manifest.sha256"))
        self.packe()

    def packe(self):
        with open(self.startdatei, "rb") as f:
            start = f.read()
        with open(self.source, "wb") as f:
            f.write(paket.paketarchiv(start, self.programm, self.enginefiles, json.dumps(self.match).encode()))

    def summen(self):
        return sha(self.startdatei), sha(self.source)

    def shell(self, block, env):
        return subprocess.run([BASH, "-c", block], env=env, capture_output=True, text=True, timeout=30)

    def block(self, start_sum, paket_sum, vorweg="", **umgebung):
        with open(README) as f:
            text = f.read()
        block = paket.block(text, start_sum, paket_sum)
        old = "/Users/teambuild/zk-godot-test/start/zkg-spiel-paket.tar.gz"
        self.assertEqual(block.count(old), 1)
        block = block.replace(old, '"%s"' % self.source)
        env = dict(self.env(), PATH=self.T + "/bin:/usr/bin:/bin", **umgebung)
        del env["BASH_ENV"]
        return self.shell(vorweg + block, env).stdout

    def test_einrichten_aktualisieren_starten(self):
        # Vererbte ACL wie im Konto des Nutzers: der Block muss sie entfernen.
        self.fake("acl", self.hier + "\tuser:teambuild allow add_file",
                  self.daten + "\tuser:teambuild inherited allow add_file",
                  self.headless + "\tuser:teambuild inherited allow write")
        for _ in range(2):
            out = self.block(*self.summen())
            self.assertIn("FERTIG", out)
            self.assertNotIn("ABBRUCH", out)
        with open(self.T + "/fake/acl") as f:
            self.assertEqual(f.read(), "")
        self.assertEqual(os.stat(self.script).st_mode & 0o777, 0o500)
        self.assertEqual(os.stat(self.packed).st_mode & 0o777, 0o400)
        self.assertEqual(os.stat(self.daten).st_mode & 0o777, 0o700)
        self.assertEqual(os.stat(self.headless).st_mode & 0o777, 0o700)
        self.assertEqual(os.stat(self.engine + "/lib/libstdc++.6.dylib").st_mode & 0o777, 0o600)
        self.assertEqual(sorted(os.listdir(self.hier)), ["content.json", "daten", "engine", "programm", "zkg-spiel.command"])
        with open(self.T + "/fake/uchg") as f:
            locked = set(f.read().split("\n")) - {""}
        self.assertLessEqual({self.hier, self.script, self.prog, self.prog + "/client/main.gd", self.engine,
                              self.headless, self.packed}, locked)
        self.assertNotIn(self.daten, locked)
        rc, out = self.run_start()
        self.assertEqual(rc, 0, out)

    def test_update_von_fassung_ohne_programm(self):
        # Stand m2: nur Startdatei und daten, beide Orte gesperrt; Spielstaende bleiben.
        write(self.script, "alt", 0o500)
        write(self.daten + "/bot-cai", "")
        os.chmod(self.daten, 0o700)
        self.fake("uchg", self.hier, self.script)
        self.assertIn("FERTIG", self.block(*self.summen()))
        self.assertTrue(os.path.exists(self.daten + "/bot-cai"))
        rc, out = self.run_start()
        self.assertEqual(rc, 0, out)

    def test_paket_aus_dem_repo(self):
        # Das echte Paket: einrichten und pruefen, dass die enthaltene Startdatei den enthaltenen Ordner bindet.
        with open(START, "rb") as f:
            start = f.read()
        prog = paket.programm(REPO)
        self.assertEqual(paket.wert(start.decode(), "PAKET_SUM"), hashlib.sha256(prog["paket.sha256"]).hexdigest())
        with open(os.path.join(REPO, paket.CONTENT), "rb") as f:
            content = f.read()
        data = paket.paketarchiv(start, prog, self.enginefiles, content)
        self.assertEqual(data, paket.paketarchiv(start, dict(reversed(list(prog.items()))),
                                                 dict(reversed(list(self.enginefiles.items()))), content))
        with open(self.source, "wb") as f:
            f.write(data)
        out = self.block(hashlib.sha256(start).hexdigest(), sha(self.source))
        self.assertIn("FERTIG", out)
        r = subprocess.run("cd '%s' && sha256sum --strict -c paket.sha256" % self.prog, shell=True,
                           capture_output=True)
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(sorted(tree(self.prog)), sorted(prog))
        for need in ("client/project.godot", "client/main.tscn", "bridge/recoil/zkg_bridge.lua",
                     "assets-extern/manifest.json"):
            self.assertIn(need, prog)
        # every picture the manifest names, plus the license notice, is part of the package
        icons = json.loads(prog["assets-extern/manifest.json"])["icons"]
        need = [icons["dir"] + f for group in ("builds", "commands") for f in icons[group].values()]
        self.assertGreater(len(need), 400)
        self.assertEqual([f for f in need + [icons["dir"] + "legal.txt"] if "assets-extern/" + f not in prog], [])
        with tarfile.open(fileobj=io.BytesIO(data)) as t:
            for m in t:
                self.assertTrue(m.isfile() or m.isdir(), m.name)
                self.assertTrue(m.name.split("/")[0] in ("content.json", "engine", "programm", "zkg-spiel.command"),
                                m.name)
                if m.isfile():
                    self.assertEqual(m.mode, 0o700 if m.name == "engine/spring-headless" else 0o600, m.name)

    def entfernen(self):
        with open(README) as f:
            cmd = re.search(r"## Entfernen\n\n```bash\n(.*?)\n```", f.read(), re.S).group(1)
        env = dict(self.env(), PATH=self.T + "/bin:/usr/bin:/bin")
        del env["BASH_ENV"]
        r = subprocess.run([BASH, "-c", cmd], env=env, capture_output=True, text=True, timeout=30)
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertFalse(os.path.exists(self.hier))

    def test_entfernen_nach_einrichtung(self):
        self.assertIn("FERTIG", self.block(*self.summen()))
        self.entfernen()

    def abbruch(self, start_sum, paket_sum):
        out = self.block(start_sum, paket_sum)
        self.assertIn("ABBRUCH", out)
        self.assertNotIn("FERTIG", out)
        return out

    def test_entfernen_ohne_startdatei(self):
        sums = self.summen()
        os.remove(self.source)
        self.abbruch(*sums)
        self.assertTrue(os.path.isdir(self.hier))
        self.assertFalse(os.path.exists(self.script))
        self.entfernen()

    def test_falsche_paketsumme_wird_nicht_entpackt(self):
        self.abbruch(self.summen()[0], "0" * 64)
        self.assertFalse(os.path.exists(self.script))
        self.assertFalse(os.path.exists(self.prog))
        self.assertIn("FERTIG", self.block(*self.summen()))

    def test_falsche_startsumme(self):
        self.abbruch("0" * 64, self.summen()[1])
        self.assertEqual(os.stat(self.script).st_mode & 0o111, 0)

    def test_quelle_fehlt(self):
        sums = self.summen()
        os.remove(self.source)
        self.abbruch(*sums)
        self.assertFalse(os.path.exists(self.script))

    def stand(self):
        with open(self.T + "/fake/uchg") as f:
            locked = f.read()
        return tree(self.hier), locked

    def test_fehlgeschlagenes_update_behaelt_vorige_fassung(self):
        self.assertIn("FERTIG", self.block(*self.summen()))
        sums = self.summen()
        vorher = self.stand()
        self.abbruch(sums[0], "0" * 64)
        self.assertEqual(self.stand(), vorher)
        os.remove(self.source)
        self.abbruch(*sums)
        self.assertEqual(self.stand(), vorher)
        self.assertEqual(sorted(os.listdir(self.hier)), ["content.json", "daten", "engine", "programm", "zkg-spiel.command"])
        rc, out = self.run_start()
        self.assertEqual(rc, 0, out)

    def test_laufendes_spiel_wird_nicht_ersetzt(self):
        self.assertIn("FERTIG", self.block(*self.summen()))
        vorher = self.stand()
        for cmd in ("/bin/bash -p %s" % self.script, "/bin/bash -p ./zkg-spiel.command",
                    "/x/Godot --path %s/client" % self.prog, "/x/spring %s/script.txt" % self.daten):
            self.fake("ps_cmd", cmd)
            self.assertIn("laeuft noch", self.abbruch(*self.summen()), cmd)
            self.assertEqual(self.stand(), vorher, cmd)
        self.fake("ps_cmd", "/Applications/Safari.app/Contents/MacOS/Safari")
        self.assertIn("FERTIG", self.block(*self.summen()))

    def test_laufendes_spiel_bei_abweichendem_home(self):
        # HOME ueber eine Verknuepfung oder mit Schraegstrich am Ende: das 3D-Fenster nennt den physischen Pfad.
        self.assertIn("FERTIG", self.block(*self.summen()))
        vorher = self.stand()
        link = self.T + "/heim"
        os.symlink(self.home, link)
        phys = os.path.realpath(self.prog)
        for home in (link, link + "/", self.home + "/"):
            self.fake("ps_cmd", "/x/Godot --path %s/client" % phys)
            out = self.block(*self.summen(), HOME=home)
            self.assertIn("laeuft noch", out, home)
            self.assertNotIn("FERTIG", out, home)
            self.assertEqual(self.stand(), vorher, home)

    def test_laufendes_spiel_bei_ausgebendem_cd(self):
        # zsh-Hook chpwd (oder ein ueberschriebenes cd), der etwas ausgibt, darf den physischen Pfad nicht
        # verfaelschen (ZKG-85, N1).
        self.assertIn("FERTIG", self.block(*self.summen()))
        vorher = self.stand()
        link = self.T + "/heim"
        os.symlink(self.home, link)
        self.fake("ps_cmd", "/x/Godot --path %s/client" % os.path.realpath(self.prog))
        for vorweg in ('chpwd() { echo HOOK; }\n', 'cd() { builtin cd "$@" && echo HOOK; }\n'):
            out = self.block(*self.summen(), vorweg=vorweg, HOME=link)
            self.assertIn("laeuft noch", out, vorweg)
            self.assertNotIn("FERTIG", out, vorweg)
            self.assertEqual(self.stand(), vorher, vorweg)

    def test_prozessliste_nicht_lesbar(self):
        self.assertIn("FERTIG", self.block(*self.summen()))
        vorher = self.stand()
        self.fake("psfail", "1")
        self.abbruch(*self.summen())
        self.assertEqual(self.stand(), vorher)

    def test_ziel_ist_verknuepfung(self):
        os.symlink(self.T + "/tmp", self.hier)
        self.abbruch(*self.summen())
        self.assertEqual(os.listdir(self.T + "/tmp"), [])


@unittest.skipUnless(ZSH, "ZKG_ZSH nicht gesetzt")
class EinrichtungZsh(Einrichtung):
    """Dieselben Faelle mit zsh, einmal als Skript und (unten) wie eingefuegt in eine interaktive Shell."""

    def shell(self, block, env):
        return subprocess.run([ZSH, "-f", "-c", block], env=env, capture_output=True, text=True, timeout=30)


class EinrichtungZshEingefuegt(EinrichtungZsh):
    def shell(self, block, env):
        # interaktiv: Verlaufsersetzung ("!") an, Kommentare aus; Zeile fuer Zeile von der Eingabe gelesen
        r = subprocess.run([ZSH, "-f", "-i"], input=block, env=env, capture_output=True, text=True, timeout=30,
                           start_new_session=True)
        self.assertNotRegex(r.stderr, "parse error|event not found|command not found|no matches found|bad pattern")
        return r


class Paket(unittest.TestCase):
    def setUp(self):
        self.T = tempfile.mkdtemp(prefix="zkg-paket-")
        self.addCleanup(shutil.rmtree, self.T)

    @unittest.skipUnless(ENGINE_ARCHIVE, "ZKG_ENGINE_ARCHIVE nicht gesetzt")
    def test_bauen_zweimal_gleich(self):
        # aus dem letzten Commit; ungespeicherte Aenderungen an Startdatei oder Anleitung zaehlen nicht
        a = paket.bauen(REPO, "HEAD", self.T + "/a", ENGINE_ARCHIVE)
        b = paket.bauen(REPO, "HEAD", self.T + "/b", ENGINE_ARCHIVE)
        self.assertEqual(a, b)
        self.assertEqual(tree(self.T + "/a"), tree(self.T + "/b"))
        r = subprocess.run("cd '%s/a' && sha256sum --strict -c SHA256SUMS" % self.T, shell=True, capture_output=True)
        self.assertEqual(r.returncode, 0, r.stderr)
        with open(self.T + "/a/nutzer-block.sh") as f:
            block = f.read()
        self.assertIn("S=" + a["startdatei"] + "\n", block)
        self.assertIn("P=" + a["paket"] + "\n", block)
        self.assertNotIn("PRUEFSUMME_", block)
        subprocess.run([BASH, "-n", self.T + "/a/nutzer-block.sh"], check=True)

    def test_falsche_bindung(self):
        with open(START) as f:
            start = f.read()
        with self.assertRaises(paket.Fehler):
            paket.wert(start + "PAKET_SUM=1\n", "PAKET_SUM")
        echt = paket.programm

        def anders(repo):
            prog = echt(repo)
            prog["paket.sha256"] += b"\n"
            return prog
        paket.programm = anders
        self.addCleanup(setattr, paket, "programm", echt)
        with self.assertRaisesRegex(paket.Fehler, "andere Dateiliste"):
            paket.bauen(REPO, "HEAD", self.T + "/c", self.T + "/kein-archiv")
        self.assertFalse(os.path.exists(self.T + "/c"))

    def test_paket_und_startdatei_ein_protokoll(self):
        # Client und Bridge im Paket sprechen dieselbe Fassung; die Wahl der Startposition gibt es ab v4.
        prog = paket.programm(REPO)
        bridge = prog["bridge/recoil/zkg_bridge.lua"].decode()
        v = re.match(r"-- ZKG Bridge \(Protokoll v(\d+),", bridge).group(1)
        client = prog["client/state/world_state.gd"].decode()
        self.assertEqual(re.findall(r"(?m)^const PROTOCOL_VERSION := (\d+)$", client), [v])
        with open(START) as f:
            start = f.read()
        self.assertIn("# Protokoll v%s), gebaut" % v, start)
        self.assertIn('PAKET_SUM: Ordner "programm" (zk-godot %s,\n' % paket.STAND, start)
        self.assertEqual(re.findall(r"(?m)^local PROTOCOL_VERSION = (\d+)$", bridge), [v])
        if "StartPosType=2;" in start:
            self.assertGreaterEqual(int(v), 4)
            self.assertIn('message("startbox", fields)', bridge)

    def engine_version(self):
        with open(os.path.join(REPO, paket.CONTENT), encoding="utf-8") as f:
            return json.load(f)["engine"]["version"]

    def engine_archive(self, extra=(), without=()):
        root = paket.ENGINE_ORDNER % self.engine_version() + "/"
        files = {"spring-headless": b"program", "engine.patch": b"patch", "lib/libstdc++.6.dylib": b"lib",
                 "base/springcontent.sdz": b"base", "toolchain.txt": b"kegs", "lib/._libx.dylib": b"appledouble",
                 "._spring-headless": b"appledouble"}
        path = self.T + "/engine.tar.gz"
        with tarfile.open(path, "w:gz") as t:
            for name, data in [(root + n, v) for n, v in files.items() if n not in without] + list(extra):
                i = tarfile.TarInfo(name)
                if data is None:
                    i.type, i.linkname = tarfile.SYMTYPE, "/etc/hosts"
                    t.addfile(i)
                else:
                    i.size = len(data)
                    t.addfile(i, io.BytesIO(data))
        old = paket.ENGINE_ARCHIV
        paket.ENGINE_ARCHIV = sha(path)
        self.addCleanup(setattr, paket, "ENGINE_ARCHIV", old)
        return path

    def test_engine_inhalt(self):
        eng = paket.engine(REPO, "HEAD", self.engine_archive())
        self.assertEqual(sorted(eng), ["COPYING", "SOURCE.txt", "engine.patch", "engine.sha256",
                                       "lib/libstdc++.6.dylib", "spring-headless"])
        self.assertIn(b"GNU GENERAL PUBLIC LICENSE", eng["COPYING"])
        for text in (b"199b752a79f5c9211d88986c98bef1482ea2f1f9", self.engine_version().encode(), b"engine.patch"):
            self.assertIn(text, eng["SOURCE.txt"])
        self.assertEqual(eng["engine.sha256"],
                         paket.liste({n: v for n, v in eng.items() if n != "engine.sha256"}))

    def test_engine_archiv_abgelehnt(self):
        root = paket.ENGINE_ORDNER % self.engine_version() + "/"
        path = self.engine_archive()
        with open(path, "ab") as f:
            f.write(b"x")
        with self.assertRaisesRegex(paket.Fehler, "gebundene Pruefsumme"):
            paket.engine(REPO, "HEAD", path)
        for name, data in ((root + "../x", b"x"), ("anderswo/spring-headless", b"x"), (root + "lib/l.dylib", None),
                           (root + "extra.sh", b"x"), (root + "lib/a/b.dylib", b"x"),
                           (root + "spring-headless", b"zweimal"), ("/etc/x", b"x")):
            with self.subTest(name=name, link=data is None):
                with self.assertRaisesRegex(paket.Fehler, "Eintrag"):
                    paket.engine(REPO, "HEAD", self.engine_archive([(name, data)]))
        for name in ("spring-headless", "engine.patch", "lib/libstdc++.6.dylib"):
            with self.subTest(fehlt=name):
                with self.assertRaisesRegex(paket.Fehler, "unvollstaendig"):
                    paket.engine(REPO, "HEAD", self.engine_archive(without=(name,)))

    def test_start_file_has_no_fixed_match_values(self):
        """ZKG-167: game, map and engine version stand only in the match file."""
        with open(START) as f:
            start = f.read()
        with open(os.path.join(REPO, paket.CONTENT), encoding="utf-8") as f:
            match = json.load(f)
        for kind in ("game", "map"):
            for value in match[kind].values():
                self.assertNotIn(value, start)
        for value in (match["engine"]["version"], "red_comet", "Red Comet"):
            self.assertNotIn(value, start)
        self.assertIn("  GameType=$SPIEL;\n  MapName=$KARTE_NAME;\n", start)
        self.assertRegex(paket.wert(start, "ENGINE_SUM"), "^[0-9a-f]{64}$")

    def committed(self, change):
        """paket.dateien with a changed match file, as another commit would hold it."""
        real = paket.dateien

        def dateien(repo, rev, pfade):
            files = real(repo, rev, pfade)
            if paket.CONTENT in files:
                data = json.loads(files[paket.CONTENT])
                change(data)
                files[paket.CONTENT] = json.dumps(data).encode()
            return files
        paket.dateien = dateien
        self.addCleanup(setattr, paket, "dateien", real)

    def test_engine_version_comes_from_the_match_file(self):
        path = self.engine_archive()
        self.committed(lambda m: m["engine"].update(version="2027.01.09"))
        with self.assertRaisesRegex(paket.Fehler, "SOURCE.txt does not name engine version 2027.01.09"):
            paket.engine(REPO, "HEAD", path)
        real = paket.dateien

        def dateien(repo, rev, pfade):
            files = real(repo, rev, pfade)
            if "launcher/macos/engine/SOURCE.txt" in files:
                files["launcher/macos/engine/SOURCE.txt"] = b"engine, version 2027.01.09, x\n"
            return files
        paket.dateien = dateien
        self.addCleanup(setattr, paket, "dateien", real)
        with self.assertRaisesRegex(paket.Fehler, "Eintrag"):  # the archive holds the folder of the old version
            paket.engine(REPO, "HEAD", path)
        self.assertIn("spring-headless", paket.engine(REPO, "HEAD", self.engine_archive_of("2027.01.09")))

    def engine_archive_of(self, version):
        real = self.engine_version
        self.engine_version = lambda: version
        try:
            return self.engine_archive()
        finally:
            self.engine_version = real

    def test_content_binding_of_further_maps(self):
        with open(os.path.join(REPO, paket.CONTENT), "rb") as f:
            content = json.loads(f.read())
        content["other_maps"] = [{"name": "Second", "archive": "maps/second.sd7", "sha256": "1" * 64},
                                 {"name": "Third", "archive": "maps/third.sd7", "sha256": "2" * 64}]
        data = json.dumps(content).encode()
        line = "%s  original/maps/second/second.sd7\n" % ("1" * 64)
        self.assertEqual(paket.pruefe_inhalt(data, {"daten.sha256": line.encode()}),
                         [content["map"]["name"], "Third"])
        with self.assertRaisesRegex(paket.Fehler, "packaged map data .*: Second$"):
            paket.pruefe_inhalt(data, {"daten.sha256": ("0" * 64 + line[64:]).encode()})

    def test_content_binding(self):
        """The match file is valid and the packaged map data holds no other file of that map."""
        with open(os.path.join(REPO, paket.CONTENT), "rb") as f:
            content = f.read()
        prog = paket.programm(REPO)
        paket.pruefe_inhalt(content, prog)
        expected = json.loads(content)
        line = "%s  original/maps/red_comet/red_comet.sd7" % expected["map"]["sha256"]
        self.assertIn(line, prog["daten.sha256"].decode().splitlines())
        with self.assertRaisesRegex(paket.Fehler, "packaged map data"):
            paket.pruefe_inhalt(content, {"daten.sha256": b"0" * 64 + line[64:].encode() + b"\n"})
        # a map the package lacks comes from a Zero-K folder
        other = dict(expected, map=dict(expected["map"], archive="maps/other.sd7", sha256="0" * 64))
        paket.pruefe_inhalt(json.dumps(other).encode(), prog)
        with self.assertRaisesRegex(paket.Fehler, "content.json: expected"):
            paket.pruefe_inhalt(b"{}", prog)

    def test_start_file_binds_the_committed_match_file(self):
        with open(START) as f:
            start = f.read()
        self.assertEqual(paket.wert(start, "CONTENT_SUM"), sha(os.path.join(REPO, paket.CONTENT)))

    def test_build_refuses_a_match_file_the_start_file_does_not_bind(self):
        # the start file of HEAD, like the other build tests; a valid match file with another map name
        self.committed(lambda m: m["map"].update(name="Other Map"))
        with self.assertRaisesRegex(paket.Fehler, "binds another launcher/content.json; CONTENT_SUM=[0-9a-f]{64}$"):
            paket.bauen(REPO, "HEAD", self.T + "/e", self.T + "/kein-archiv")
        self.assertFalse(os.path.exists(self.T + "/e"))

    def test_build_checks_the_content_binding(self):
        echt = paket.pruefe_inhalt

        def refuse(*args):
            raise paket.Fehler("content refused")
        paket.pruefe_inhalt = refuse
        self.addCleanup(setattr, paket, "pruefe_inhalt", echt)
        with self.assertRaisesRegex(paket.Fehler, "content refused"):
            paket.bauen(REPO, "HEAD", self.T + "/d", self.T + "/kein-archiv")
        self.assertFalse(os.path.exists(self.T + "/d"))

    def test_installierter_stand(self):
        prog = {"daten.sha256": b"aa  abgeleitet/x\n"}
        write(self.T + "/zkg-manifest.sha256", "aa  assets-extern/abgeleitet/x\n")
        start = "MANIFEST_SUM=%s\n" % sha(self.T + "/zkg-manifest.sha256")
        self.assertEqual(paket.pruefe_installiert(self.T, start, prog), 1)
        with self.assertRaisesRegex(paket.Fehler, "nicht unveraendert"):
            paket.pruefe_installiert(self.T, start, {"daten.sha256": b"bb  abgeleitet/x\n"})
        with self.assertRaisesRegex(paket.Fehler, "MANIFEST_SUM"):
            paket.pruefe_installiert(self.T, "MANIFEST_SUM=0\n", prog)


class AssetList(unittest.TestCase):
    """Whatever the 3D client reads below the asset folder has to travel in the package or in the installed data."""

    def test_client_asset_folders_are_listed(self):
        # string literals such as "original/<folder>/%s.jpg" in the client of this checkout; paths that come from
        # manifest.json or are joined from single folder names are not seen here
        needed = {}
        for folder, _, names in os.walk(os.path.join(REPO, "client")):
            for name in names:
                if name.endswith(".gd"):
                    with open(os.path.join(folder, name), encoding="utf-8") as f:
                        text = f.read()
                    for literal in re.findall(r'"(?:res://\.\./)?(?:assets-extern/)?((?:original|abgeleitet)/[^"\n]*)"', text):
                        fixed = literal.split("%")[0]
                        if fixed != literal:
                            fixed = fixed.rpartition("/")[0]
                        needed["assets-extern/" + fixed.rstrip("/")] = name
        self.assertIn("assets-extern/original/ambientcg", needed)
        listed = paket.PROGRAMM + paket.DATEN
        missing = {path: name for path, name in needed.items()
                   if not any(path == p or path.startswith(p + "/") for p in listed)}
        self.assertEqual(missing, {}, "read by client/ but not in PROGRAMM or DATEN of paket.py")

    def test_manifest_pictures_travel_in_the_package(self):
        # read through manifest.json "icons" (build pictures, command and rank icons), so no path literal shows them
        with open(os.path.join(REPO, "assets-extern", "manifest.json"), encoding="utf-8") as f:
            icons = json.load(f)["icons"]
        groups = {key: value for key, value in icons.items() if isinstance(value, dict)}
        self.assertTrue(groups["ranks"])
        prog = paket.programm(REPO)
        bound = prog["paket.sha256"].decode().splitlines()
        for group, entries in groups.items():
            with self.subTest(group=group):
                paths = ["assets-extern/" + icons["dir"] + name for name in entries.values()]
                missing = [p for p in paths if p not in prog
                           or "%s  %s" % (hashlib.sha256(prog[p]).hexdigest(), p) not in bound]
                self.assertEqual(missing[:3], [], "%d pictures not in the package" % len(missing))

    def test_every_recorded_asset_is_listed(self):
        # everything HERKUNFT.csv records, except the inputs of the converters, which the client never reads
        sources = tuple("assets-extern/original/zero-k-v1.14.10.3/%s/" % d
                        for d in ("objects3d", "unittextures", "units"))
        with open(os.path.join(REPO, "assets-extern", "HERKUNFT.csv"), encoding="utf-8", newline="") as f:
            recorded = ["assets-extern/" + row["pfad"] for row in csv.DictReader(f)]
        self.assertTrue(recorded)
        listed = paket.PROGRAMM + paket.DATEN
        self.assertEqual([path for path in recorded if not path.startswith(sources)
                          and not any(path == p or path.startswith(p + "/") for p in listed)], [])

    def test_unit_sounds_travel_in_the_package(self):
        # manifest, files and origin list of the packaged commit; newer than the installed test setup
        prog = paket.programm(REPO)
        sounds = json.loads(prog["assets-extern/manifest.json"]).get("sounds", {})
        self.assertTrue(sounds.get("files"))
        bound = prog["paket.sha256"].decode().splitlines()
        origin = {row["pfad"]: row["sha256"] for row in
                  csv.DictReader(io.StringIO(prog["assets-extern/HERKUNFT.csv"].decode(), newline=""))}
        for name, file in sounds["files"].items():
            path = sounds["dir"] + file
            with self.subTest(sound=name):
                self.assertIn("assets-extern/" + path, prog)
                summe = hashlib.sha256(prog["assets-extern/" + path]).hexdigest()
                self.assertEqual(origin.get(path), summe)
                self.assertIn("%s  assets-extern/%s" % (summe, path), bound)
        for widget in ("attack_warning", "nuke_warning", "noises"):
            self.assertIn("client/widgets/%s/widget.gd" % widget, prog)
        self.assertNotIn("/sounds/", prog["daten.sha256"].decode())

    def test_wreck_models_travel_in_the_package(self):
        # newer than the installed test setup: listed in daten.sha256 they would stop the start on the Mac
        prog = paket.programm(REPO)
        wrecks = json.loads(prog["assets-extern/manifest.json"])["wrecks"]
        self.assertTrue(wrecks)
        bound = prog["paket.sha256"].decode().splitlines()
        for name, entry in wrecks.items():
            gltf = "assets-extern/" + entry["dir"] + entry["gltf"]
            with self.subTest(wreck=name):
                self.assertIn(gltf, prog)
                wanted = [gltf] + ["assets-extern/" + entry["dir"] + f for f in
                                   [entry[k] for k in ("color", "other", "normal") if k in entry]
                                   + [b["uri"] for b in json.loads(prog[gltf])["buffers"]]]
                for path in wanted:
                    self.assertIn(path, prog)
                    self.assertIn("%s  %s" % (hashlib.sha256(prog[path]).hexdigest(), path), bound)
        self.assertNotIn("abgeleitet/wrecks/", prog["daten.sha256"].decode())

    def test_ground_textures_and_their_origin_are_packaged(self):
        prog = paket.programm(REPO)
        code = prog["client/view/ground_layers.gd"].decode()
        layers = re.findall(r'"(\w+)"', re.search(r"(?m)^const LAYERS := \[([^\]]*)\]", code).group(1))
        maps = re.findall(r': \["(\w+)",', re.search(r"(?m)^const MAPS := \{([^}]*)\}", code).group(1))
        wanted = ["original/ambientcg/%s/%s.jpg" % (layer, m) for layer in layers for m in maps]
        self.assertEqual(len(wanted), 12)
        origin = {row["pfad"]: row for row in
                  csv.DictReader(io.StringIO(prog["assets-extern/HERKUNFT.csv"].decode()))}
        bound = prog["paket.sha256"].decode().splitlines()
        for path in wanted:
            with self.subTest(path=path):
                self.assertTrue("assets-extern/" + path in prog, "not in the package: " + path)
                digest = hashlib.sha256(prog["assets-extern/" + path]).hexdigest()
                self.assertTrue("%s  assets-extern/%s" % (digest, path) in bound, "not in paket.sha256: " + path)
                self.assertEqual((origin[path]["sha256"], origin[path]["lizenz"]), (digest, "CC0-1.0"))


class Datei(unittest.TestCase):
    def test_lebt_nur_fuer_eigene_kinder(self):
        # Eine wiederverwendete PID gehoert zu einem fremden Elternprozess und darf nie als eigene gelten.
        with open(START) as f:
            func = re.search(r"(?ms)^lebt\(\) \{.*?^\}$", f.read()).group(0)
        other = subprocess.Popen(["sleep", "30"])
        self.addCleanup(other.wait)
        self.addCleanup(other.kill)
        code = func + """
sleep 30 & k=$!
lebt "$k"; echo "kind $?"
lebt "$1"; echo "fremd $?"
kill "$k"
"""
        out = subprocess.run([BASH, "-c", code, "x", str(other.pid)], capture_output=True, text=True, timeout=30).stdout
        self.assertEqual(out.split("\n")[:2], ["kind 0", "fremd 1"])

    def test_syntax_und_feste_werte(self):
        subprocess.run([BASH, "-n", START], check=True)
        self.assertTrue(os.stat(START).st_mode & 0o100)
        with open(START) as f:
            text = f.read()
        self.assertTrue(text.startswith("#!/bin/bash -p\n"))
        self.assertIn("\nPATH=/usr/bin:/bin:/usr/sbin:/sbin\n", text)
        self.assertNotIn("/Users/teambuild", text)
        code = "\n".join(l for l in text.splitlines() if not l.lstrip().startswith("#"))
        # kein sudo, kein Beenden nach Namen, nichts aus neueren bash-Versionen
        for bad in (r"\bsudo /", r"\bpkill\b", r"\bkillall\b", r"declare -A", r"\bmapfile\b", r"\$\{\w+,,"):
            self.assertIsNone(re.search(bad, code), bad)


if __name__ == "__main__":
    unittest.main()
