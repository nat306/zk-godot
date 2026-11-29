#!/usr/bin/env python3
"""ZKG-156: a headless engine joins a local dedicated server the way Chobby starts it, with the bridge and the
headless Godot client attached. Loopback only, no lobby, no login. Linux only.

  python3 -B tests/join_run.py join --case ok|badpass|nolocal|nohelper|diffgame|diffmap --engine DIR --data DIR
      --chobby lobby.lua --godot BIN [--libs DIR] [--content FILE] [--host-port N] [--bridge-port N] --tmp DIR
      --out DIR
  python3 -B tests/join_run.py replay --demo FILE --engine DIR --data DIR --tmp DIR --out DIR [--speed N]

Run through tools/zkg_run.py --long; the client must be imported (godot --headless --path client --import).
Before anything is started, the launcher's content check (launcher/content_check.py, --content) must accept the
game and map archives (content_accepted); otherwise no process is started. Two exceptions: diffgame skips the check
to show what the engine does without it, and diffmap gives the check an altered copy of the map and passes only if
it is refused (nothing is started).
Every other join case judges how the client engine and the server ended (client_engine_end, server_end).
Every child may open TCP connections to the bridge port only (Landlock); sockets of the own processes are
sampled with ss. Ports: UDP 47933 (server) and TCP 47934 (bridge); ZKG_TEST_PORT=N uses N for both (one UDP, one
TCP), --host-port and --bridge-port take precedence. Lines "RUN PASS|FAIL"; exit 0 without FAIL. Ends only processes it started."""
import argparse, ctypes, gzip, hashlib, os, re, secrets, shutil, signal, socket, subprocess, sys, time

import demo_file

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.append(os.path.join(ROOT, "launcher"))
import content_check


def match_names(path):
    """(game name, map name) of a match file."""
    expected = content_check.load_expected(path)
    return expected["game"]["name"], expected["map"]["name"]


CHOBBY_SHA256 = "5f8f05f3d5cdadf93fbb98048f3c69e88e47d63af3ef514c45f432b576bf5409"  # Chobby dedee7b
PLAYER = "Dev"
GAME, MAP = match_names(ROOT + "/launcher/content.json")  # join() takes them from --content
# server log (srv/infolog.txt)
INGAME = r"\[GameServer\] Player %s finished loading and is now ingame" % PLAYER
LEFT = r"\[GameServer\] (?:Player|Spectator) %s left the game:.*" % PLAYER
TIMED_OUT = r"\[GameServer\] Player %s left the game:\s+timeout" % PLAYER
# client engine log (engine.log); the stand-in game folder of other_game()
OTHER_GAME_WARNING = (r"Warning: \[PreGame::GameDataReceived\] Archive zk_other\.sdd \(checksum [0-9a-f]+\) "
                      r"differs from the host's copy \(checksum [0-9a-f]+\)")
# exit code of the client engine after "Connection rejected" (observed with engine 2026.07.04, Linux)
REJECTED_EXIT = 21
# longer than the 30 s after which the server dropped a stopped client before the match started
OTHER_GAME_STAY = 45
# how long a case without a bridge stays after the state it waits for
HOLD = 30
ENGINE_QUIT_WAIT = 90  # case ok: for the client engine to quit after the client test
SERVER_WAIT = 40  # for the server to end on its own after the client engine
# Expected end of the client engine: the exit code with which it quits on its own. In every other case the runner
# stops it (SIGTERM), and it must have been running until then.
ENGINE_QUITS = {"ok": 0, "badpass": REJECTED_EXIT}
# Expected end of the server: it shuts down on its own with exit code 0 once no client is left, after the server
# log line about the player given here. Except for nohelper: there it is still running when the runner interrupts
# it (SIGINT), and exits with INTERRUPTED_EXIT (observed with engine 2026.07.04, Linux).
NORMAL_QUIT = r"\[GameServer\] (?:Player|Spectator) %s left the game:\s+normal quit" % PLAYER
PLAYER_END = {"ok": NORMAL_QUIT, "badpass": r"Incorrect password", "nolocal": TIMED_OUT, "diffgame": TIMED_OUT}
SHUTDOWN = r"\[GameServer\] No clients connected, shutting down server"
INTERRUPTED = r"\[CrashHandler\] \[HandleSignal\] caught SIGINT"
INTERRUPTED_EXIT = 235
HOST_PORT, BRIDGE_PORT = 47933, 47934  # defaults without ZKG_TEST_PORT
results = []


