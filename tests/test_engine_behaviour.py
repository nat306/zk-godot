#!/usr/bin/env python3
"""Unit behaviour of Zero-K on the real engine, one test per behaviour: tests/couple_run.py behaviour with the scenes
basic, orders (tests/behaviour_check.py) and units (tests/units_check.py), each also as counter run. The commands
come from the test through the bridge, in the form the client sends them; the Godot client is not in the loop.

A behaviour passes when the run says "works" and the counter run (--no-commands, or --without-widgets for what a
Zero-K widget does) does not. The test_gap_* tests pin behaviour that does not happen yet.

Needs ZKG_ENGINE (folder with spring-headless) and ZKG_DATA (data folder); optional ZKG_LIBS (LD_LIBRARY_PATH),
ZKG_TEST_PORT (default 47800) and ZKG_BEHAVIOUR_LOGS (new folder that keeps the logs). Without ZKG_ENGINE and
ZKG_DATA the tests are skipped. Seven engine runs, about 11 minutes."""
import os, re, subprocess, sys, tempfile, unittest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RUNS = {}  # (scene, counter option) -> (exit code, {name: verdict}, result lines)
FOLDERS = []


def run(scene, counter=None):
    if (scene, counter) not in RUNS:
        keep = os.environ.get("ZKG_BEHAVIOUR_LOGS")
        if keep:
            os.makedirs(keep, exist_ok=True)
            base = os.path.abspath(keep)
        else:
            FOLDERS.append(tempfile.TemporaryDirectory())
            base = FOLDERS[-1].name
        out = os.path.join(base, scene + (counter or ""))
        done = subprocess.run(
            [sys.executable, "-B", os.path.join(ROOT, "tests", "couple_run.py"), "behaviour", "--scene", scene,
             "--engine", os.environ["ZKG_ENGINE"], "--data", os.environ["ZKG_DATA"],
             "--libs", os.environ.get("ZKG_LIBS", ""), "--out", out,
             "--port", os.environ.get("ZKG_TEST_PORT", "47800"), "--timeout", "400"] + ([counter] if counter else []),
            capture_output=True, text=True, timeout=500)
        lines = []
        log = os.path.join(out, "test.log")
        if os.path.exists(log):
            with open(log, errors="replace") as f:
                lines = [line.rstrip() for line in f if line.startswith(("RESULT", "SUMMARY", "BROKEN"))]
        results = dict(re.findall(r"^RESULT (\w+): (works|no effect|untestable) - ", "\n".join(lines), re.M))
        print("\n[%s %s] exit %d\n%s" % (scene, counter or "", done.returncode, "\n".join(lines)), flush=True)
        RUNS[scene, counter] = done.returncode, results, "\n".join(lines) or done.stdout + done.stderr
    return RUNS[scene, counter]


@unittest.skipUnless(os.environ.get("ZKG_ENGINE") and os.environ.get("ZKG_DATA"),
                     "real engine: set ZKG_ENGINE and ZKG_DATA")
class BehaviourTest(unittest.TestCase):
    def verdict(self, scene, name, counter=None):
        code, results, text = run(scene, counter)
        self.assertEqual(code, 0, text)
        self.assertIn(name, results, text)
        return results[name]

    def proven(self, scene, name, counter="--no-commands"):
        self.assertEqual(self.verdict(scene, name), "works")
        self.assertNotEqual(self.verdict(scene, name, counter), "works", "the counter run shows the same effect")

    def gap(self, name):
        self.assertEqual(self.verdict("units", name), "no effect")

    # scene orders
    def test_stop(self):
        self.proven("orders", "stop_move")
        self.proven("orders", "stop_attack")

    def test_patrol(self):
        self.proven("orders", "patrol")

    def test_air_strafe(self):
        self.proven("orders", "air_strafe")

    def test_jump(self):
        self.proven("orders", "jump")
        self.proven("orders", "jump_reload")

    # scene basic
    def test_repeat(self):
        self.proven("basic", "repeat")

    def test_fire_state(self):
        self.proven("basic", "fire_state_hold")
        self.proven("basic", "fire_state_return")

    def test_move_state(self):
        self.proven("basic", "move_state_hold")
        self.proven("basic", "move_state_roam")

    # scene units
    def test_wait(self):
        self.proven("units", "wait")

    def test_guard(self):
        self.proven("units", "guard")

    def test_keep_target_on_attack(self):
        self.proven("units", "keep_target_attack", "--without-widgets")
        self.proven("units", "keep_target_ctrl")

    def test_keep_target_on_move(self):
        self.proven("units", "keep_target_move", "--without-widgets")

    def test_keep_target_cleared_by_stop(self):
        self.proven("units", "keep_target_clear")

    def test_retreat_zone_and_retreat(self):
        self.proven("units", "retreat_zone")
        self.proven("units", "retreat_move")
        self.proven("units", "retreat_done")

    def test_retreat_off(self):
        self.proven("units", "retreat_off")

    def test_retreat_interrupted_by_order(self):
        self.proven("units", "retreat_interrupt")

    def test_retreat_switched_off(self):
        self.proven("units", "retreat_cancel")

    def test_repeated_right_click_attack(self):
        self.proven("units", "duplicate_attack", "--without-widgets")

    def test_meta_inserts_at_front(self):
        self.proven("units", "insert_front")

    def test_meta_shift_inserts_at_smallest_detour(self):
        self.proven("units", "insert_shortest", "--without-widgets")

    def test_ctrl_move_keeps_formation(self):
        self.proven("units", "ctrl_move")

    def test_caretaker_patrols_by_itself(self):
        self.proven("units", "nano_patrol", "--without-widgets")

    def test_caretaker_stop_suspends_patrol(self):
        self.proven("units", "nano_stop", "--without-widgets")

    def test_smart_bomber_fire_state(self):
        self.proven("units", "bomber_fire_state", "--without-widgets")

    def test_smart_bomber_keeps_player_choice(self):
        self.proven("units", "bomber_user_state", "--without-widgets")

    def test_repair_in_factory_adds_guard(self):
        self.proven("units", "repair_adds_guard", "--without-widgets")

    def test_gap_queued_order_keeps_guard_and_patrol(self):
        self.gap("guard_remove")
        self.gap("patrol_remove")

    def test_gap_factory_exit(self):
        self.gap("factory_exit")


if __name__ == "__main__":
    unittest.main()
