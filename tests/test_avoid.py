#!/usr/bin/env python3
"""The bridge's "Avoid anti air" button on the real engine: tests/couple_run.py avoid (see tests/README.md).

Needs ZKG_ENGINE (folder with spring-headless) and ZKG_DATA (data folder); optional ZKG_LIBS (LD_LIBRARY_PATH)
and ZKG_TEST_PORT (default 47800). Without ZKG_ENGINE and ZKG_DATA the test is skipped. Takes about 150 s."""
import os, subprocess, sys, tempfile, unittest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


class AvoidTest(unittest.TestCase):
    @unittest.skipUnless(os.environ.get("ZKG_ENGINE") and os.environ.get("ZKG_DATA"),
                         "real engine: set ZKG_ENGINE and ZKG_DATA")
    def test_engine(self):
        with tempfile.TemporaryDirectory() as folder:
            run = subprocess.run(
                [sys.executable, "-B", os.path.join(ROOT, "tests", "couple_run.py"), "avoid",
                 "--engine", os.environ["ZKG_ENGINE"], "--data", os.environ["ZKG_DATA"],
                 "--libs", os.environ.get("ZKG_LIBS", ""), "--out", os.path.join(folder, "run"),
                 "--port", os.environ.get("ZKG_TEST_PORT", "47800"), "--timeout", "400"],
                capture_output=True, text=True, timeout=500)
            log = os.path.join(folder, "run", "test.log")
            text = ""
            if os.path.exists(log):
                with open(log, errors="replace") as f:
                    text = "\n".join(line for line in f if line.startswith(("RESULT", "SUMMARY", "BROKEN")))
            self.assertEqual(run.returncode, 0, run.stdout + run.stderr + text)
            print(text)


if __name__ == "__main__":
    unittest.main()