def verdict(name, ok, detail=""):
    ok = bool(ok)  # a failed re.search is None, which the exit code would not count as a failure
    results.append(ok)
    print("RUN %s %s: %s" % ("PASS" if ok else "FAIL", name, detail), flush=True)
    return ok


def meminfo(key):
    with open("/proc/meminfo") as f:
        return next(int(line.split()[1]) // 1024 for line in f if line.startswith(key + ":"))


def read(path):
    try:
        with open(path, errors="replace") as f:
            return f.read()
    except OSError:
        return ""


def write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", newline="") as f:
        f.write(text)


def sha256(path):
    digest = hashlib.sha256()
    with open(path, "rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            digest.update(block)
    return digest.hexdigest()


# --- network guard -----------------------------------------------------------------------------------------

class Ruleset(ctypes.Structure):
    _fields_ = [("fs", ctypes.c_uint64), ("net", ctypes.c_uint64)]


class NetPort(ctypes.Structure):
    _fields_ = [("access", ctypes.c_uint64), ("port", ctypes.c_uint64)]


def restrict(port):
    """Landlock for this process and its children: TCP connect only to the given port. UDP is not covered."""
    libc = ctypes.CDLL(None, use_errno=True)

    def call(*args):
        result = libc.syscall(*args)
        if result < 0:
            raise OSError(ctypes.get_errno(), os.strerror(ctypes.get_errno()))
        return result

    attr = Ruleset(0, 1 << 1)  # LANDLOCK_ACCESS_NET_CONNECT_TCP
    fd = call(444, ctypes.byref(attr), ctypes.c_size_t(ctypes.sizeof(attr)), 0)
    rule = NetPort(1 << 1, port)
    call(445, fd, 2, ctypes.byref(rule), 0)  # LANDLOCK_RULE_NET_PORT
    if libc.prctl(38, 1, 0, 0, 0):  # PR_SET_NO_NEW_PRIVS
        raise OSError(ctypes.get_errno(), "prctl failed")
    call(446, fd, 0)
    os.close(fd)


def guard_control(port):
    """A restricted child must reach the allowed port and must be refused on another listening loopback port."""
    with socket.socket() as allowed, socket.socket() as other:
        allowed.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        allowed.bind(("127.0.0.1", port))
        other.bind(("127.0.0.1", 0))
        allowed.listen()
        other.listen()
        code = ("import socket,sys\n"
                "for p in map(int, sys.argv[1:]):\n"
                " try:\n"
                "  socket.create_connection(('127.0.0.1', p), 1).close(); print('connected')\n"
                " except OSError as e: print(type(e).__name__)\n")
        command = [sys.executable, "-I", "-c", code, str(port), str(other.getsockname()[1])]
        free = subprocess.run(command, capture_output=True, text=True).stdout.split()
        guarded = subprocess.run(command, capture_output=True, text=True,
                                 preexec_fn=lambda: restrict(port)).stdout.split()
    verdict("network_guard", free == ["connected", "connected"] and guarded == ["connected", "PermissionError"],
            "[bridge port, other port] unrestricted %s, restricted %s" % (free, guarded))


# --- processes ---------------------------------------------------------------------------------------------

class Processes:
    def __init__(self, port):
        self.list, self.names, self.sockets, self.port = [], {}, set(), port

    def start(self, name, command, log, env, cwd):
        print("$ " + " ".join(command), flush=True)

        def prepare():
            ctypes.CDLL(None).prctl(1, signal.SIGKILL)  # PR_SET_PDEATHSIG
            if self.port:
                restrict(self.port)

        with open(log, "w") as f:
            process = subprocess.Popen(command, cwd=cwd, env=env, stdout=f, stderr=subprocess.STDOUT,
                                       preexec_fn=prepare)
        self.list.append(process)
        self.names[process.pid] = name
        return process

    def sample(self):
        """Remembers (process, protocol, state, local, peer) of every socket of the own running processes."""
        text = subprocess.run(["ss", "-H", "-tuanp"], capture_output=True, text=True).stdout
        running = {p.pid: self.names[p.pid] for p in self.list if p.poll() is None}
        for line in text.splitlines():
            for pid, name in running.items():
                if "pid=%d," % pid in line:
                    field = line.split()
                    self.sockets.add((name, field[0], field[1], field[4], field[5]))

    def wait(self, condition, seconds):
        end = time.monotonic() + seconds
        while True:
            self.sample()
            if condition():
                return True
            if time.monotonic() > end:
                return False
            time.sleep(1)

    def stop(self, process, wait=30, how=signal.SIGTERM):
        if process.poll() is None:
            process.send_signal(how)
            try:
                process.wait(wait)
            except subprocess.TimeoutExpired:
                process.kill()
                process.wait()
        return process.returncode

    def stop_all(self):
        for process in reversed(self.list):
            self.stop(process)


def environment(a, write_path, data):
    env = dict(os.environ, HOME=a.tmp + "/home", TMPDIR=a.tmp, XDG_DATA_HOME=a.tmp + "/home/.local/share",
               XDG_CONFIG_HOME=a.tmp + "/home/.config", SPRING_WRITEDIR=write_path,
               SPRING_DATADIR=data + ":" + a.engine)
    env.pop("SPRING_ISOLATED", None)  # would make the engine read another folder
    return env


def default_ports(environ):
    """(host port, bridge port): both ZKG_TEST_PORT if it is set (UDP and TCP do not collide)."""
    given = environ.get("ZKG_TEST_PORT")
    return (given, given) if given else (HOST_PORT, BRIDGE_PORT)


# --- start scripts and widgets -----------------------------------------------------------------------------

def client_script(chobby, host_port, password):
    """The template of Chobby's GenerateScriptTxt (liblobby/lobby/lobby.lua), filled the same way."""
    with open(chobby, newline="") as f:
        source = f.read()
    body = source.split("local function GenerateScriptTxt", 1)[1].split("[[", 1)[1].split("]]", 1)[0]
    if body.startswith("\n"):  # Lua drops a newline directly after [[
        body = body[1:]
    for key, value in (("__IP__", "127.0.0.1"), ("__PORT__", str(host_port)), ("__CLIENT_PORT__", "0"),
                       ("__MY_PLAYER_NAME__", PLAYER), ("__MY_PASSWD__", password)):
        if body.count(key) != 1:
            sys.exit("placeholder %s not found once in the Chobby template" % key)
        body = body.replace(key, value)
    return body


def server_script(host_port, password, case):
    options = {"nolocal": "disable_local_widgets=1;", "nohelper": "NoHelperAIs=1;"}.get(case, "")
    return """[GAME]
{
 MapName=%s; GameType=%s; StartPosType=2; GameStartDelay=15; IsHost=1;
 HostIP=127.0.0.1; HostPort=%d; NumPlayers=1; NumTeams=2; NumAllyTeams=2;
 [PLAYER0] { Name=%s; Password=%s; Spectator=0; Team=0; }
 [TEAM0] { TeamLeader=0; AllyTeam=0; RgbColor=0 0 1; Side=Cybernetic; }
 [TEAM1] { TeamLeader=0; AllyTeam=1; RgbColor=1 0 0; Side=Cybernetic; }
 [AI0] { Name=Opponent; ShortName=CircuitAI; Version=stable; Team=1; Host=0; }
 [ALLYTEAM0] { NumAllies=0; }
 [ALLYTEAM1] { NumAllies=0; }
 [MODOPTIONS] { %s }
}
""" % (MAP, GAME, host_port, PLAYER, password, options)


QUIT_WIDGET = """function widget:GetInfo()
  return { name = "ZKG Join Quit", desc = "only for tests/join_run.py: ends the engine after game over",
    layer = 0, enabled = true }
end
local over, t = false, 0
function widget:GameOver(winners)
  over = true
  Spring.Echo("ZKG join gameover frame=" .. Spring.GetGameFrame() .. " winners=" .. table.concat(winners, ","))
end
function widget:Update(dt)
  if over then t = t + dt; if t > 8 then over = false; Spring.SendCommands("quitforce") end end
end
"""

REPLAY_WIDGET = """function widget:GetInfo()
  return { name = "ZKG Join Replay", desc = "only for tests/join_run.py: speeds up a replay", layer = 0,
    enabled = true }
end
local set = false
function widget:Initialize()
  Spring.Echo("ZKG join replay=" .. tostring(Spring.IsReplay()))
end
function widget:GameFrame(f)
  if not set and f >= 1 then set = true; Spring.SendCommands("setmaxspeed %SPEED%", "setminspeed %SPEED%") end
  if f % 900 == 0 then Spring.Echo("ZKG join frame=" .. f .. " units=" .. #Spring.GetAllUnits()) end
end
function widget:GameOver(winners)
  Spring.Echo("ZKG join gameover frame=" .. Spring.GetGameFrame() .. " winners=" .. table.concat(winners, ","))
end
function widget:Shutdown()
  Spring.Echo("ZKG join lastframe=" .. Spring.GetGameFrame())
end
"""


def write_dir(path, widgets):
    write(path + "/LuaUI/Config/ZK_data.lua",
          'return { ["Local Widgets Config"] = { useLocalWidgets = true, useLocalWidgetsFirst = true } }\n')
    for name, source in widgets:
        write(path + "/LuaUI/Widgets/" + name, source)
    write(path + "/springsettings.cfg", "LogFlushLevel = 0\n")


def demo_header(path):
    try:
        with gzip.open(path) as f:
            return f.read(15) == b"spring demofile"
    except (OSError, EOFError):
        return False


def other_game(path, data):
    """A data folder with the real maps and a game of the same name but different content."""
    os.makedirs(path + "/games/zk_other.sdd")
    os.symlink(os.path.realpath(data + "/maps"), path + "/maps")
    name, _, version = GAME.partition(" ")
    write(path + "/games/zk_other.sdd/modinfo.lua",
          "return { name = '%s', version = '%s', shortname = 'ZK', modtype = 1 }\n" % (name, version))
    return path


def other_map(path, data, archive):
    """A data folder with the real game and a copy of the map archive with one more byte at its end."""
    os.makedirs(path + "/maps")
    for name in ("packages", "pool"):
        os.symlink(os.path.realpath(data + "/" + name), path + "/" + name)
    shutil.copyfile(data + "/" + archive, path + "/" + archive)
    with open(path + "/" + archive, "ab") as f:
        f.write(b"\0")
    return path


def content_accepted(expected, a, write_path, data):
    """The launcher's check of the archives the client engine would read; prints its lines."""
    try:
        for line in content_check.check(expected, a.engine, [write_path, data], GAME, MAP,
                                        env=environment(a, write_path, data)):
            print("CONTENT OK: " + line)
    except content_check.Refused as refused:
        for reason in refused.reasons:
            print("CONTENT REFUSED: " + reason)
        return refused.reasons
    return []


def check_start(a, ports):
    free = meminfo("MemAvailable")
    if free < 5120:
        sys.exit("not enough RAM: %d MB available" % free)
    if shutil.disk_usage(a.out).free < 5 * 2**30:
        sys.exit("less than 5 GB disk free")
    for kind, port in ports:
        with socket.socket(socket.AF_INET, kind) as s:
            if kind == socket.SOCK_STREAM:
                s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
            s.bind(("127.0.0.1", port))  # taken: abort before anything starts
    print("MemAvailable %d MB" % free)
    for name in ("spring-headless", "spring-dedicated"):
        print("%s sha256 %s" % (name, sha256(os.path.join(a.engine, name))))


def show(label, text, pattern, limit=6):
    found = [line for line in text.splitlines() if re.search(pattern, line, re.I)]
    for line in found[:limit]:
        print("LOG %s: %s" % (label, line.strip()[:400]))
    return found


def ended_cleanly(ended_itself, exit_code):
    """The engine quit on its own with exit code 0: neither a crash nor a stop by the runner."""
    return ended_itself and exit_code == 0


def engine_end(case, ended_itself, exit_code, left_before_stop):
    """The client engine ended as the case expects. left_before_stop: the server had reported the player gone."""
    if case in ENGINE_QUITS:
        return ended_itself and exit_code == ENGINE_QUITS[case]
    return not ended_itself and exit_code == -signal.SIGTERM and not left_before_stop


def server_end(case, ended_first, ended_itself, exit_code, server_log):
    """The server ended as the case expects. ended_first: it was gone while the client engine was still running."""
    if case == "nohelper":
        wanted = not ended_itself and exit_code == INTERRUPTED_EXIT and re.search(INTERRUPTED, server_log)
    else:
        wanted = ended_itself and exit_code == 0 and re.search(PLAYER_END[case], server_log) \
            and re.search(SHUTDOWN, server_log)
    return bool(wanted) and not ended_first


def client_passed(ended_itself, exit_code, godot_log):
    """The client test ran to its result line and quit on its own, with at least one PASS and nothing else."""
    return ended_cleanly(ended_itself, exit_code) and "KOPPLUNG ERGEBNIS" in godot_log \
        and "KOPPLUNG PASS" in godot_log \
        and not re.search(r"KOPPLUNG (FAIL|UNGEPRUEFT)|SCRIPT ERROR", godot_log)


def replay_end(ended_itself, exit_code, engine_log, recorded_last):
    """(passed, frame the replay widget saw at its shutdown): the whole recording was replayed and the engine quit."""
    found = re.search(r"ZKG join lastframe=(\d+)", engine_log)
    last = int(found.group(1)) if found else None
    passed = ended_cleanly(ended_itself, exit_code) and "ZKG join replay=true" in engine_log \
        and "ZKG join gameover" in engine_log and last is not None and last >= recorded_last
    return passed, last


def join(a, out):
    global GAME, MAP  # of the match file given with --content
    check_start(a, [(socket.SOCK_DGRAM, a.host_port), (socket.SOCK_STREAM, a.bridge_port)])
    if sha256(a.chobby) != CHOBBY_SHA256:
        sys.exit("the Chobby template is not the checked revision")
    try:
        expected = content_check.load_expected(a.content)
    except content_check.Refused as refused:
        sys.exit("CONTENT REFUSED: %s" % refused)
    GAME, MAP = expected["game"]["name"], expected["map"]["name"]
    srv, cli = out + "/srv", out + "/cli"
    os.makedirs(cli)
    if a.case == "diffmap":
        altered = other_map(out + "/data-other", a.data, expected["map"]["archive"])
        reasons = content_accepted(expected, a, cli, altered)
        # the one reason must be the map: a refusal for another cause shows nothing about it
        verdict("other_map_refused", len(reasons) == 1 and reasons[0].startswith("map %r: checksum of " % MAP),
                "%d reasons; no process started" % len(reasons))
        return
    if a.case != "diffgame":
        reasons = content_accepted(expected, a, cli, a.data)
        if not verdict("content_accepted", not reasons, "%d reasons%s" % (
                len(reasons), "; no process started" if reasons else "")):
            return
    p = Processes(a.bridge_port)
    guard_control(a.bridge_port)
    os.makedirs(srv)
    with open(a.bridge) as f:
        bridge = f.read()
    if bridge.count("local PORT = 47800") != 1:
        sys.exit("port line not found in the bridge")
    bridge = bridge.replace("local PORT = 47800", "local PORT = %d" % a.bridge_port)
    print("bridge sha256 %s (before the port line), chobby lobby.lua sha256 %s" % (sha256(a.bridge), CHOBBY_SHA256))
    with open(ROOT + "/tests/zkg_testende.lua") as f:
        end_widget = f.read()
    write_dir(cli, [("zkg_bridge.lua", bridge), ("zkg_testende.lua", end_widget), ("zkg_join_quit.lua", QUIT_WIDGET)])
    write(srv + "/springsettings.cfg", "LogFlushLevel = 0\n")
    password = secrets.token_hex(8)  # throwaway value for this local match only
    joining = secrets.token_hex(8) if a.case == "badpass" else password
    write(srv + "/script.txt", server_script(a.host_port, password, a.case))
    script = client_script(a.chobby, a.host_port, joining)
    write(cli + "/script.txt", script)
    print("client script: " + repr(script.replace(joining, "<redacted>")))
    client_data = other_game(out + "/data-other", a.data) if a.case == "diffgame" else a.data
    flag = cli + "/zkg_ende.flag"
    godot_case = a.case if a.case in ("ok", "nohelper") else "nobridge"
    server_log = lambda: read(srv + "/infolog.txt")
    engine_log = lambda: read(out + "/engine.log")
    godot_log = lambda: read(out + "/godot.log")
    godot = engine = server = None
    start, low = time.monotonic(), [meminfo("MemAvailable")]
    server_first = []

    def server_gone_first():
        # the server is asked first: an engine that is running afterwards outlived it
        if server.poll() is not None and engine.poll() is None:
            server_first.append(True)

    try:
        server = p.start("dedicated", [a.engine + "/spring-dedicated", "--config", srv + "/springsettings.cfg",
                         "--nocolor", srv + "/script.txt"], out + "/server.log", environment(a, srv, a.data), srv)
        if not p.wait(lambda: "recording demo" in server_log() or server.poll() is not None, 90) \
                or server.poll() is not None:
            sys.exit("server did not start")
        env = environment(a, cli, a.data)
        if a.libs:
            env["LD_LIBRARY_PATH"] = a.libs
        godot = p.start("godot", [a.godot, "--headless", "--path", a.client, "--", "--port=%d" % a.bridge_port,
                        "--join-couple-test=" + flag, "--join-case=" + godot_case], out + "/godot.log", env, out)
        listening = lambda: any(s[0] == "godot" and s[2] == "LISTEN" for s in p.sockets)
        if not p.wait(lambda: listening() or godot.poll() is not None, 60) or godot.poll() is not None:
            sys.exit("the client does not listen")
        engine = p.start("headless", ["nice", "-n", "5", a.engine + "/spring-headless", "--write-dir", cli,
                         "--config", cli + "/springsettings.cfg", cli + "/script.txt"],
                         out + "/engine.log", environment(a, cli, client_data), cli)

        def watch(condition, seconds):
            def step():
                low[0] = min(low[0], meminfo("MemAvailable"))
                server_gone_first()
                return condition()
            return p.wait(step, seconds)

        if godot_case == "nobridge":
            # the moment after which a bridge would have connected: the match is loaded, or the join has failed
            reached = {"nolocal": lambda: "took over control" in engine_log(),
                       "badpass": lambda: "Connection rejected" in engine_log(),
                       "diffgame": lambda: re.search(INGAME, server_log())}[a.case]
            got = watch(lambda: reached() or engine.poll() is not None, 150)
            watch(lambda: False, OTHER_GAME_STAY if a.case == "diffgame" else HOLD)
            verdict("engine_reached_state", got and reached(), "after %d s" % (time.monotonic() - start))
            write(flag, "")
            watch(lambda: godot.poll() is not None, 60)
            if a.case in ENGINE_QUITS:  # it has to quit on its own: do not stop it before it had the time to
                watch(lambda: engine.poll() is not None, ENGINE_QUIT_WAIT)
        else:
            watch(lambda: godot.poll() is not None or engine.poll() is not None, 420)
            if a.case == "ok":
                watch(lambda: engine.poll() is not None, ENGINE_QUIT_WAIT)
            else:
                watch(lambda: godot.poll() is not None, 5)
    finally:
        if engine and server:
            server_gone_first()
        ended_itself = engine is not None and engine.poll() is not None
        left_before_stop = re.search(LEFT, server_log())
        stopped_at, left_after = time.monotonic(), []
        engine_exit = p.stop(engine, 40) if engine else None
        if server:
            def server_gone():
                if not left_after and re.search(LEFT, server_log()):
                    left_after.append(time.monotonic() - stopped_at)
                return server.poll() is not None

            p.wait(server_gone, SERVER_WAIT)
        server_ended_itself = server is not None and server.poll() is not None
        server_exit = p.stop(server, 40, signal.SIGINT) if server else None
        godot_ended_itself = godot is not None and godot.poll() is not None
        godot_exit = p.stop(godot) if godot else None
        p.stop_all()
        for name in ("srv", "cli"):  # remove the throwaway password from the start scripts
            text = read(out + "/%s/script.txt" % name)
            if text:
                write(out + "/%s/script.txt" % name, text.replace(password, "<redacted>").replace(joining, "<redacted>"))
    how = lambda itself: "ended itself" if itself else "stopped by runner"
    print("engine exit %s (%s), server exit %s (%s), godot exit %s (%s)" % (engine_exit, how(ended_itself),
          server_exit, how(server_ended_itself), godot_exit, how(godot_ended_itself)))
    print("duration %d s, lowest MemAvailable %d MB" % (time.monotonic() - start, low[0]))
    for line in godot_log().splitlines():
        if "KOPPLUNG" in line or "SCRIPT ERROR" in line:
            print("GODOT " + line)
    for s in sorted(p.sockets):
        print("SOCKET %s %s %s local=%s peer=%s" % s)
    server_text, engine_text = server_log(), engine_log()
    if engine and not ended_itself and not left_before_stop:
        found = re.search(LEFT, server_text)
        print("server after the runner stopped the engine: " + ("%s (seen %d s after the stop)" % (
            found.group(0), left_after[0]) if found and left_after else "no leave reported"))
    show("server", server_text, r"Spring 20|engine version|Connection (attempt|established)|Incorrect password|"
         r"helper AI|Sync error|writing server-demo|loopback|GameID|ingame|left the game", 14)
    show("engine", engine_text, r"Spring 20|using (map|game) \"|checksum|Incorrect password|rejected|content_error|"
         r"differ|mismatch|ZKG Bridge: (verbunden|connected)|ZKG join gameover|server=|client=", 16)
    show("engine-bridge", engine_text, r"ZKG Bridge", 6)
    verdict("client_test", client_passed(godot_ended_itself, godot_exit, godot_log()),
            "godot exit %s (%s)" % (godot_exit, how(godot_ended_itself)))
    verdict("client_engine_end", engine_end(a.case, ended_itself, engine_exit, left_before_stop),
            "exit %s (%s), reported gone by the server before that=%s" % (engine_exit, how(ended_itself),
                                                                          bool(left_before_stop)))
    verdict("server_end", server_end(a.case, bool(server_first), server_ended_itself, server_exit, server_text),
            "exit %s (%s), gone while the client engine ran=%s" % (server_exit, how(server_ended_itself),
                                                                   bool(server_first)))
    services = [s for s in p.sockets if s[0] == "dedicated" or s[2] == "LISTEN"]
    verdict("services_on_loopback", any(s[0] == "dedicated" for s in services) \
            and any(s[0] == "godot" for s in services) and all(s[3].startswith("127.0.0.1:") for s in services),
            str(sorted({(s[0], s[1], s[3]) for s in services})))
    verdict("tcp_peers_on_loopback", all(s[4].startswith("127.0.0.1:") for s in p.sockets
            if s[1] == "tcp" and s[2] != "LISTEN"), "client engine UDP: %s" % sorted(
            {s[3] for s in p.sockets if s[0] == "headless" and s[1] == "udp"}))
    sync = [l for l in (server_text + read(out + "/server.log") + engine_text).splitlines()
            if re.search(r"sync error|desync", l, re.I)]
    verdict("no_sync_error", bool(server_text) and not sync, "%d lines %s" % (len(sync), sync[:3]))
    logs = "".join(read(os.path.join(out, f)) for f in ("server.log", "engine.log", "godot.log")) + server_text \
        + read(cli + "/infolog.txt")
    verdict("password_not_in_logs", password not in logs and joining not in logs)
    joined = "Connection established" in server_text
    bridge_lines = engine_text.count("ZKG Bridge")
    if a.case in ("ok", "nohelper", "nolocal"):
        verdict("joined", joined and "took over control" in engine_text, "server: connection established")
    if a.case in ("ok", "nohelper"):
        verdict("bridge_loaded", bridge_lines > 0, "%d log lines" % bridge_lines)
    if a.case == "ok":
        demos = [os.path.join(d, f) for d, _, files in os.walk(srv) for f in files if f.endswith(".sdfz")]
        verdict("server_demo", len(demos) == 1 and "writing server-demo" in server_text and demo_header(demos[0]),
                " ".join("%s %d bytes sha256 %s" % (d, os.path.getsize(d), sha256(d)) for d in demos))
        verdict("match_ended", "ZKG join gameover" in engine_text, "game over in the client engine log")
    if a.case == "nohelper":
        verdict("server_refuses_helper", "using a helper AI illegally" in server_text)
    if a.case == "nolocal":
        verdict("no_local_widget", bridge_lines == 0 and "disable_local_widgets" in read(srv + "/script.txt"),
                "%d bridge lines" % bridge_lines)
    if a.case == "badpass":
        verdict("password_rejected", "Incorrect password" in server_text and not joined and bridge_lines == 0,
                "connection established=%s, %d bridge lines" % (joined, bridge_lines))
    if a.case == "diffgame":
        # The engine does not refuse a differing game archive: it warns and goes on (see tests/README.md).
        warned = show("mismatch", engine_text, OTHER_GAME_WARNING, 1)
        verdict("other_game_warned", bool(warned), "%d warning lines in the client engine log" % len(warned))
        # still running OTHER_GAME_STAY later and not reported as gone: client_engine_end
        verdict("other_game_not_refused", bool(re.search(INGAME, server_text)), "server saw the player ingame")


def replay(a, out):
    """Replays a demo to its end; the engine compares its checksums with the recorded ones."""
    check_start(a, [])
    demo = demo_file.load(a.demo)
    recorded_last, echoes = demo_file.recorded(demo)
    checked = sorted({frame for _, frame, _ in echoes})
    if not demo["complete"] or not checked:
        sys.exit("the demo cannot show a replay in sync: complete=%s, %d checksum frames" % (demo["complete"],
                                                                                          len(checked)))
    p = Processes(1)  # no TCP connections but to port 1: none in practice
    w = out + "/wd"
    write_dir(w, [("zkg_join_replay.lua", REPLAY_WIDGET.replace("%SPEED%", str(a.speed)))])
    # OnlyLocal: no network listener. A viewer name no player has: the engine skips records of its own number.
    write(w + "/script.txt", "[GAME]\n{\n DemoFile=%s;\n IsHost=1; OnlyLocal=1; HostIP=127.0.0.1; HostPort=0;\n"
          " MyPlayerName=ZKGReplayCheck;\n}\n" % os.path.abspath(a.demo))
    print("demo sha256 %s" % sha256(a.demo))
    print("demo records frames up to %d, checksums at %d frames (%d to %d)" % (recorded_last, len(checked),
                                                                              checked[0], checked[-1]))
    start, seen = time.monotonic(), [None, time.monotonic()]
    engine, stop_reason = None, ["the runner did not get to the end of its wait"]
    try:
        engine = p.start("replay", ["nice", "-n", "5", a.engine + "/spring-headless", "--write-dir", w, "--config",
                         w + "/springsettings.cfg", w + "/script.txt"], out + "/engine.log",
                         environment(a, w, a.data), w)

        def done():
            log = read(out + "/engine.log")
            found = re.findall(r"\[f=(\d+)\]", log[-20000:])
            now = found[-1] if found else None
            if now != seen[0]:
                seen[:] = [now, time.monotonic()]
            if engine.poll() is not None:
                stop_reason[0] = None
            elif meminfo("MemAvailable") < 300:
                stop_reason[0] = "less than 300 MB of memory available"
            elif "ZKG join gameover" in log and time.monotonic() - seen[1] > 20:
                stop_reason[0] = "no new frame for 20 s after game over"
            else:
                return False
            return True

        if not p.wait(done, a.limit):
            stop_reason[0] = "time limit of %d s" % a.limit
    finally:
        ended_itself = engine is not None and engine.poll() is not None
        engine_exit = p.stop(engine) if engine else None
        p.stop_all()
    log = read(out + "/engine.log")
    desync = log.count("[DESYNC WARNING]")
    show("replay", log, r"DESYNC WARNING|ZKG join", 10)
    for s in sorted(p.sockets):
        print("SOCKET %s %s %s local=%s peer=%s" % s)
    how = "ended itself" if ended_itself else "stopped by runner: %s" % stop_reason[0]
    print("engine exit %s (%s), duration %d s, last frame %s" % (engine_exit, how, time.monotonic() - start, seen[0]))
    passed, last = replay_end(ended_itself, engine_exit, log, recorded_last)
    verdict("replay_reached_end", passed, "frame %s at shutdown, recording ends at %d, engine exit %s (%s)" % (
        last, recorded_last, engine_exit, how))
    # without the whole recording there is no statement about sync: later checksums were not compared
    verdict("replay_in_sync", passed and desync == 0, "%d DESYNC WARNING lines%s" % (
        desync, "" if passed else ", replay incomplete"))


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    sub = parser.add_subparsers(dest="mode", required=True)
    j = sub.add_parser("join")
    j.add_argument("--case", choices=("ok", "badpass", "nolocal", "nohelper", "diffgame", "diffmap"),
                   default="ok")
    j.add_argument("--chobby", required=True)
    j.add_argument("--godot", required=True)
    j.add_argument("--libs")
    j.add_argument("--content", default=ROOT + "/launcher/content.json")
    j.add_argument("--client", default=ROOT + "/client")
    j.add_argument("--bridge", default=ROOT + "/bridge/recoil/zkg_bridge.lua")
    host_port, bridge_port = default_ports(os.environ)  # argparse converts a text default with type=int
    j.add_argument("--host-port", type=int, default=host_port)
    j.add_argument("--bridge-port", type=int, default=bridge_port)
    r = sub.add_parser("replay")
    r.add_argument("--demo", required=True)
    r.add_argument("--speed", type=int, default=8)
    r.add_argument("--limit", type=int, default=600)
    for s in (j, r):
        for name in ("--engine", "--data", "--tmp", "--out"):
            s.add_argument(name, required=True)
    a = parser.parse_args()
    for name in ("engine", "data", "tmp", "out", "chobby", "godot", "libs", "content", "client", "bridge", "demo"):
        if getattr(a, name, None):
            setattr(a, name, os.path.abspath(getattr(a, name)))
    if a.mode == "join" and 47800 in (a.host_port, a.bridge_port):
        sys.exit("port 47800 is reserved")
    os.makedirs(a.out)
    os.makedirs(a.tmp + "/home", exist_ok=True)

    def stopped(number, frame):
        sys.exit("terminated by signal %d" % number)

    signal.signal(signal.SIGTERM, stopped)
    (join if a.mode == "join" else replay)(a, a.out)
    print("RUN RESULT %d PASS, %d FAIL" % (results.count(True), results.count(False)))
    return 1 if False in results or not results else 0


if __name__ == "__main__":
    sys.exit(main())
