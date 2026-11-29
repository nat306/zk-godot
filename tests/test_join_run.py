#!/usr/bin/env python3
"""ZKG-156: the verdicts of tests/join_run.py about the end of a run, with stand-ins for engine, server and client.

The stand-ins only write the log lines the runner looks for and end as each fault says; they prove nothing about
the engine. Linux only (Landlock, ss); uses the loopback ports of join_run.py (ZKG_TEST_PORT to choose another).
Takes some minutes."""
import contextlib, gzip, io, json, os, re, socket, struct, sys, tempfile, unittest
from unittest import mock

import demo_file
import join_run
from test_content_check import content

RECORDED_LAST = 40
CASES = ("ok", "badpass", "nolocal", "nohelper", "diffgame")
# the rejected stand-in engine quits this long after its start: later than the runner's HOLD and the client test
# together, so that a runner that does not wait for the quit fails in every run, not only on a slow host
REJECTED_QUITS_AFTER = 7
ENGINE = """#!%(python)s
import os, signal, sys, time
write = lambda line: print(line, flush=True)
die = lambda *_: os.kill(os.getpid(), signal.SIGSEGV)
if sys.argv[-1].endswith("wd/script.txt"):  # replay
    case = os.environ["ZKG_STAND_IN"].split(",")
    write("ZKG join replay=true")
    write("[f=0000030] ZKG join gameover frame=30 winners=1")
    if "desync" in case:
        write("[DESYNC WARNING] checksum differs")
    if "short" in case:
        write("ZKG join lastframe=%(short)d")
    elif "nolastframe" not in case:
        write("ZKG join lastframe=%(last)d")
    time.sleep(3)
    if "signal" in case:
        die()
    if "hang" in case:
        if "exit0" in case:
            signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
        time.sleep(600)
    sys.exit(139 if "exit139" in case else 0)
case, fault = os.environ["ZKG_CASE"], os.environ["ZKG_FAULT"]
if fault == "client_crash_on_stop":
    signal.signal(signal.SIGTERM, die)
if fault == "client_exit0_on_stop":
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
with open(os.environ["TMPDIR"] + "/engine.new", "w") as f:
    f.write(str(os.getpid()))
os.rename(os.environ["TMPDIR"] + "/engine.new", os.environ["TMPDIR"] + "/engine.pid")
early = fault == "client_early"
if fault == "client_hang":
    signal.signal(signal.SIGTERM, lambda *_: sys.exit({"ok": 0, "badpass": 21}[case]))
if case == "badpass":
    write("Connection rejected")
else:
    write("Connection established, took over control")
if case in ("ok", "nohelper"):
    write("ZKG Bridge: connected")
if case == "ok" and not early:
    write("ZKG join gameover frame=30 winners=1")
if case == "diffgame":
    write("Warning: [PreGame::GameDataReceived] Archive zk_other.sdd (checksum ab12) differs from the host's "
          "copy (checksum cd34)")
quits = {"ok": 0, "badpass": 21}.get(case)
# a case in which the engine quits on its own ends after the client test; every other fault comes before the stop
time.sleep(0.5 if early or quits is None else {"ok": 4, "badpass": %(rejected_after)d}[case])
if fault == "client_crash":
    die()
if early:
    sys.exit(0)
if quits is not None and fault != "client_hang":
    sys.exit(quits)
time.sleep(600)
"""
SERVER = """#!%(python)s
import gzip, os, signal, socket, sys, time
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
with open(sys.argv[-1]) as script:
    s.bind(("127.0.0.1", int(script.read().split("HostPort=", 1)[1].split(";", 1)[0])))
case, fault = os.environ.get("ZKG_CASE"), os.environ.get("ZKG_FAULT")
folder = os.path.dirname(sys.argv[-1])
os.makedirs(folder + "/demos")
with open(folder + "/demos/a.sdfz", "wb") as f:
    f.write(gzip.compress(b"spring demofile\\0"))
def write(line):
    with open(folder + "/infolog.txt", "a") as f:
        f.write(line + "\\n")
die = lambda: os.kill(os.getpid(), signal.SIGSEGV)
def interrupted(*_):
    write("[CrashHandler] [HandleSignal] caught SIGINT, aborting")
    if fault == "server_crash_at_end":
        die()
    sys.exit(235)
def ending():
    if case == "ok":
        write("[GameServer] Spectator Dev left the game:  normal quit")
    if case in ("nolocal", "diffgame"):
        write("[GameServer] Player Dev left the game:  timeout")
    if case != "nohelper":
        write("[GameServer] No clients connected, shutting down server")
if case == "nohelper":
    signal.signal(signal.SIGINT, interrupted)
if fault == "server_hang":
    signal.signal(signal.SIGINT, lambda *_: sys.exit(0))
write("recording demo\\nwriting server-demo")
pidfile = os.environ["TMPDIR"] + "/engine.pid"
while not os.path.exists(pidfile):
    time.sleep(0.1)
if case == "badpass":
    write("[GameServer]  -> Incorrect password")
else:
    write("[GameServer]  -> Connection established (given id 0)")
    write("[GameServer] Player Dev finished loading and is now ingame")
if case == "nohelper":
    write("[GameServer] Dev (0) is using a helper AI illegally")
if fault in ("server_crash", "server_early"):  # gone while the client engine runs
    time.sleep(0.5)
    if fault == "server_crash":
        die()
    ending()  # even with the log lines of a regular end
    sys.exit(0)
if fault == "client_gone_early":  # the player is reported gone while the client engine runs on (frozen)
    time.sleep(0.5)
    write("[GameServer] Player Dev left the game:  timeout")
if case == "nohelper":
    time.sleep(600)
pid = int(open(pidfile).read())
while True:
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        break
    time.sleep(0.1)
ending()
if fault == "server_crash_at_end":
    die()
if fault == "server_hang":
    time.sleep(600)
sys.exit(0)
"""
GODOT = """#!%(python)s
import os, signal, socket, sys, time
argument = lambda name: [a for a in sys.argv if a.startswith(name)][0].split("=", 1)[1]
fault = os.environ["ZKG_FAULT"]
s = socket.socket()
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(("127.0.0.1", int(argument("--port="))))
s.listen()
if argument("--join-case=") == "nobridge":
    while not os.path.exists(argument("--join-couple-test=")):
        time.sleep(0.1)
else:
    time.sleep(2)
print("KOPPLUNG PASS stand-in", flush=True)
if fault == "godot_crash":
    os.kill(os.getpid(), signal.SIGSEGV)
if fault == "godot_early":
    sys.exit(0)
if fault == "godot_untestable":
    print("KOPPLUNG UNGEPRUEFT stand-in")
print("KOPPLUNG ERGEBNIS stand-in", flush=True)
if fault == "godot_hang":
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
    time.sleep(600)
"""


