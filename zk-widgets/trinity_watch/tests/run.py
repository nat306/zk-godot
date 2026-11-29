#!/usr/bin/env python3
"""Runs a probe widget together with "Trinity Watch" in the headless engine with the original game.

Call it through tools/zkg_run.py. Probe lines in the infolog start with "TW "; "TW RESULT <name> PASS|FAIL <text>"
is a judgement and "TW DONE" ends the run. With --net a second engine joins the first one over localhost as a
team mate without the widget; it only reports the map drawings it receives. The probe cheats: never use it in a
game installation.
"""
import argparse, os, re, shutil, subprocess, sys, time

SCRIPT = """[GAME]
{
 MapName=Red Comet; GameType=zk:stable; StartPosType=3; GameStartDelay=3; MyPlayerName=Dev; IsHost=1;
 HostPort=%(port)d; NumPlayers=%(players)d; NumTeams=2; NumAllyTeams=2;
 [PLAYER0] { Name=Dev; Spectator=0; Team=0; }
%(mate)s [TEAM0] { TeamLeader=0; AllyTeam=0; RgbColor=0 0 1; Side=Cybernetic; }
 [TEAM1] { TeamLeader=0; AllyTeam=1; RgbColor=1 0 0; Side=Cybernetic; }
 [AI0] { Name=Opponent; ShortName=NullAI; Version=0.1; Team=1; Host=0; }
 [ALLYTEAM0] { NumAllies=0; }
 [ALLYTEAM1] { NumAllies=0; }
}
"""
CLIENT_SCRIPT = """[GAME]
{
 HostIP=127.0.0.1; HostPort=%d; MyPlayerName=Mate; IsHost=0;
}
"""
LUA_ERROR = re.compile(r"Error in |LUA_ERR|\[string \"|Failed to load|Removed widget|attempt to |stack traceback", re.I)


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


def read(path):
    if not os.path.exists(path):
        return ""
    with open(path, errors="replace") as f:
        return f.read()


def prepare(w, probe, widget, script, extra):
    widgets = os.path.join(w, "LuaUI", "Widgets")
    os.makedirs(widgets)
    os.makedirs(os.path.join(w, "LuaUI", "Config"))
    shutil.copy(probe, os.path.join(widgets, "zz_probe.lua"))
    if widget is not None:
        with open(os.path.join(widgets, "unit_trinity_watch.lua"), "w", encoding="utf-8") as f:
            f.write(widget)
    files = {
        os.path.join("LuaUI", "Config", "ZK_data.lua"):
            'return { ["Local Widgets Config"] = { useLocalWidgets = true, useLocalWidgetsFirst = true } }\n',
        "springsettings.cfg": "LogFlushLevel = 0\n",
        "script.txt": script,
    }
    files.update(extra)
    for name, text in files.items():
        with open(os.path.join(w, name), "w") as f:
            f.write(text)


def main():
    p = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    p.add_argument("--engine", required=True)
    p.add_argument("--data", required=True)
    p.add_argument("--out", required=True)
    p.add_argument("--port", type=int, default=27968)
    p.add_argument("--net", action="store_true")
    p.add_argument("--scenes", default="", help="comma separated scene names handed to the probe")
    p.add_argument("--mutate", nargs=2, metavar=("OLD", "NEW"), action="append", default=[],
                   help="negative control: replace exactly one occurrence in the widget source")
    p.add_argument("--timeout", type=int, default=600)
    a = p.parse_args()
    if a.port == 47800:
        sys.exit("port 47800 is reserved")
    if available() < 5000:
        sys.exit("not enough memory: %d MB available" % available())
    print("memory available before start: %d MB" % available())
    here = os.path.dirname(os.path.abspath(__file__))
    with open(os.path.join(here, "..", "unit_trinity_watch.lua"), encoding="utf-8") as f:
        source = f.read()
    for old, new in a.mutate:
        if source.count(old) != 1:
            sys.exit("negative control: text not found exactly once: %r" % old)
        source = source.replace(old, new)
    out = os.path.abspath(a.out)
    scenes = ", ".join('"%s"' % s for s in a.scenes.split(",") if s)
    host = os.path.join(out, "host")
    mate = os.path.join(out, "mate")
    prepare(host, os.path.join(here, "probe_scenes.lua"), source,
            SCRIPT % {"port": a.port, "players": 2 if a.net else 1,
                      "mate": " [PLAYER1] { Name=Mate; Spectator=0; Team=0; }\n" if a.net else ""},
            {"twscenes.lua": "return { %s }\n" % scenes})
    if a.net:
        prepare(mate, os.path.join(here, "probe_mate.lua"), None, CLIENT_SCRIPT % a.port, {})
    engine_dir = os.path.abspath(a.engine)
    processes, logs = [], []
    info = os.path.join(host, "infolog.txt")
    done, exited = False, None
    start = time.monotonic()
    try:
        for w in [host] + ([mate] if a.net else []):
            env = dict(os.environ, SPRING_DATADIR=":".join((w, os.path.abspath(a.data), engine_dir)))
            logs.append(open(os.path.join(w, "engine.log"), "w"))
            processes.append(subprocess.Popen(
                ["nice", "-n", "5", os.path.join(engine_dir, "spring-headless"), "--write-dir", w, "--config",
                 os.path.join(w, "springsettings.cfg"), os.path.join(w, "script.txt")],
                cwd=w, env=env, stdout=logs[-1], stderr=subprocess.STDOUT))
        while not done and all(x.poll() is None for x in processes) and time.monotonic() - start < a.timeout:
            time.sleep(0.3)
            done = "TW DONE" in read(info)
        if done and a.net:
            time.sleep(5)  # let the last network messages arrive
        exited = [x.poll() for x in processes]
    finally:
        for x in processes:
            stop(x)
        for x in logs:
            x.close()
    failed, results, own = [], [], []
    for w in [host] + ([mate] if a.net else []):
        lines = read(os.path.join(w, "infolog.txt")).splitlines()
        for line in lines:
            if "TW " in line or "Trinity Watch" in line:
                print(os.path.basename(w) + ": " + line[line.index("TW " if "TW " in line else "Trinity Watch"):])
        results += re.findall(r"TW RESULT (\S+) (PASS|FAIL)", "\n".join(lines))
        errors = [line for line in lines if LUA_ERROR.search(line)]
        own += [line for line in errors if re.search(r"trinity|probe", line, re.I)]
        for line in errors[:20]:
            print("LUA? " + line)
    failed = [name for name, verdict in results if verdict == "FAIL"]
    mate_ok = not a.net or any(n.startswith("mate.") for n, _ in results)
    print("done=%s engine_exit_before_end=%s duration=%ds checks=%d failed=%d own_error_lines=%d" % (
        done, exited, time.monotonic() - start, len(results), len(failed), len(own)))
    if failed:
        print("failed: " + " ".join(failed))
    return 0 if done and results and mate_ok and not failed and not own else 1


if __name__ == "__main__":
    sys.exit(main())
