#!/usr/bin/env python3
"""Real headless engine run for zk-widgets/constructor_rescue with the test widget zkg_rescueprobe.lua (NullAI).

  python3 tools/zkg_run.py --long --timeout 900 -- python3 -B tests/rescue_run.py main|radar|fix|over|perf --engine <dir>
      --data <dir with maps/packages/rapid> --out <new dir> [--libs <LD_LIBRARY_PATH>] [--port 47936]
      [--widget on|off|nohold] [--source <widget file>]

--widget off (widget not installed) and nohold (resumes without looking at the work site) are negative controls:
the run then must report failed checks. Exit 0 only if every check passes, all scenes finish and the infolog has
no Lua error. --source tests another version of the widget (to show a check failing there). The perf run's checks are the
time limit of 5 ms mean per ten frames. Writes infolog.txt and engine.log to --out. Waits for 5 GB of free memory before starting."""
import argparse, os, re, shutil, subprocess, sys, time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
WIDGET = os.path.join(ROOT, "zk-widgets", "constructor_rescue", "unit_constructor_rescue.lua")
RUNS = {
    "main": ('{ globallos = true, speed = 3, stages = { { "queue", "manual", "manualdirect", "waitkey", "disabled",'
             ' "static" },'
             ' { "idlejump", "idleair" }, { "commander" }, { "chase" } } }'),
    "radar": '{ globallos = false, speed = 3, stages = { { "radar" } } }',
    "fix": ('{ globallos = true, speed = 3, stages = { { "calm", "formation", "extend" }, { "waitwait", "stray" },'
            ' { "waituser", "stun" }, { "transport" }, { "fall" }, { "morph" }, { "stunwait", "stunmove" },'
            ' { "transportwait" }, { "morphwait" }, { "morphown" } } }'),
    "over": '{ globallos = true, speed = 3, stages = { { "over" } } }',
    "perf": '{ globallos = true, speed = 1, stages = { { "perf" } } }',
}
# The line removed by the negative control "nohold" and its replacement.
HOLD = """	local unsafe = Threatened(ownKey, x, z, margin)
		or Threatened(ownKey, s.originX, s.originZ, margin)
		or (goalX and goalZ and Threatened(ownKey, goalX, goalZ, margin))
"""
NOHOLD = """	local unsafe = Threatened(ownKey, x, z, 0)
"""
SCRIPT = """[GAME]
{
 MapName=Red Comet; GameType=zk:stable; StartPosType=3; GameStartDelay=15; MyPlayerName=Dev; IsHost=1;
 HostPort=%d; NumPlayers=1; NumTeams=2; NumAllyTeams=2;
 [PLAYER0] { Name=Dev; Spectator=0; Team=0; }
 [TEAM0] { TeamLeader=0; AllyTeam=0; RgbColor=0 0 1; Side=Cybernetic; }
 [TEAM1] { TeamLeader=0; AllyTeam=1; RgbColor=1 0 0; Side=Cybernetic; }
 [AI0] { Name=Opponent; ShortName=NullAI; Version=0.1; Team=1; Host=0; }
 [ALLYTEAM0] { NumAllies=0; }
 [ALLYTEAM1] { NumAllies=0; }
}
"""
LUA_ERROR = re.compile(r"Error in |LUA_ERR|\[string \"|Failed to load|Removed widget|attempt to |stack traceback|"
                       r"Error, missing command", re.I)
# Lines the unchanged game logs in a headless engine as well (shader widgets without a GPU, a broken game widget).
BASELINE = re.compile(r"gui_tech_k\.lua|gfx_distortion_gl4|gfx_deferred_rendering_gl4|Distortion GL4|"
                      r"Deferred rendering GL4|Error: Error in Shutdown\(\)$|"
                      # The game's "Stop Self-D" widget fails in this engine when a unit is stopped after unloading.
                      r"cmd_stop_selfd\.lua|Removed widget: Stop Self-D$")


