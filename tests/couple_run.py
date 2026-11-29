#!/usr/bin/env python3
"""One run with the real engine (Linux headless) and an opponent AI, game and map of the match file.
  python3 -B tests/couple_run.py client|driver|widgets|sight|commander|nocommander|startpos|pause|afk|behaviour|jump|targets|gestures|
  retreat|ferry|avoid|selfd|features|chat --engine <Ordner mit spring-headless> --data <Datenordner mit
      maps/packages/rapid> --out <neuer Ordner> [--godot <Pfad>] [--libs <LD_LIBRARY_PATH>] [--ai CircuitAI]
client: Godot-Client headless mit client/couple_test.gd. driver: tests/e2e_driver.py anstelle des Clients.
widgets: e2e_driver.py --widgets mit dem Test-Widget zkg_probe.lua (Befehlsweg ADR 0011 W12).
startpos, pause: tests/start_check.py (Startposition mit StartPosType=2 bzw. ohne sie, beide mit Pause).
features: tests/features_check.py with the test widget zkg_featureprobe.lua against NullAI (snapshot.features of
destroyed units and of a reclaimed remain).
sight: tests/sight_check.py mit dem Test-Widget zkg_sichtprobe.lua (Sichtraster, Spring.GetPositionLosState).
afk: tests/afk_check.py mit dem Test-Widget zkg_afkprobe.lua und Modoption enablelagmonitor=on (Lebenszeichen).
behaviour: tests/behaviour_check.py with the test widget zkg_behaviourprobe.lua against NullAI (do state and
movement commands change what Zero-K does); --scene basic (default) or orders (stop, patrol, strafe switch, jump),
--no-commands is its negative control. --scene units (tests/units_check.py): wait, guard, retreat, keep target and
other unit automations, further counter runs --no-zone and --without-widgets. --scene gadgets
(tests/gadgets_check.py): behaviour that Zero-K gadgets add, counter run --without-gadgets. --scene support
(tests/support_check.py): teleporter, set target and airpad orders, counter run --no-commands.
jump: Godot client headless with client/jump_couple_test.gd, units from zkg_behaviourprobe.lua (scene orders),
against NullAI.
targets: Godot client headless with client/targets_couple_test.gd against NullAI, scene targets of the same probe:
group jump with a refused target, load and unload, manual fire from ground and air, reclaim and resurrect areas, mex.
gestures: Godot client headless with client/gestures_couple_test.gd against NullAI: Ctrl group move keeps the
formation, a Shift queued order drops guard and patrol of a constructor, a dragged patrol path keeps its waypoints
with a Shift press in the middle; --no-commands is its counter run (the same steps without Ctrl and without the
Shift key presses).
retreat: Godot client headless with client/retreat_couple_test.gd against NullAI, scene gestures of the same probe:
retreat zone placed and removed through the retreat tile, retreat switched off by its cancel button, double right
click gives an attack move, a queued order keeps the guard when that switch is off; --no-commands is its counter run
(the same steps without the tiles).
avoid: tests/avoid_check.py against NullAI (the "Avoid anti air" button and what the aircraft do with it), same
probe with its own scene; --expect none|original for the counter runs with another bridge.
selfd: tests/selfd_check.py against NullAI with the test widget zkg_selfdprobe.lua (does Stop cancel a running self
destruct, Zero-K widget "Stop Self-D"); --without-widgets is its counter run.
chat: tests/chat_check.py against NullAI (chat lines with "//" and leading slashes on the real engine); --bridge
<older bridge> is its counter run.
share: tests/share_check.py with a second, allied NullAI (units, metal and energy given to it, read back by the
widget zkg_shareprobe.lua); --bridge <bridge without Spring.ShareResources> is its counter run.
--local-widget <file>: additionally loads this LuaUI widget, e.g. the player's own one for --expect original.
--bridge <Datei>: andere zkg_bridge.lua laden (Gegenprobe), sonst die aus diesem Stand.
--port <n>: anderer Port als 47800; umgeschrieben werden Kopien der Bridge und (client) des Clients nach --out.
--content <file>: match file naming game and map, default launcher/content.json.
Schreibt test.log, engine.log, infolog.txt und ram.txt nach --out. Nur ein Lauf gleichzeitig (etwa 5 GB RAM).
Test program and engine are killed by the kernel if this starter dies, also by SIGKILL."""
import argparse, ctypes, os, shutil, signal, socket, subprocess, sys, time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.append(os.path.join(ROOT, "launcher"))
import content_check  # noqa: E402

