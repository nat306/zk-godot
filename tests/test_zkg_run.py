#!/usr/bin/env python3
"""Tests of tools/zkg_run.py with an own lock file per case; the shared lock is never taken.
Start: python3 -B tests/test_zkg_run.py (Linux, about 30 s)."""
import fcntl, os, signal, subprocess, sys, tempfile, threading, time, unittest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
WRAPPER = os.path.join(ROOT, "tools", "zkg_run.py")
sys.path.insert(0, os.path.join(ROOT, "tools"))
import zkg_run

# A run with two processes below it: a child in the same process group and one that left it (setsid). Both inherit
# the lock descriptor, as every process of a run does. argv: pid file, "wait" or "leave", "ignore" or "obey" SIGTERM.
TREE = """
import os, signal, subprocess, sys, time
if sys.argv[3] == "ignore":
    signal.signal(signal.SIGTERM, signal.SIG_IGN)
sleeper = [sys.executable, "-c", "import time; time.sleep(60)"]
pids = [os.getpid()] + [subprocess.Popen(sleeper, close_fds=False, start_new_session=alone).pid
                        for alone in (False, True)]
with open(sys.argv[1] + ".part", "w") as stream:
    stream.write(" ".join(map(str, pids)))
os.replace(sys.argv[1] + ".part", sys.argv[1])
if sys.argv[2] == "wait":
    time.sleep(60)
"""


def alive(pid):
    try:
        with open("/proc/%d/stat" % pid, "rb") as stream:
            return stream.read().rsplit(b")", 1)[1].split()[0] != b"Z"
    except OSError:
        return False


