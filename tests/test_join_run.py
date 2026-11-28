#!/usr/bin/env python3
"""ZKG-156: the verdicts of tests/join_run.py about the end of a run, with stand-ins for engine, server and client.

The stand-ins only write the log lines the runner looks for and end as each case says; they prove nothing about
the engine. Linux only (Landlock, ss); uses the loopback ports of join_run.py."""
import contextlib, gzip, io, os, re, struct, sys, tempfile, unittest
from unittest import mock

import demo_file
import join_run

RECORDED_LAST = 40
ENGINE = """#!%(python)s
import os, signal, sys, time
case = os.environ["ZKG_STAND_IN"].split(",")
write = lambda line: print(line, flush=True)
if "--write-dir" in sys.argv and sys.argv[-1].endswith("wd/script.txt"):
    write("ZKG join replay=true")
    write("[f=0000030] ZKG join gameover frame=30 winners=1")
else:
    write("Connection established, took over control")
    write("ZKG Bridge: connected")
    if "nogameover" not in case:
        write("ZKG join gameover frame=30 winners=1")
if "short" in case:
    write("ZKG join lastframe=%(short)d")
elif "nolastframe" not in case:
    write("ZKG join lastframe=%(last)d")
time.sleep(3)
if "signal" in case:
    os.kill(os.getpid(), signal.SIGSEGV)
if "hang" in case:
    if "exit0" in case:
        signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
    time.sleep(600)
sys.exit(139 if "exit139" in case else 0)
"""
SERVER = """#!%(python)s
import os, socket, sys, time
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(("127.0.0.1", 47933))
folder = os.path.dirname(sys.argv[-1])
os.makedirs(folder + "/demos")
with open(folder + "/demos/a.sdfz", "wb") as f:
    import gzip
    f.write(gzip.compress(b"spring demofile\\0"))
with open(folder + "/infolog.txt", "w") as f:
    f.write("recording demo\\nwriting server-demo\\nConnection established\\n")
time.sleep(12)
"""
GODOT = """#!%(python)s
import socket, sys, time
port = int([a for a in sys.argv if a.startswith("--port=")][0].split("=")[1])
s = socket.socket()
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(("127.0.0.1", port))
s.listen()
time.sleep(5)
print("KOPPLUNG PASS stand-in")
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
        values = {"python": sys.executable, "last": RECORDED_LAST, "short": RECORDED_LAST - 1}
        os.makedirs(self.root + "/engine")
        for name, source in (("engine/spring-headless", ENGINE), ("engine/spring-dedicated", SERVER),
                             ("godot", GODOT)):
            with open(self.root + "/" + name, "w") as f:
                f.write(source % values)
            os.chmod(self.root + "/" + name, 0o755)
        with open(self.root + "/lobby.lua", "w") as f:
            f.write("local function GenerateScriptTxt()\n return [[\n__IP__ __PORT__ __CLIENT_PORT__ "
                    "__MY_PLAYER_NAME__ __MY_PASSWD__\n]]\nend\n")

    def run_main(self, case, arguments):
        """(exit code, {verdict: passed}, output) of join_run.main() in this process."""
        out = io.StringIO()
        folder = tempfile.mkdtemp(dir=self.root)
        argv = ["join_run.py"] + arguments + ["--engine", self.root + "/engine", "--data", self.root,
                                              "--tmp", folder + "/tmp", "--out", folder + "/out"]
        with mock.patch.object(sys, "argv", argv), mock.patch.dict(os.environ, ZKG_STAND_IN=case), \
                mock.patch.object(join_run, "meminfo", lambda key: 8000), \
                mock.patch.object(join_run, "CHOBBY_SHA256", join_run.sha256(self.root + "/lobby.lua")), \
                mock.patch.object(join_run, "results", []), contextlib.redirect_stdout(out):
            code = join_run.main()
        text = out.getvalue()
        return code, {n: r == "PASS" for r, n in re.findall(r"^RUN (PASS|FAIL) (\w+):", text, re.M)}, text

    def replay(self, case, *more, **demo_options):
        path = demo(tempfile.mkdtemp(dir=self.root) + "/demo.sdfz", **demo_options)
        return self.run_main(case, ["replay", "--demo", path] + list(more))

    def test_replay_to_the_end_passes(self):
        code, verdicts, text = self.replay("ok")
        self.assertEqual((code, verdicts), (0, {"replay_reached_end": True, "replay_in_sync": True}), text)

    def test_replay_without_clean_and_complete_end_fails(self):
        for case in ("exit139", "signal", "short", "nolastframe", "exit139,nolastframe"):
            with self.subTest(case):
                code, verdicts, text = self.replay(case)
                self.assertEqual((code, verdicts["replay_reached_end"]), (1, False), text)

    def test_replay_stopped_by_the_time_limit_fails(self):
        for case in ("hang", "hang,exit0"):  # exit0: ends with code 0 when the runner stops it
            with self.subTest(case):
                code, verdicts, text = self.replay(case, "--limit", "5")
                self.assertEqual((code, verdicts["replay_reached_end"]), (1, False), text)
                self.assertIn("stopped by runner: time limit of 5 s", text)

    def test_demo_that_cannot_show_sync_is_refused(self):
        for options in ({"echoes": ()}, {"stream_missing": 3}):
            with self.subTest(options), self.assertRaises(SystemExit) as stop:
                self.replay("ok", **options)
            self.assertIn("cannot show a replay in sync", str(stop.exception.code))

    def join(self, case):
        return self.run_main(case, ["join", "--case", "ok", "--chobby", self.root + "/lobby.lua",
                                    "--godot", self.root + "/godot", "--client", self.root])

    def test_join_with_clean_end_passes(self):
        code, verdicts, text = self.join("ok")
        self.assertEqual((code, verdicts.get("match_ended")), (0, True), text)

    def test_join_crash_after_game_over_or_early_end_fails(self):
        for case in ("exit139", "signal", "nogameover", "exit139,nogameover"):
            with self.subTest(case):
                code, verdicts, text = self.join(case)
                self.assertEqual((code, verdicts["match_ended"]), (1, False), text)
                self.assertEqual([n for n, passed in verdicts.items() if not passed], ["match_ended"], text)

    def test_rejected_password_needs_the_engine_to_quit_itself(self):
        log = "Incorrect password"
        self.assertTrue(join_run.password_rejected(True, join_run.REJECTED_EXIT, log))
        for ended_itself, code in ((False, -15), (False, join_run.REJECTED_EXIT), (True, 0), (True, 139),
                                   (True, -11), (True, None)):
            self.assertFalse(join_run.password_rejected(ended_itself, code, log), (ended_itself, code))
        self.assertFalse(join_run.password_rejected(True, join_run.REJECTED_EXIT, ""))
        self.assertFalse(join_run.password_rejected(True, join_run.REJECTED_EXIT, log + " Connection established"))


if __name__ == "__main__":
    unittest.main()