AIS = {"CircuitAI": "ShortName=CircuitAI; Version=stable;", "CAI": "ShortName=CAI;",
       "NullAI": "ShortName=NullAI; Version=0.1;"}
SCRIPT = """[GAME]
{
 MapName=%s; GameType=%s; StartPosType=%d; GameStartDelay=15; MyPlayerName=Dev; IsHost=1;
 NumPlayers=1; NumTeams=2; NumAllyTeams=2;
 [PLAYER0] { Name=Dev; Spectator=0; Team=0; }
 [TEAM0] { TeamLeader=0; AllyTeam=0; RgbColor=0 0 1; Side=Cybernetic; }
 [TEAM1] { TeamLeader=0; AllyTeam=1; RgbColor=1 0 0; Side=Cybernetic; }
 [AI0] { Name=Gegner; %s Team=1; Host=0; }
 [ALLYTEAM0] { NumAllies=0; }
 [ALLYTEAM1] { NumAllies=0; }
%s}
"""
# Zero-K erkennt Abwesenheit gegen eine KI allein nicht (Koop); der Modus afk schaltet sie ein.
AFK_OPTIONS = " [MODOPTIONS] { enablelagmonitor=on; }\n"

def die_with_parent():
    """Runs in each child before exec (Linux): SIGKILL for the child as soon as this starter dies."""
    ctypes.CDLL(None).prctl(1, signal.SIGKILL)  # PR_SET_PDEATHSIG