def demo(path, last=RECORDED_LAST, echoes=(0, 30), stream_missing=0):
    chunks = [(0.0, bytes([demo_file.NEWFRAME])) for _ in range(last + 1)]
    chunks += [(0.0, struct.pack("<BBiI", demo_file.SYNCRESPONSE, 0, frame, 7)) for frame in echoes]
    stream = b"".join(struct.pack("<fI", stamp, len(data)) + data for stamp, data in chunks)
    size = struct.calcsize(demo_file.HEADER)
    header = struct.pack(demo_file.HEADER, b"spring demofile", 5, size, b"stand-in", b"", 0, 0, len(stream),
                         *([0] * 10))
    demo_file.save({"raw": header, "begin": size, "end": size, "stream": len(stream)}, chunks, path)
    if stream_missing:
        with gzip.open(path) as f:
            raw = f.read()
        with open(path, "wb") as f:
            f.write(gzip.compress(raw[:-stream_missing]))
    return path


class Runs(unittest.TestCase):
    def setUp(self):
        self.folder = tempfile.TemporaryDirectory()
        self.addCleanup(self.folder.cleanup)
        self.root = self.folder.name
        values = {"python": sys.executable, "last": RECORDED_LAST, "short": RECORDED_LAST - 1,
                  "rejected_after": REJECTED_QUITS_AFTER}
        os.makedirs(self.root + "/engine")
        for name, source in (("engine/spring-headless", ENGINE), ("engine/spring-dedicated", SERVER),
                             ("godot", GODOT)):
            with open(self.root + "/" + name, "w") as f:
                f.write(source % values)
            os.chmod(self.root + "/" + name, 0o755)
        self.expected = content(self.root, join_run.GAME, join_run.MAP)
        with open(self.root + "/content.json", "w") as f:
            json.dump(self.expected, f)
        with open(self.root + "/lobby.lua", "w") as f:
            f.write("local function GenerateScriptTxt()\n return [[\n__IP__ __PORT__ __CLIENT_PORT__ "
                    "__MY_PLAYER_NAME__ __MY_PASSWD__\n]]\nend\n")

    def run_main(self, environment, arguments, planted=()):
        """(exit code, {verdict: passed}, output) of join_run.main() in this process."""
        out = io.StringIO()
        folder = tempfile.mkdtemp(dir=self.root)
        for name in planted:  # files that exist below the temporary folder before the run
            os.makedirs(os.path.dirname(folder + "/tmp/" + name), exist_ok=True)
            with open(folder + "/tmp/" + name, "wb") as f:
                f.write(b"x")
        argv = ["join_run.py"] + arguments + ["--engine", self.root + "/engine", "--data", self.root,
                                              "--tmp", folder + "/tmp", "--out", folder + "/out"]
        with mock.patch.object(sys, "argv", argv), mock.patch.dict(os.environ, environment), \
                mock.patch.multiple(join_run, HOLD=3, OTHER_GAME_STAY=3, ENGINE_QUIT_WAIT=8, SERVER_WAIT=5), \
                mock.patch.object(join_run, "meminfo", lambda key: 8000), \
                mock.patch.object(join_run, "CHOBBY_SHA256", join_run.sha256(self.root + "/lobby.lua")), \
                mock.patch.object(join_run, "results", []), contextlib.redirect_stdout(out):
            code = join_run.main()
        text = out.getvalue()
        return code, {n: r == "PASS" for r, n in re.findall(r"^RUN (PASS|FAIL) (\w+):", text, re.M)}, text

    def replay(self, case, *more, **demo_options):
        path = demo(tempfile.mkdtemp(dir=self.root) + "/demo.sdfz", **demo_options)
        return self.run_main({"ZKG_STAND_IN": case}, ["replay", "--demo", path] + list(more))

    def test_replay_to_the_end_passes(self):
        code, verdicts, text = self.replay("ok")
        self.assertEqual((code, verdicts), (0, {"replay_reached_end": True, "replay_in_sync": True}), text)

    def test_replay_without_clean_and_complete_end_fails(self):
        for case in ("exit139", "signal", "short", "nolastframe", "exit139,nolastframe"):
            with self.subTest(case):
                code, verdicts, text = self.replay(case)
                self.assertEqual((code, verdicts), (1, {"replay_reached_end": False, "replay_in_sync": False}), text)
                self.assertIn("0 DESYNC WARNING lines, replay incomplete", text)

    def test_replay_with_a_desync_warning_is_not_in_sync(self):
        code, verdicts, text = self.replay("desync")
        self.assertEqual((code, verdicts), (1, {"replay_reached_end": True, "replay_in_sync": False}), text)

    def test_replay_stopped_by_the_time_limit_fails(self):
        for case in ("hang", "hang,exit0"):  # exit0: ends with code 0 when the runner stops it
            with self.subTest(case):
                code, verdicts, text = self.replay(case, "--limit", "5")
                self.assertEqual((code, verdicts), (1, {"replay_reached_end": False, "replay_in_sync": False}), text)
                self.assertIn("stopped by runner: time limit of 5 s", text)

    def test_demo_that_cannot_show_sync_is_refused(self):
        for options in ({"echoes": ()}, {"stream_missing": 3}):
            with self.subTest(options), self.assertRaises(SystemExit) as stop:
                self.replay("ok", **options)
            self.assertIn("cannot show a replay in sync", str(stop.exception.code))

    def join(self, case, fault, planted=(), **environment):
        return self.run_main(dict(environment, ZKG_CASE=case, ZKG_FAULT=fault),
                             ["join", "--case", case, "--chobby", self.root + "/lobby.lua",
                              "--godot", self.root + "/godot", "--client", self.root,
                              "--content", self.root + "/content.json"], planted)

    def test_differing_archive_starts_nothing(self):
        for kind in ("game", "map"):
            for case in ("ok", "badpass", "nolocal", "nohelper"):
                with self.subTest(kind=kind, case=case):
                    archive = self.root + "/" + self.expected[kind]["archive"]
                    with open(archive, "rb") as f:
                        original = f.read()
                    with open(archive, "ab") as f:
                        f.write(b"x")
                    code, verdicts, text = self.join(case, "none")
                    with open(archive, "wb") as f:
                        f.write(original)
                    self.assertEqual((code, verdicts), (1, {"content_accepted": False}), text)
                    self.assertIn("CONTENT REFUSED: %s %r: checksum of " % (kind, self.expected[kind]["name"]), text)
                    self.assertNotIn("\n$ ", "\n" + text)  # no command line of a started process

    def test_archive_in_a_home_folder_of_the_engine_starts_nothing(self):
        for name in ("home/.spring/games/other.sdz", "home/.config/spring/maps/other.sd7"):
            with self.subTest(name):
                code, verdicts, text = self.join("ok", "none", planted=[name])
                self.assertEqual((code, verdicts), (1, {"content_accepted": False}), text)
                self.assertRegex(text, "CONTENT REFUSED: unexpected archive, remove it: .*/tmp/%s\n" % re.escape(name))
                self.assertNotIn("\n$ ", "\n" + text)

    def test_inherited_engine_folders_are_replaced(self):
        inherited = self.root + "/inherited"
        a = mock.Mock(tmp=self.root + "/t", engine=self.root + "/engine")
        with mock.patch.dict(os.environ, XDG_CONFIG_HOME=inherited, SPRING_ISOLATED=inherited, HOME=inherited):
            env = join_run.environment(a, "w", "d")
        self.assertEqual((env["HOME"], env["XDG_CONFIG_HOME"], env.get("SPRING_ISOLATED")),
                         (a.tmp + "/home", a.tmp + "/home/.config", None))

    def test_differing_map_case(self):
        code, verdicts, text = self.join("diffmap", "none")
        self.assertEqual((code, verdicts), (0, {"other_map_refused": True}), text)
        self.assertNotIn("\n$ ", "\n" + text)

    def test_differing_map_case_needs_the_map_as_only_reason(self):
        with open(self.root + "/" + self.expected["game"]["archive"], "ab") as f:
            f.write(b"x")
        code, verdicts, text = self.join("diffmap", "none")
        self.assertEqual((code, verdicts), (1, {"other_map_refused": False}), text)

    def test_ports_from_the_environment(self):
        for environ, ports in (({}, (47933, 47934)), ({"ZKG_TEST_PORT": ""}, (47933, 47934)),
                               ({"ZKG_TEST_PORT": "47946"}, ("47946", "47946"))):
            self.assertEqual(join_run.default_ports(environ), ports, environ)
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as free:
            free.bind(("127.0.0.1", 0))
            port = free.getsockname()[1]
        code, verdicts, text = self.join("ok", "none", ZKG_TEST_PORT=str(port))
        self.assertEqual(code, 0, text)
        for name, protocol in (("dedicated", "udp"), ("godot", "tcp")):
            self.assertIn("('%s', '%s', '127.0.0.1:%d')" % (name, protocol, port), text)

    def matrix(self, case):
        """Every fault must fail the verdict about the process that has it, and only that one."""
        code, verdicts, text = self.join(case, "none")
        self.assertEqual((code, [n for n, passed in verdicts.items() if not passed]), (0, []), text)
        self.assertLessEqual({"client_test", "client_engine_end", "server_end"}, set(verdicts), text)
        stopped = case not in ("ok", "badpass")
        faults = {"client_crash": "client_engine_end",
                  "client_early": "match_ended" if case == "ok" else "client_engine_end"}
        if stopped:
            faults.update(client_crash_on_stop="client_engine_end", client_exit0_on_stop="client_engine_end",
                          client_gone_early="client_engine_end")
        else:
            faults.update(client_hang="client_engine_end")
        faults.update(server_crash="server_end", server_early="server_end", server_crash_at_end="server_end")
        if case != "nohelper":  # there the server runs until the runner interrupts it
            faults.update(server_hang="server_end")
        faults.update(godot_crash="client_test", godot_early="client_test", godot_untestable="client_test")
        if case == "nolocal":  # the runner waits 60 s for the client test
            faults.update(godot_hang="client_test")
        for fault, expected in faults.items():
            with self.subTest(case=case, fault=fault):
                code, verdicts, text = self.join(case, fault)
                failed = [n for n, passed in verdicts.items() if not passed]
                print("MATRIX %s %s: exit %d, FAIL %s" % (case, fault, code, ", ".join(failed)), file=sys.stderr)
                self.assertEqual(code, 1, text)
                if (case, fault) == ("ok", "client_early"):  # may cut the client test short as well
                    self.assertIn(expected, failed, text)
                elif fault == "server_early" and case in ("nolocal", "diffgame"):
                    # its regular end reports the player gone while the client engine still runs
                    self.assertEqual(failed, ["client_engine_end", expected], text)
                else:
                    self.assertEqual(failed, [expected], text)

    def test_matrix_ok(self):
        self.matrix("ok")

    def test_matrix_badpass(self):
        self.matrix("badpass")

    def test_matrix_nolocal(self):
        self.matrix("nolocal")

    def test_matrix_nohelper(self):
        self.matrix("nohelper")

    def test_matrix_diffgame(self):
        self.matrix("diffgame")