@unittest.skipUnless(sys.platform.startswith("linux"), "needs /proc, flock and timeout")
class RunTest(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.folder = folder.name
        self.lock = os.path.join(self.folder, "run.lock")
        self.pids_file = os.path.join(self.folder, "pids")
        self.marker = os.path.join(self.folder, "ran")
        self.environment = dict(os.environ, ZKG_RUN_LOCK=self.lock)
        self.addCleanup(self.end_leftovers)

    def end_leftovers(self):
        for pid in self.pids(required=False):
            if alive(pid):
                os.kill(pid, signal.SIGKILL)

    def arguments(self, options, command):
        return [sys.executable, "-B", WRAPPER] + options + ["--"] + command

    def run_wrapper(self, options, command):
        return subprocess.run(self.arguments(options, command), env=self.environment, capture_output=True, text=True,
                              timeout=40)

    def tree(self, mode, term="obey"):
        return [sys.executable, "-c", TREE, self.pids_file, mode, term]

    def pids(self, required=True):
        if not required and not os.path.exists(self.pids_file):
            return []
        with open(self.pids_file) as stream:
            return [int(pid) for pid in stream.read().split()]

    def touch(self):
        return ["touch", self.marker]

    def hold_lock(self):
        stream = open(self.lock, "w")
        self.addCleanup(stream.close)
        fcntl.flock(stream, fcntl.LOCK_EX)  # a fresh file, so this does not block
        return stream

    def wait_for(self, condition):
        end = time.monotonic() + 20
        while not condition():
            self.assertLess(time.monotonic(), end, "condition not reached")
            time.sleep(0.05)

    def waiting_for_the_lock(self):
        wanted = b"\0" + self.lock.encode() + b"\0"
        for name in filter(str.isdigit, os.listdir("/proc")):
            try:
                with open("/proc/%s/cmdline" % name, "rb") as stream:
                    line = stream.read()
            except OSError:
                continue
            if line.startswith(b"flock\0") and wanted in line:
                return True
        return False

    def assert_all_gone_and_lock_free(self):
        pids = self.pids()
        self.assertEqual(len(pids), 3)
        self.assertEqual([pid for pid in pids if alive(pid)], [])
        self.assertEqual(subprocess.run(["flock", "-w", "1", "-E", "75", self.lock, "true"], timeout=10).returncode, 0)

    def test_busy_lock_ends_with_75_after_the_waiting_time(self):
        self.hold_lock()
        start = time.monotonic()
        result = self.run_wrapper(["--wait", "2", "--timeout", "5"], self.touch())
        self.assertEqual(result.returncode, 75, result.stderr)
        self.assertGreaterEqual(time.monotonic() - start, 2)
        self.assertFalse(os.path.exists(self.marker))

    def test_waits_for_the_lock_and_then_runs(self):
        holder = self.hold_lock()
        release = threading.Timer(1.5, fcntl.flock, (holder, fcntl.LOCK_UN))
        start = time.monotonic()
        release.start()
        self.addCleanup(release.join)
        result = self.run_wrapper(["--wait", "20", "--timeout", "5"], self.touch())
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertGreaterEqual(time.monotonic() - start, 1.5)
        self.assertTrue(os.path.exists(self.marker))

    def test_waiting_time_does_not_count_against_the_time_limit(self):
        holder = self.hold_lock()
        release = threading.Timer(2.5, fcntl.flock, (holder, fcntl.LOCK_UN))
        release.start()
        self.addCleanup(release.join)
        result = self.run_wrapper(["--wait", "20", "--timeout", "1"], self.touch())
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_exit_code_and_output_of_the_command_pass_through(self):
        for code in (0, 1, 7):
            result = self.run_wrapper([], ["sh", "-c", "echo out; echo err >&2; exit %d" % code])
            self.assertEqual((result.returncode, result.stdout, result.stderr), (code, "out\n", "err\n"))
        self.assertEqual(self.run_wrapper([], [os.path.join(self.folder, "absent")]).returncode, 127)
        self.assertEqual(self.run_wrapper([], ["sh", "-c", "kill -KILL $$"]).returncode, 137)

    def test_arguments_reach_the_command_unchanged(self):
        values = ["-c", "--", "--wait", "a b", "$HOME", ""]
        result = self.run_wrapper([], [sys.executable, "-c", "import sys; print(sys.argv[1:])"] + values)
        self.assertEqual(result.stdout, "%r\n" % values, result.stderr)

    def test_time_limit_ends_command_and_children_and_frees_the_lock(self):
        start = time.monotonic()
        result = self.run_wrapper(["--timeout", "2"], self.tree("wait"))
        self.assertEqual(result.returncode, 124, result.stderr)
        self.assertLess(time.monotonic() - start, 20)
        self.assert_all_gone_and_lock_free()

    def test_command_ignoring_sigterm_is_killed(self):
        start = time.monotonic()
        result = self.run_wrapper(["--timeout", "2"], self.tree("wait", "ignore"))
        self.assertIn(result.returncode, (124, 137), result.stderr)
        self.assertLess(time.monotonic() - start, 30)
        self.assert_all_gone_and_lock_free()

    def test_leftover_processes_end_with_a_finished_command(self):
        result = self.run_wrapper([], self.tree("leave"))
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assert_all_gone_and_lock_free()

    def test_signal_to_the_wrapper_ends_the_run_and_frees_the_lock(self):
        for number in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP):
            with self.subTest(signal=number.name):
                if os.path.exists(self.pids_file):
                    os.remove(self.pids_file)
                process = subprocess.Popen(self.arguments([], self.tree("wait")), env=self.environment)
                self.addCleanup(process.kill)
                self.wait_for(lambda: os.path.exists(self.pids_file))
                self.assertTrue(all(map(alive, self.pids())))
                process.send_signal(number)
                self.assertEqual(process.wait(timeout=20), 128 + number)
                self.assert_all_gone_and_lock_free()

    def test_signal_while_waiting_leaves_the_holder_alone(self):
        self.hold_lock()
        process = subprocess.Popen(self.arguments([], self.touch()), env=self.environment)
        self.addCleanup(process.kill)
        self.wait_for(self.waiting_for_the_lock)
        process.terminate()
        self.assertEqual(process.wait(timeout=20), 128 + signal.SIGTERM)
        self.assertFalse(os.path.exists(self.marker))

    def test_ignored_sighup_stays_ignored(self):
        holder = self.hold_lock()
        process = subprocess.Popen(self.arguments([], self.touch()), env=self.environment,
                                   preexec_fn=lambda: signal.signal(signal.SIGHUP, signal.SIG_IGN))
        self.addCleanup(process.kill)
        self.wait_for(self.waiting_for_the_lock)
        process.send_signal(signal.SIGHUP)
        time.sleep(0.5)
        self.assertIsNone(process.poll())
        fcntl.flock(holder, fcntl.LOCK_UN)
        self.assertEqual(process.wait(timeout=20), 0)
        self.assertTrue(os.path.exists(self.marker))

    def test_limit_of_wait_plus_timeout(self):
        for wait, limit, long_run, code in ((60, 119, False, 0), (119, 60, False, 0), (60, 120, False, 125),
                                            (120, 60, False, 125), (60, 121, False, 125), (60, 120, True, 0),
                                            (600, 900, True, 0)):
            with self.subTest(wait=wait, timeout=limit, long=long_run):
                if os.path.exists(self.marker):
                    os.remove(self.marker)
                options = ["--wait", str(wait), "--timeout", str(limit)] + (["--long"] if long_run else [])
                result = self.run_wrapper(options, self.touch())
                self.assertEqual(result.returncode, code, result.stderr)
                self.assertEqual(os.path.exists(self.marker), code == 0)

    def test_one_option_is_checked_together_with_the_default_of_the_other(self):
        free = zkg_run.FOREGROUND_LIMIT - zkg_run.TIMEOUT
        self.assertEqual(self.run_wrapper(["--wait", str(free - 1)], ["true"]).returncode, 0)
        self.assertEqual(self.run_wrapper(["--wait", str(free)], ["true"]).returncode, 125)

    def test_wrong_calls_do_not_run_the_command(self):
        for options in (["--wait", "0"], ["--timeout", "0"], ["--wait", "-1"], ["--wait", "1.5"], ["--timeout", "2m"],
                        ["--wait"], ["-n"], ["--long", "5"], ["--timeout", "0", "--long"]):
            with self.subTest(options=options):
                result = self.run_wrapper(options, self.touch())
                self.assertEqual(result.returncode, 125, result.stderr)
                self.assertFalse(os.path.exists(self.marker))
        for arguments in ([], ["touch", self.marker], ["--"], ["--", "-x"]):
            with self.subTest(arguments=arguments):
                result = subprocess.run([sys.executable, "-B", WRAPPER] + arguments, env=self.environment,
                                        capture_output=True, timeout=10)
                self.assertEqual(result.returncode, 125)
                self.assertFalse(os.path.exists(self.marker))

    def test_relative_lock_path_is_refused(self):
        self.environment["ZKG_RUN_LOCK"] = "run.lock"
        self.assertEqual(self.run_wrapper([], self.touch()).returncode, 125)
        self.assertFalse(os.path.exists(self.marker))


class SettingsTest(unittest.TestCase):
    def test_defaults_stay_below_the_limit(self):
        wait, limit, command = zkg_run.parse(["--", "true"])
        self.assertLess(wait + limit, 180)
        self.assertEqual(zkg_run.FOREGROUND_LIMIT, 180)
        self.assertEqual(command, ["true"])

    def test_lock_path(self):
        with tempfile.TemporaryDirectory() as shared:
            self.assertEqual(zkg_run.lock_path({"ZKG_RUN_LOCK": "/x/own.lock"}, shared), "/x/own.lock")
            for environment in ({}, {"ZKG_RUN_LOCK": ""}, {"HOME": "/x", "TMPDIR": "/y"}):
                self.assertEqual(zkg_run.lock_path(environment, shared), os.path.join(shared, "zkg-run.lock"))
                self.assertEqual(zkg_run.lock_path(environment, os.path.join(shared, "absent")), "/tmp/zkg-run.lock")
        self.assertEqual(zkg_run.SHARED_DIR, "/home/teamkit/tmp")


if __name__ == "__main__":
    unittest.main()
