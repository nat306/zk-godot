#!/usr/bin/env python3
"""Runs one probe widget together with a "Constructor Rescue" widget in the real engine with the original game.

Headless (default) or, with --gui, the graphical engine on a private Xvfb display. Call it through
tools/zkg_run.py of zk-godot. Probe lines in the infolog start with "GP "; "GP RESULT <name> PASS|FAIL <text>"
is a judgement and "GP DONE" ends the run. The probe cheats: never use it in a game installation.
"""
import argparse, os, re, shutil, subprocess, sys, time

SCRIPT = """[GAME]
{
 MapName=Red Comet; GameType=zk:stable; StartPosType=3; GameStartDelay=3; MyPlayerName=Dev; IsHost=1;
 HostPort=%d; NumPlayers=1; NumTeams=2; NumAllyTeams=2;
 [PLAYER0] { Name=Dev; Spectator=0; Team=0; }
 [TEAM0] { TeamLeader=0; AllyTeam=0; RgbColor=0 0 1; Side=Cybernetic; }
 [TEAM1] { TeamLeader=0; AllyTeam=1; RgbColor=1 0 0; Side=Cybernetic; }
 [AI0] { Name=Opponent; ShortName=NullAI; Version=0.1; Team=1; Host=0; }
 [ALLYTEAM0] { NumAllies=0; }
 [ALLYTEAM1] { NumAllies=0; }
}
"""
GUI_SETTINGS = """Fullscreen = 0
XResolutionWindowed = 1600
YResolutionWindowed = 900
XResolution = 1600
YResolution = 900
Sound = 0
Shadows = 0
Water = 0
SoftParticles = 0
VSync = 0
"""
LUA_ERROR = re.compile(r"Error in |LUA_ERR|\[string \"|Failed to load|Removed widget|attempt to |stack traceback|"
                       r"Error, missing command", re.I)


def available():
    with open("/proc/meminfo") as f:
        return next(int(line.split()[1]) // 1024 for line in f if line.startswith("MemAvailable:"))


def stop(process):
    """Ends one own child process."""
    if process and process.poll() is None:
        process.terminate()
        try:
            process.wait(20)
        except subprocess.TimeoutExpired:
            process.kill()
            process.wait()


def main():
    p = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    p.add_argument("--engine", required=True)
    p.add_argument("--data", required=True)
    p.add_argument("--out", required=True)
    p.add_argument("--libs", default="")
    p.add_argument("--port", type=int, default=47938)
    p.add_argument("--probe", required=True)
    p.add_argument("--widget", help="widget under test, omit for a run without it")
    p.add_argument("--mutate", nargs=2, metavar=("OLD", "NEW"), action="append", default=[],
                   help="negative control: replace exactly one occurrence in the widget source")
    p.add_argument("--scenes", default="", help="comma separated scene names handed to the probe")
    p.add_argument("--gui", action="store_true")
    p.add_argument("--timeout", type=int, default=600)
    p.add_argument("--memory-wait", type=int, default=300)
    a = p.parse_args()
    if a.port == 47800:
        sys.exit("port 47800 is reserved")
    deadline = time.monotonic() + a.memory_wait
    while available() < 5000:
        if time.monotonic() > deadline:
            sys.exit("not enough memory: %d MB available" % available())
        time.sleep(5)
    print("memory available before start: %d MB" % available())
    out = os.path.abspath(a.out)
    w = os.path.join(out, "wd")
    widgets = os.path.join(w, "LuaUI", "Widgets")
    os.makedirs(widgets)
    os.makedirs(os.path.join(w, "LuaUI", "Config"))
    shutil.copy(a.probe, os.path.join(widgets, "zz_probe.lua"))
    if a.widget:
        with open(a.widget, encoding="utf-8") as f:
            source = f.read()
        for old, new in a.mutate:
            if source.count(old) != 1:
                sys.exit("negative control: text not found exactly once: %r" % old)
            source = source.replace(old, new)
        with open(os.path.join(widgets, "unit_constructor_rescue.lua"), "w", encoding="utf-8") as f:
            f.write(source)
    scenes = ", ".join('"%s"' % s for s in a.scenes.split(",") if s)
    settings = "LogFlushLevel = 0\n" + (GUI_SETTINGS if a.gui else "")
    files = {
        "gpscenes.lua": "return { %s }\n" % scenes,
        os.path.join("LuaUI", "Config", "ZK_data.lua"):
            'return { ["Local Widgets Config"] = { useLocalWidgets = true, useLocalWidgetsFirst = true } }\n',
        "springsettings.cfg": settings,
        "script.txt": SCRIPT % a.port,
    }
    for name, text in files.items():
        with open(os.path.join(w, name), "w") as f:
            f.write(text)
    engine_dir = os.path.abspath(a.engine)
    env = dict(os.environ, SPRING_DATADIR=":".join((w, os.path.abspath(a.data), engine_dir)))
    if a.libs:
        env["LD_LIBRARY_PATH"] = a.libs
    info = os.path.join(w, "infolog.txt")
    xvfb = engine = None
    done = False
    exited = None
    start = time.monotonic()
    try:
        binary = "spring-headless"
        if a.gui:
            binary = "spring"
            read, write = os.pipe()
            xvfb = subprocess.Popen(["Xvfb", "-displayfd", str(write), "-screen", "0", "1600x900x24", "-nolisten",
                                     "tcp"], pass_fds=(write,), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            os.close(write)
            with os.fdopen(read) as f:
                env["DISPLAY"] = ":" + f.readline().strip()
            env.update(LIBGL_ALWAYS_SOFTWARE="1", ALSOFT_DRIVERS="null", SDL_AUDIODRIVER="dummy")
            env.pop("WAYLAND_DISPLAY", None)
        with open(os.path.join(out, "engine.log"), "w") as log:
            engine = subprocess.Popen(["nice", "-n", "5", os.path.join(engine_dir, binary), "--write-dir", w,
                                       "--config", os.path.join(w, "springsettings.cfg"),
                                       os.path.join(w, "script.txt")],
                                      cwd=w, env=env, stdout=log, stderr=subprocess.STDOUT)
            while not done and engine.poll() is None and time.monotonic() - start < a.timeout:
                time.sleep(3)
                if os.path.exists(info):
                    with open(info, errors="replace") as f:
                        done = "GP DONE" in f.read()
            exited = engine.poll()
    finally:
        stop(engine)
        stop(xvfb)
    text = ""
    if os.path.exists(info):
        shutil.copy(info, out)
        with open(info, errors="replace") as f:
            text = f.read()
    lines = text.splitlines()
    for line in lines:
        if "GP " in line or "Constructor Rescue" in line:
            print(line[line.index("GP "):] if "GP " in line else line)
    results = re.findall(r"GP RESULT (\S+) (PASS|FAIL)", text)
    errors = [line for line in lines if LUA_ERROR.search(line)]
    own = [line for line in errors if re.search(r"rescue|probe|39871|31955", line, re.I)]
    for line in errors[:40]:
        print("LUA? " + line)
    failed = [name for name, verdict in results if verdict == "FAIL"]
    print("done=%s engine_exit_before_end=%s duration=%ds checks=%d failed=%d lua_error_lines=%d own_error_lines=%d" % (
        done, exited, time.monotonic() - start, len(results), len(failed), len(errors), len(own)))
    if failed:
        print("failed: " + " ".join(failed))
    return 0 if done and results and not failed and not own else 1


if __name__ == "__main__":
    sys.exit(main())