def meminfo(key):
    with open("/proc/meminfo") as f:
        return next(int(line.split()[1]) // 1024 for line in f if line.startswith(key + ":"))

def rss(pid):
    try:
        with open("/proc/%d/status" % pid) as f:
            return next((int(line.split()[1]) // 1024 for line in f if line.startswith("VmRSS:")), 0)
    except OSError:
        return 0

def main():
    p = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    p.add_argument("mode", choices=("client", "driver", "widgets", "sight", "commander", "nocommander",
                                    "startpos", "pause", "afk",
                                    "behaviour", "jump", "targets", "gestures", "retreat", "ferry", "avoid", "selfd", "features",
                                    "chat", "share"))
    p.add_argument("--engine", required=True)
    p.add_argument("--data", required=True)
    p.add_argument("--out", required=True)
    p.add_argument("--godot", default=os.environ.get("GODOT", "godot"))
    p.add_argument("--libs", default="")
    p.add_argument("--ai", choices=sorted(AIS), default="CircuitAI")
    p.add_argument("--timeout", type=int, default=900)
    p.add_argument("--bridge", default=os.path.join(ROOT, "bridge", "recoil", "zkg_bridge.lua"))
    p.add_argument("--port", type=int, default=47800)
    p.add_argument("--no-commands", action="store_true", help="behaviour, gestures, retreat and ferry: negative control")
    p.add_argument("--scene", choices=("basic", "orders", "units", "gadgets", "support"),
                   default="basic", help="behaviour only")
    p.add_argument("--no-zone", action="store_true", help="behaviour --scene units only: counter run")
    p.add_argument("--without-widgets", action="store_true", help="behaviour --scene units and selfd: counter run")
    p.add_argument("--without-gadgets", action="store_true", help="behaviour --scene gadgets only: counter run")
    p.add_argument("--expect", choices=("feature", "none", "original"), default="feature", help="avoid only")
    p.add_argument("--local-widget", action="append", default=[], help="further LuaUI widget file to load")
    p.add_argument("--content", default=os.path.join(ROOT, "launcher", "content.json"),
                   help="match file: game and map of the start script (the test scenes expect its default map)")
    a = p.parse_args()
    try:
        match = content_check.load_expected(a.content)
    except content_check.Refused as refused:
        sys.exit("CONTENT REFUSED: %s" % refused)
    if a.mode in ("jump", "targets", "gestures", "retreat", "ferry"):
        a.scene = "orders" if a.mode == "jump" else a.mode
    if a.mode in ("behaviour", "jump", "targets", "gestures", "retreat", "ferry", "avoid"):
        a.ai = "NullAI"  # a passive opponent: nothing but the spawned targets disturbs the test units
    if a.mode in ("selfd", "chat", "share"):
        a.ai = "NullAI"
    with socket.socket() as s:
        s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        s.bind(("127.0.0.1", a.port))  # belegt: Abbruch vor dem Start
    if meminfo("MemAvailable") < 4500:
        sys.exit("zu wenig RAM: %d MB verfuegbar" % meminfo("MemAvailable"))
    out = os.path.abspath(a.out)
    w = os.path.join(out, "wd")
    os.makedirs(os.path.join(w, "LuaUI", "Widgets"))
    os.makedirs(os.path.join(w, "LuaUI", "Config"))
    with open(a.bridge, encoding="utf-8") as f:
        bridge = f.read()
    if a.port != 47800:
        if bridge.count("local PORT = 47800") != 1:
            sys.exit("Portzeile in der Bridge nicht gefunden")
        bridge = bridge.replace("local PORT = 47800", "local PORT = %d" % a.port)
    with open(os.path.join(w, "LuaUI", "Widgets", "zkg_bridge.lua"), "w", encoding="utf-8") as f:
        f.write(bridge)
    shutil.copy(os.path.join(ROOT, "tests", "zkg_testende.lua"), os.path.join(w, "LuaUI", "Widgets"))
    if a.mode == "widgets":
        shutil.copy(os.path.join(ROOT, "tests", "zkg_probe.lua"), os.path.join(w, "LuaUI", "Widgets"))
    if a.mode == "sight":
        shutil.copy(os.path.join(ROOT, "tests", "zkg_sichtprobe.lua"), os.path.join(w, "LuaUI", "Widgets"))
    if a.mode == "features":
        shutil.copy(os.path.join(ROOT, "tests", "zkg_featureprobe.lua"), os.path.join(w, "LuaUI", "Widgets"))
        a.ai = "NullAI"
    if a.mode == "afk":
        shutil.copy(os.path.join(ROOT, "tests", "zkg_afkprobe.lua"), os.path.join(w, "LuaUI", "Widgets"))
    if a.mode in ("behaviour", "jump", "targets", "gestures", "retreat", "ferry", "avoid"):
        shutil.copy(os.path.join(ROOT, "tests", "zkg_behaviourprobe.lua"), os.path.join(w, "LuaUI", "Widgets"))
        sys.dont_write_bytecode = True
        import avoid_check, behaviour_check, gadgets_check, support_check, units_check
        with open(os.path.join(w, "zkg_scene.lua"), "w") as f:
            if a.mode == "avoid":
                f.write(avoid_check.scene_lua())
            elif a.scene == "units":
                f.write(units_check.scene_lua(a.without_widgets))
            elif a.scene == "gadgets":
                f.write(gadgets_check.scene_lua())
            elif a.scene == "support":
                f.write(support_check.scene_lua())
            else:
                f.write(behaviour_check.scene_lua("gestures" if a.mode == "retreat" else a.scene))
    if a.mode == "selfd":
        shutil.copy(os.path.join(ROOT, "tests", "zkg_selfdprobe.lua"), os.path.join(w, "LuaUI", "Widgets"))
        with open(os.path.join(w, "zkg_scene.lua"), "w") as f:
            f.write("return { without_widget = %s }\n" % ("true" if a.without_widgets else "false"))
    for widget in a.local_widget:
        shutil.copy(widget, os.path.join(w, "LuaUI", "Widgets"))
    with open(os.path.join(w, "LuaUI", "Config", "ZK_data.lua"), "w") as f:
        f.write('return { ["Local Widgets Config"] = { useLocalWidgets = true, useLocalWidgetsFirst = true } }\n')
    with open(os.path.join(w, "springsettings.cfg"), "w") as f:
        f.write("LogFlushLevel = 0\n")
        if a.mode == "retreat":  # not the default: shows that the client gets the player's value
            f.write("DoubleClickTime = 270\n")
    with open(os.path.join(w, "script.txt"), "w") as f:
        f.write(SCRIPT % (match["map"]["name"], match["game"]["name"], 2 if a.mode == "startpos" else 3, AIS[a.ai], AFK_OPTIONS if a.mode == "afk" else ""))
    if a.mode == "share":  # a third team: a passive ally
        shutil.copy(os.path.join(ROOT, "tests", "zkg_shareprobe.lua"), os.path.join(w, "LuaUI", "Widgets"))
        with open(os.path.join(w, "script.txt")) as f:
            script = f.read()
        script = script.replace("NumTeams=2", "NumTeams=3").replace(" [ALLYTEAM0]", (
            " [TEAM2] { TeamLeader=0; AllyTeam=0; RgbColor=0 1 0; Side=Cybernetic; }\n"
            " [AI1] { Name=Friend; %s Team=2; Host=0; }\n [ALLYTEAM0]") % AIS["NullAI"])
        with open(os.path.join(w, "script.txt"), "w") as f:
            f.write(script)
    flag = os.path.join(w, "zkg_ende.flag")
    if a.mode in ("client", "jump", "targets", "gestures", "retreat", "ferry"):
        client = os.path.join(ROOT, "client")
        if a.port != 47800:  # samt Importstand (.godot), der Client muss vorher importiert sein
            client = shutil.copytree(client, os.path.join(out, "client"))
            link = os.path.join(client, "net", "bridge_link.gd")
            with open(link, encoding="utf-8") as f:
                source = f.read()
            if source.count("const PORT := 47800") != 1:
                sys.exit("Portzeile im Client nicht gefunden")
            with open(link, "w", encoding="utf-8") as f:
                f.write(source.replace("const PORT := 47800", "const PORT := %d" % a.port))
        switch = {"client": "--couple-test=", "jump": "--jump-couple-test=", "targets": "--targets-couple-test=",
                  "gestures": "--gestures-couple-test=", "retreat": "--retreat-couple-test=",
                  "ferry": "--ferry-couple-test="}
        test_cmd = [a.godot, "--headless", "--path", client, "--", switch[a.mode] + flag]
        test_cmd += ["--without-gesture"] if a.mode in ("gestures", "retreat", "ferry") and a.no_commands else []
    elif a.mode == "sight":
        test_cmd = [sys.executable, "-B", "-u", os.path.join(ROOT, "tests", "sight_check.py"),
                    "--port", str(a.port), "--infolog", os.path.join(w, "infolog.txt")]
    elif a.mode in ("commander", "nocommander"):
        test_cmd = [sys.executable, "-B", "-u", os.path.join(ROOT, "tests", "commander_check.py"),
                    "--port", str(a.port)] + (["--choose", "dyntrainer_recon"] if a.mode == "commander" else [])
    elif a.mode in ("startpos", "pause"):
        test_cmd = [sys.executable, "-B", "-u", os.path.join(ROOT, "tests", "start_check.py"),
                    "--port", str(a.port), "--mode", a.mode]
    elif a.mode == "afk":
        test_cmd = [sys.executable, "-B", "-u", os.path.join(ROOT, "tests", "afk_check.py"),
                    "--port", str(a.port), "--infolog", os.path.join(w, "infolog.txt")]
    elif a.mode == "chat":
        test_cmd = [sys.executable, "-B", "-u", os.path.join(ROOT, "tests", "chat_check.py"),
                    "--port", str(a.port), "--infolog", os.path.join(w, "infolog.txt")]
    elif a.mode == "share":
        test_cmd = [sys.executable, "-B", "-u", os.path.join(ROOT, "tests", "share_check.py"),
                    "--port", str(a.port), "--infolog", os.path.join(w, "infolog.txt")]
    elif a.mode == "features":
        test_cmd = [sys.executable, "-B", "-u", os.path.join(ROOT, "tests", "features_check.py"),
                    "--port", str(a.port), "--infolog", os.path.join(w, "infolog.txt")]
    elif a.mode == "avoid":
        test_cmd = [sys.executable, "-B", "-u", os.path.join(ROOT, "tests", "avoid_check.py"),
                    "--port", str(a.port), "--infolog", os.path.join(w, "infolog.txt"), "--expect", a.expect]
    elif a.mode == "selfd":
        test_cmd = [sys.executable, "-B", "-u", os.path.join(ROOT, "tests", "selfd_check.py"),
                    "--infolog", os.path.join(w, "infolog.txt")] + (["--without-widget"] if a.without_widgets else [])
    elif a.mode == "behaviour":
        script = {"units": "units_check.py", "gadgets": "gadgets_check.py",
                  "support": "support_check.py"}.get(a.scene)
        test_cmd = [sys.executable, "-B", "-u",
                    os.path.join(ROOT, "tests", script or "behaviour_check.py"),
                    "--port", str(a.port), "--infolog", os.path.join(w, "infolog.txt")]
        test_cmd += [] if script else ["--scene", a.scene]
        test_cmd += ["--no-commands"] if a.no_commands else []
        test_cmd += ["--no-zone"] if a.no_zone else []
        test_cmd += ["--without-widgets"] if a.without_widgets else []
        test_cmd += ["--without-gadgets"] if a.without_gadgets else []
    else:
        extra = ["--end-wait", "90"] if a.mode == "driver" else ["--widgets", os.path.join(w, "infolog.txt")]
        test_cmd = [sys.executable, "-B", "-u", os.path.join(ROOT, "tests", "e2e_driver.py"),
                    "--port", str(a.port)] + extra
    env = dict(os.environ, SPRING_DATADIR=w + ":" + os.path.abspath(a.data) + ":" + os.path.abspath(a.engine))
    if a.libs:
        env["LD_LIBRARY_PATH"] = a.libs
    test_log, engine_log = os.path.join(out, "test.log"), os.path.join(out, "engine.log")
    test = engine = None
    peak = {"engine": 0, "test": 0}
    low = meminfo("MemAvailable")
    start = time.monotonic()
    with open(test_log, "w") as tl, open(engine_log, "w") as el, open(os.path.join(out, "ram.txt"), "w") as ram:
        ram.write("vorher MemAvailable_MB=%d SwapFree_MB=%d\n" % (low, meminfo("SwapFree")))
        try:
            test = subprocess.Popen(test_cmd, stdout=tl, stderr=subprocess.STDOUT, preexec_fn=die_with_parent)
            time.sleep(3)
            engine = subprocess.Popen(["nice", "-n", "5", os.path.join(os.path.abspath(a.engine), "spring-headless"),
                                       "--write-dir", w, "--config", os.path.join(w, "springsettings.cfg"),
                                       os.path.join(w, "script.txt")], cwd=w, env=env, stdout=el,
                                      stderr=subprocess.STDOUT, preexec_fn=die_with_parent)
            while test.poll() is None and time.monotonic() - start < a.timeout:
                if engine.poll() is not None:
                    time.sleep(10)
                    break
                now = {"engine": rss(engine.pid), "test": rss(test.pid)}
                free = meminfo("MemAvailable")
                low = min(low, free)
                peak = {k: max(peak[k], now[k]) for k in peak}
                ram.write("t=%d engine_MB=%d test_MB=%d MemAvailable_MB=%d SwapFree_MB=%d\n" % (
                    time.monotonic() - start, now["engine"], now["test"], free, meminfo("SwapFree")))
                ram.flush()
                if a.mode == "driver" and not os.path.exists(flag):
                    with open(test_log, errors="replace") as f:
                        if "warte auf Spielende" in f.read():
                            open(flag, "w").close()
                time.sleep(5)
        finally:
            for process in (test, engine):  # nur die eigenen Prozesse
                if process and process.poll() is None:
                    process.terminate()
                    try:
                        process.wait(20)
                    except subprocess.TimeoutExpired:
                        process.kill()
                        process.wait()
            ram.write("Spitze engine_MB=%d test_MB=%d, MemAvailable minimal %d MB\n" % (peak["engine"], peak["test"], low))
    info = os.path.join(w, "infolog.txt")
    if os.path.exists(info):
        shutil.copy(info, out)
    code = test.returncode if test else 1
    print("Test-Exit %s, Engine-Exit %s, Dauer %d s, Logs in %s" % (code, engine and engine.returncode,
          time.monotonic() - start, out))
    return 0 if code == 0 else 1

if __name__ == "__main__":
    sys.exit(main())
