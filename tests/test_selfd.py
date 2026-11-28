"""Stop cancels a running self destruct (Zero-K widget "Stop Self-D"). The engine runs need ZKG_ENGINE_ZK (folder with
spring-headless of the engine release the game is made for, 2026.07.04) and ZKG_DATA, optional ZKG_LIBS and
ZKG_TEST_PORT; they are skipped without them. The judging checks always run."""
import os, subprocess, sys, tempfile, unittest

import selfd_check

TESTS = os.path.dirname(os.path.abspath(__file__))
ENGINE, DATA = os.environ.get("ZKG_ENGINE_ZK"), os.environ.get("ZKG_DATA")


def log(stopped_alive=True, after="0", control_alive=False, extra=""):
    rows = [("idle_stop", "idle", True, "0"), ("counting", "stopped", True, "9"), ("counting", "control", True, "9"),
            ("after_stop", "stopped", True, after), ("end", "idle", True, "0"),
            ("end", "stopped", stopped_alive, after if stopped_alive else "gone"),
            ("end", "control", control_alive, "9" if control_alive else "gone")]
    return "".join("ZKGSD %s unit=%s alive=%s selfd=%s\n" % (m, u, str(a).lower(), v) for m, u, a, v in rows) \
        + "ZKGSD done\n" + extra


class JudgeTest(unittest.TestCase):
    def test_verdicts(self):
        self.assertEqual(selfd_check.judge(log())[0], "works")
        self.assertEqual(selfd_check.judge(log(stopped_alive=False, after="9"))[0], "no effect")
        self.assertEqual(selfd_check.judge(log(control_alive=True))[0], "untestable")
        self.assertEqual(selfd_check.judge(log().replace("ZKGSD done", ""))[0], "untestable")
        self.assertEqual(selfd_check.judge(log(extra="Removed widget: Stop Self-D\n"))[0], "broken")


@unittest.skipUnless(ENGINE and DATA, "ZKG_ENGINE_ZK and ZKG_DATA not set")
class EngineTest(unittest.TestCase):
    def run_engine(self, *options):
        with tempfile.TemporaryDirectory() as tmp:
            command = [sys.executable, "-B", os.path.join(TESTS, "couple_run.py"), "selfd", "--engine", ENGINE,
                       "--data", DATA, "--out", os.path.join(tmp, "out"), "--libs", os.environ.get("ZKG_LIBS", ""),
                       "--port", os.environ.get("ZKG_TEST_PORT", "47931"), "--timeout", "300", *options]
            run = subprocess.run(command, capture_output=True, text=True, timeout=400)
            with open(os.path.join(tmp, "out", "test.log"), errors="replace") as f:
                result = f.read()
        print(result, run.stdout, flush=True)
        return run.returncode, result

    def test_stop_cancels_self_destruct(self):
        code, result = self.run_engine()
        self.assertIn("RESULT stop_selfd: works", result)
        self.assertEqual(code, 0)

    def test_counter_run_without_widget(self):
        code, result = self.run_engine("--without-widgets")
        self.assertIn("RESULT stop_selfd: no effect", result)
        self.assertEqual(code, 0)


if __name__ == "__main__":
    unittest.main()