def available():
    with open("/proc/meminfo") as f:
        return next(int(line.split()[1]) // 1024 for line in f if line.startswith("MemAvailable:"))


def main():
    p = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    p.add_argument("run", choices=sorted(RUNS))
    p.add_argument("--engine", required=True)
    p.add_argument("--data", required=True)
    p.add_argument("--out", required=True)
    p.add_argument("--libs", default="")
    p.add_argument("--port", type=int, default=47936)
    p.add_argument("--widget", choices=("on", "off", "nohold"), default="on")
    p.add_argument("--source", default=WIDGET)
    p.add_argument("--timeout", type=int, default=600)
    p.add_argument("--memory-wait", type=int, default=420)
    a = p.parse_args()
    if a.port == 47800:
        sys.exit("port 47800 is reserved")
    deadline = time.monotonic() + a.memory_wait
    while available() < 5000:
        if time.monotonic() > deadline:
            sys.exit("not enough memory: %d MB available" % available())
        time.sleep(5)
    out = os.path.abspath(a.out)
    w = os.path.join(out, "wd")
    widgets = os.path.join(w, "LuaUI", "Widgets")
    os.makedirs(widgets)
    os.makedirs(os.path.join(w, "LuaUI", "Config"))
    shutil.copy(os.path.join(ROOT, "tests", "zkg_rescueprobe.lua"), widgets)
    if a.widget != "off":
        with open(a.source, encoding="utf-8") as f:
            source = f.read()
        if a.widget == "nohold":
            if source.count(HOLD) != 1:
                sys.exit("lines of the negative control not found")
            source = source.replace(HOLD, NOHOLD)
        with open(os.path.join(widgets, os.path.basename(WIDGET)), "w", encoding="utf-8") as f:
            f.write(source)
    files = {
        "crscene.lua": "return %s\n" % RUNS[a.run],
        os.path.join("LuaUI", "Config", "ZK_data.lua"):
            'return { ["Local Widgets Config"] = { useLocalWidgets = true, useLocalWidgetsFirst = true } }\n',
        "springsettings.cfg": "LogFlushLevel = 0\n",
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
    start = time.monotonic()
    done = False
    with open(os.path.join(out, "engine.log"), "w") as log:
        engine = subprocess.Popen(["nice", "-n", "5", os.path.join(engine_dir, "spring-headless"), "--write-dir", w,
                                   "--config", os.path.join(w, "springsettings.cfg"), os.path.join(w, "script.txt")],
                                  cwd=w, env=env, stdout=log, stderr=subprocess.STDOUT)
        try:
            while not done and engine.poll() is None and time.monotonic() - start < a.timeout:
                time.sleep(3)
                if os.path.exists(info):
                    with open(info, errors="replace") as f:
                        done = "CR DONE" in f.read()
        finally:
            exited = engine.poll()
            if exited is None:  # only the own process
                engine.terminate()
                try:
                    engine.wait(20)
                except subprocess.TimeoutExpired:
                    engine.kill()
                    engine.wait()
    text = ""
    if os.path.exists(info):
        shutil.copy(info, out)
        with open(info, errors="replace") as f:
            text = f.read()
    lines = text.splitlines()
    for line in lines:
        if " CR " in line or line.startswith("CR "):
            print(line[line.index("CR "):])
    results = re.findall(r"CR RESULT (\S+) (PASS|FAIL)", text)
    matched = [line for line in lines if LUA_ERROR.search(line)]
    baseline = [line for line in matched if BASELINE.search(line) and "rescue" not in line.lower()]
    errors = [line for line in matched if line not in baseline]
    for line in errors[:30]:
        print("LUA? " + line)
    failed = [name for name, verdict in results if verdict == "FAIL"]
    print("widget loaded: %d, removed: %d" % (
        sum("CR setup widget_loaded=true" in line for line in lines),
        sum("Removed widget: Constructor Rescue" in line for line in lines)))
    print("run=%s widget=%s done=%s engine_exit_before_end=%s duration=%ds checks=%d failed=%d lua_error_lines=%d "
          "baseline_lines=%d" % (a.run, a.widget, done, exited, time.monotonic() - start, len(results), len(failed),
                                 len(errors), len(baseline)))
    if failed:
        print("failed: " + " ".join(failed))
    return 0 if done and results and not failed and not errors else 1


if __name__ == "__main__":
    sys.exit(main())