class Ends(unittest.TestCase):
    """Each condition of the end verdicts on its own."""

    def test_client_engine_that_quits_itself(self):
        for case, expected in (("ok", 0), ("badpass", join_run.REJECTED_EXIT)):
            self.assertTrue(join_run.engine_end(case, True, expected, None), case)
            for ended_itself, code in ((False, expected), (False, -15), (True, 139), (True, -11), (True, -15),
                                       (True, None), (True, join_run.REJECTED_EXIT - expected)):
                self.assertFalse(join_run.engine_end(case, ended_itself, code, None), (case, ended_itself, code))

    def test_client_engine_that_the_runner_stops(self):
        for case in ("nolocal", "nohelper", "diffgame"):
            self.assertTrue(join_run.engine_end(case, False, -15, None), case)
            for ended_itself, code, left in ((True, -15, None), (True, 0, None), (False, 0, None),
                                             (False, -9, None), (False, -11, None), (False, None, None),
                                             (False, -15, "left")):
                self.assertFalse(join_run.engine_end(case, ended_itself, code, left), (case, ended_itself, code, left))

    def test_server_that_quits_itself(self):
        shutdown = "[GameServer] No clients connected, shutting down server\n"
        lines = {"ok": "[GameServer] Spectator Dev left the game:  normal quit\n",
                 "badpass": "[GameServer]  -> Incorrect password\n",
                 "nolocal": "[GameServer] Player Dev left the game:  timeout\n",
                 "diffgame": "[GameServer] Player Dev left the game:  timeout\n"}
        for case, line in lines.items():
            self.assertTrue(join_run.server_end(case, False, True, 0, line + shutdown), case)
            for first, itself, code, log in ((True, True, 0, line + shutdown), (False, False, 0, line + shutdown),
                                             (False, True, 235, line + shutdown), (False, True, -11, line + shutdown),
                                             (False, True, None, line + shutdown), (False, True, 0, line),
                                             (False, True, 0, shutdown)):
                self.assertFalse(join_run.server_end(case, first, itself, code, log), (case, first, itself, code, log))

    def test_server_that_the_runner_interrupts(self):
        log = "[CrashHandler] [HandleSignal] caught SIGINT, aborting\n"
        self.assertTrue(join_run.server_end("nohelper", False, False, 235, log))
        for first, itself, code, text in ((True, False, 235, log), (False, True, 235, log), (False, False, 0, log),
                                          (False, False, -2, log), (False, False, -9, log),
                                          (False, False, None, log), (False, False, 235, "")):
            self.assertFalse(join_run.server_end("nohelper", first, itself, code, text), (first, itself, code, text))

    def test_verdict_without_a_true_value_counts_as_failure(self):
        with mock.patch.object(join_run, "results", []), contextlib.redirect_stdout(io.StringIO()):
            for value in (None, "", 0, []):
                join_run.verdict("x", value)
            self.assertEqual(join_run.results.count(False), 4)

    def test_client_test(self):
        log = "KOPPLUNG PASS a\nKOPPLUNG ERGEBNIS { \"PASS\": 1, \"UNGEPRUEFT\": 0 }\n"
        self.assertTrue(join_run.client_passed(True, 0, log))
        for itself, code, text in ((False, 0, log), (True, 1, log), (True, -11, log), (True, None, log),
                                   (True, 0, "KOPPLUNG PASS a\n"), (True, 0, "KOPPLUNG ERGEBNIS\n"),
                                   (True, 0, log + "KOPPLUNG FAIL b"), (True, 0, log + "KOPPLUNG UNGEPRUEFT b"),
                                   (True, 0, log + "SCRIPT ERROR: b")):
            self.assertFalse(join_run.client_passed(itself, code, text), (itself, code, text))


if __name__ == "__main__":
    unittest.main()
