#!/usr/bin/env python3
"""Unit behaviour of Zero-K on the real engine, one test per behaviour: tests/couple_run.py behaviour with the scenes
basic, orders (tests/behaviour_check.py), units (tests/units_check.py), gadgets (tests/gadgets_check.py) and support
(tests/support_check.py), each also as counter run. The commands come from the test through the bridge, in the form the client sends them; the
Godot client is not in the loop.

A behaviour passes when the run says "works" and its counter run (--no-commands, --no-zone for the retreat zone,
--without-widgets for what a Zero-K widget does, --without-gadgets for what a Zero-K gadget does) says
"no effect"; "untestable" fails. The test_gap_* tests pin behaviour that does not happen yet.

Needs ZKG_ENGINE (folder with spring-headless) and ZKG_DATA (data folder); optional ZKG_LIBS (LD_LIBRARY_PATH),
ZKG_TEST_PORT (default: a free port, never the 47800 of a running game) and ZKG_BEHAVIOUR_LOGS (new folder that
keeps the logs). Without ZKG_ENGINE and ZKG_DATA the engine tests are skipped. Twelve engine runs, about
17 minutes; with GODOT six more through the client.
The classes below BehaviourTest check the harness itself and need no engine."""
import os, re, signal, socket, subprocess, sys, tempfile, time, unittest
from unittest import mock

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RUNS = {}  # (scene, counter option) -> (exit code, {name: verdict}, result lines)
FOLDERS = []


def port():
    """ZKG_TEST_PORT or a free port of this host other than the bridge default 47800."""
    given = os.environ.get("ZKG_TEST_PORT")
    if given:
        return given
    while True:
        with socket.socket() as s:
            s.bind(("127.0.0.1", 0))
            number = s.getsockname()[1]
        if number != 47800:
            return str(number)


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
             "--port", port(), "--timeout", "400"] + ([counter] if counter else []),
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
        self.assertEqual(self.verdict(scene, name, counter), "no effect",
                         "%s %s: the counter run must reach the situation and show no effect" % (name, counter))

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

    # scene gadgets
    def test_move_and_build_order_become_raw_moves(self):
        self.proven("gadgets", "raw_move", "--without-gadgets")
        self.proven("gadgets", "raw_build", "--without-gadgets")

    def test_constructors_assist_their_factory(self):
        self.proven("gadgets", "factory_guard_ground", "--without-gadgets")
        self.proven("gadgets", "factory_guard_air", "--without-gadgets")
        self.proven("gadgets", "factory_guard_scope", "--without-gadgets")

    def test_factory_passes_its_set_target_on(self):
        self.proven("gadgets", "factory_target", "--without-gadgets")

    def test_bait_levels_hold_fire_on_cheap_targets(self):
        self.proven("gadgets", "bait", "--without-gadgets")

    def test_dont_fire_at_radar(self):
        self.proven("gadgets", "dont_fire_radar", "--without-gadgets")

    def test_jumps_to_one_point_are_spread(self):
        self.proven("gadgets", "jump_spread", "--without-gadgets")

    def test_new_aircraft_inherit_land_state(self):
        self.proven("gadgets", "air_parents", "--without-gadgets")

    def test_extractor_snaps_to_metal_spot(self):
        self.proven("gadgets", "mex_snap", "--without-gadgets")

    def test_capture_changes_owner(self):
        self.proven("gadgets", "capture", "--without-gadgets")

    def test_area_cloak(self):
        self.proven("gadgets", "cloak_shield", "--without-gadgets")

    def test_empty_bomber_rearms(self):
        self.proven("gadgets", "bomber_rearm", "--without-gadgets")

    # scene support
    def test_teleport_beacon_placement(self):
        self.proven("support", "beacon_place")
        self.proven("support", "beacon_replace")

    def test_teleport_of_a_waiting_unit(self):
        self.proven("support", "teleport")

    def test_new_order_aborts_teleport(self):
        self.proven("support", "teleport_abort")

    def test_set_target_on_a_unit(self):
        self.proven("support", "target_set")

    def test_set_target_on_ground_and_area(self):
        self.proven("support", "target_ground")
        self.proven("support", "target_area")

    def test_cancel_target(self):
        self.proven("support", "target_cancel")

    def test_fire_towards(self):
        self.proven("support", "target_towards")

    def test_rearm_at_the_ordered_airpad(self):
        self.proven("support", "pad_rearm")

    def test_excluded_airpad_is_not_chosen(self):
        self.proven("support", "pad_exclude")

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
        self.proven("units", "retreat_zone", "--no-zone")
        self.proven("units", "retreat_move", "--no-zone")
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
        self.proven("units", "nano_stop")

    def test_smart_bomber_fire_state(self):
        self.proven("units", "bomber_fire_state", "--without-widgets")

    def test_smart_bomber_keeps_player_choice(self):
        self.proven("units", "bomber_user_state")

    def test_repair_in_factory_adds_guard(self):
        self.proven("units", "repair_adds_guard", "--without-widgets")

    def test_queued_order_after_shift_removes_guard_and_patrol(self):
        self.proven("units", "guard_remove")
        self.proven("units", "patrol_remove")

    def test_gap_factory_exit(self):
        self.gap("factory_exit")


def client_run(mode, counter):
    """One run of a couple mode through the real client: (exit code, {name: verdict}, result lines)."""
    if (mode, counter) not in RUNS:
        keep = os.environ.get("ZKG_BEHAVIOUR_LOGS")
        if keep:
            base = os.path.abspath(keep)
        else:
            FOLDERS.append(tempfile.TemporaryDirectory())
            base = FOLDERS[-1].name
        out = os.path.join(base, mode + counter)
        done = subprocess.run(
            [sys.executable, "-B", os.path.join(ROOT, "tests", "couple_run.py"), mode,
             "--engine", os.environ["ZKG_ENGINE"], "--data", os.environ["ZKG_DATA"],
             "--libs", os.environ.get("ZKG_LIBS", ""), "--godot", os.environ["GODOT"], "--out", out,
             "--port", port(), "--timeout", "500"] + ([counter] if counter else []),
            capture_output=True, text=True, timeout=600)
        text = ""
        log = os.path.join(out, "test.log")
        if os.path.exists(log):
            with open(log, errors="replace") as f:
                text = "".join(line for line in f if line.startswith(("RESULT", "SUMMARY", "BROKEN")))
        print("\n[%s %s] exit %d\n%s" % (mode, counter, done.returncode, text), flush=True)
        results = dict(re.findall(r"^RESULT (\w+): (works|no effect|untestable) - ", text, re.M))
        RUNS[mode, counter] = done.returncode, results, text or done.stdout + done.stderr
    return RUNS[mode, counter]


@unittest.skipUnless(all(os.environ.get(k) for k in ("ZKG_ENGINE", "ZKG_DATA", "GODOT")),
                     "real engine and client: set ZKG_ENGINE, ZKG_DATA and GODOT")
class ClientGestureTest(unittest.TestCase):
    """Ctrl group move and Shift queued order through the real client (couple_run.py gestures, two engine runs).
    The client must be imported (godot --headless --path client --import)."""

    def gestures(self, counter, verdict):
        code, results, text = client_run("gestures", counter)
        self.assertEqual(code, 0, text)
        self.assertEqual(results, dict(dict.fromkeys(("ctrl_move", "guard_remove", "patrol_remove"), verdict),
                                       patrol_path="works"))  # keeps its waypoints with and without Shift

    def test_gestures_act(self):
        self.gestures("", "works")

    def test_counter_run_shows_no_effect(self):
        self.gestures("--no-commands", "no effect")


@unittest.skipUnless(all(os.environ.get(k) for k in ("ZKG_ENGINE", "ZKG_DATA", "GODOT")),
                     "real engine and client: set ZKG_ENGINE, ZKG_DATA and GODOT")
class ClientRetreatTest(unittest.TestCase):
    """Retreat zones and order options through the widgets of the real client (couple_run.py retreat, two engine
    runs). Each test needs "works" and "no effect" in the counter run without the tiles."""

    def proven(self, name):
        for counter, verdict in (("", "works"), ("--no-commands", "no effect")):
            code, results, text = client_run("retreat", counter)
            self.assertEqual(code, 0, text)
            self.assertEqual(results.get(name), verdict, "%s %s\n%s" % (name, counter, text))

    def test_client_retreat_zone_placed_and_removed(self):
        self.proven("zone_place")
        self.proven("zone_remove")

    def test_client_retreat_cancel_tile(self):
        self.proven("retreat_cancel")

    def test_client_double_click_attack_move(self):
        self.proven("double_click_fight")

    def test_client_guard_remove_switch(self):
        self.proven("guard_kept")


@unittest.skipUnless(all(os.environ.get(k) for k in ("ZKG_ENGINE", "ZKG_DATA", "GODOT")),
                     "real engine and client: set ZKG_ENGINE, ZKG_DATA and GODOT")
class ClientFerryTest(unittest.TestCase):
    """Ferry routes and Newton firezones through the widgets of the real client (couple_run.py ferry, two engine
    runs). Each test needs "works" and "no effect" in the counter run without the tiles."""

    def proven(self, name):
        for counter, verdict in (("", "works"), ("--no-commands", "no effect")):
            code, results, text = client_run("ferry", counter)
            self.assertEqual(code, 0, text)
            self.assertEqual(results.get(name), verdict, "%s %s\n%s" % (name, counter, text))

    def test_client_ferry_route_placed(self):
        self.proven("route_place")

    def test_client_ferry_route_discarded(self):
        self.proven("route_discard")

    def test_client_ferry_transport_assigned(self):
        self.proven("route_assign")

    def test_client_ferry_route_removed(self):
        self.proven("route_remove")

    def test_client_firezone_set(self):
        self.proven("zone_set")

    def test_client_firezone_removed(self):
        self.proven("zone_clear")


class ProvenRuleTest(unittest.TestCase):
    """The rule of proven() on made-up verdicts."""

    def check(self, positive, counter):
        runs = {("units", None): (0, {"x": positive}, ""), ("units", "--no-commands"): (0, {"x": counter}, "")}
        with mock.patch.dict(RUNS, runs, clear=True):
            BehaviourTest("test_wait").proven("units", "x")

    def test_works_against_no_effect_passes(self):
        self.check("works", "no effect")

    def test_everything_else_fails(self):
        for positive, counter in (("works", "untestable"), ("works", "works"), ("no effect", "no effect"),
                                  ("untestable", "no effect")):
            with self.subTest(positive=positive, counter=counter), self.assertRaises(AssertionError):
                self.check(positive, counter)

    def test_every_proven_function_of_basic_needs_no_effect_in_the_counter_run(self):
        sys.path.insert(0, os.path.join(ROOT, "tests"))
        import behaviour_check
        with open(os.path.abspath(__file__), encoding="utf-8") as f:
            names = set(re.findall(r'self\.proven\("basic", "(\w+)"\)', f.read()))
        self.assertEqual(names, behaviour_check.CONTROLLED)

    def test_every_result_is_proven_against_its_own_counter_run(self):
        sys.path.insert(0, os.path.join(ROOT, "tests"))
        import units_check
        with open(os.path.abspath(__file__), encoding="utf-8") as f:
            calls = re.findall(r'self\.proven\("units", "(\w+)"(?:, "(--[a-z-]+)")?\)', f.read())
        used = {}
        for name, counter in calls:
            used.setdefault(counter or "--no-commands", set()).add(name)
        self.assertEqual(used, units_check.COUNTERS)
        judged = [name for names in units_check.COUNTERS.values() for name in names]
        self.assertEqual(sorted(judged), sorted(set(units_check.RESULTS) - units_check.GAPS))

    def test_every_result_of_gadgets_is_proven_against_the_counter_run(self):
        sys.path.insert(0, os.path.join(ROOT, "tests"))
        import gadgets_check
        with open(os.path.abspath(__file__), encoding="utf-8") as f:
            calls = re.findall(r'self\.proven\("gadgets", "(\w+)", "(--[a-z-]+)"\)', f.read())
        self.assertEqual({counter for _, counter in calls}, set(gadgets_check.COUNTERS))
        self.assertEqual(sorted(name for name, _ in calls), sorted(gadgets_check.RESULTS))
        self.assertEqual(gadgets_check.COUNTERS["--without-gadgets"], set(gadgets_check.RESULTS))

    def test_every_result_of_support_is_proven_against_the_counter_run(self):
        sys.path.insert(0, os.path.join(ROOT, "tests"))
        import support_check
        with open(os.path.abspath(__file__), encoding="utf-8") as f:
            calls = re.findall(r'self\.proven\("support", "(\w+)"\)', f.read())
        self.assertEqual(sorted(calls), sorted(support_check.RESULTS))
        self.assertEqual(support_check.COUNTERS["--no-commands"], set(support_check.RESULTS))


class GadgetsProofTest(unittest.TestCase):
    """What tests/gadgets_check.py takes as proof that something held back could have happened, on made-up samples."""

    def setUp(self):
        sys.path.insert(0, os.path.join(ROOT, "tests"))
        import gadgets_check
        self.check = gadgets_check

    def samples(self, frames, firestate="2"):
        return [{"frame": str(f), "firestate": firestate} for f in frames]

    def test_actor_that_lived_in_the_wanted_state_throughout(self):
        rows = self.samples(range(0, 601, 15))
        self.assertTrue(self.check.lasted(rows, 100, 500, firestate="2"))

    def test_hold_fire_death_or_silence_is_no_proof(self):
        held_once = self.samples(range(0, 601, 15))
        held_once[20]["firestate"] = "0"
        for name, rows in (("hold fire", self.samples(range(0, 601, 15), "0")), ("hold fire once", held_once),
                           ("dies before the end", self.samples(range(0, 391, 15))),
                           ("gap", self.samples(list(range(0, 201, 15)) + list(range(300, 601, 15)))),
                           ("appears late", self.samples(range(300, 601, 15))), ("never seen", [])):
            with self.subTest(name):
                self.assertFalse(self.check.lasted(rows, 100, 500, firestate="2"))

    def test_a_unit_that_moved_is_not_in_place(self):
        rows = [{"frame": str(f), "x": x, "z": "7"} for f, x in ((0, "1"), (100, "5"), (115, "5"), (130, "5"))]
        self.assertTrue(self.check.in_place(rows, 100))  # what it did before does not count
        self.assertFalse(self.check.in_place(rows, 0))
        for field in ("x", "z"):
            with self.subTest(field):
                self.assertFalse(self.check.in_place(rows + [dict(rows[-1], frame="145", **{field: "6"})], 100))
        self.assertFalse(self.check.in_place(rows, 200))  # never seen

    def test_gap_between_the_latest_samples(self):
        rows = [{"x": "0", "z": "0"}, {"x": "10", "z": "20"}]
        self.assertEqual(self.check.gap(rows, [{"x": "13", "z": "24"}]), 5)
        self.assertIsNone(self.check.gap(rows, []))
        self.assertIsNone(self.check.gap([], rows))

    def test_touchdown_is_the_first_sample_after_the_flight(self):
        rows = [{"jumping": j, "x": str(x), "z": "0"} for j, x in (("0", 0), ("1", 50), ("1", 90), ("0", 110),
                                                                  ("0", 300))]
        self.assertEqual(self.check.touchdown(rows, (100, 0)), 10)
        self.assertIsNone(self.check.touchdown(rows[:3], (100, 0)))  # ends in the air
        self.assertIsNone(self.check.touchdown(rows[:1], (100, 0)))  # never flew


class SupportProofTest(unittest.TestCase):
    """What tests/support_check.py takes as proof of the grid snap and of the choice in a circle, on made-up units."""

    def setUp(self):
        sys.path.insert(0, os.path.join(ROOT, "tests"))
        import support_check
        self.check = support_check

    def placed(self, x, z):
        bridge = mock.Mock()
        bridge.of.return_value = [{"id": 7, "defid": "tele_beacon", "pos": [x, 100, z]}]
        return self.check.placed_beacon(self.check.Units(bridge, "", send=True))

    def test_only_a_beacon_on_the_grid_point_counts(self):
        self.assertEqual(self.check.PLACED, (2000, 1888))  # ordered (2007, 1893), grid of 16 elmos
        self.assertEqual(self.placed(2000, 1888), 7)
        for spot in (self.check.SPOTS["place"], (2001, 1888), (2000, 1887)):
            with self.subTest(spot):
                self.assertIsNone(self.placed(*spot))

    def test_circle_case_tells_unit_distance_from_centre_distance(self):
        unit = self.check.OWN["area"][1:]
        near, far = (self.check.TARGETS[k][1:] for k in ("area_near", "area_far"))
        self.assertTrue(self.check.circle_separates(unit, near, far))
        for name, case in (("swapped", (unit, far, near)), ("both rules agree", (unit, near, (4900, 2480))),
                           ("outside the circle", (unit, near, (4900, 2600))),
                           ("unit nearer to the far one", ((5200, 2600), near, far))):
            with self.subTest(name):
                self.assertFalse(self.check.circle_separates(*case))


class HarnessTest(unittest.TestCase):
    def test_default_port_is_not_the_one_of_the_game(self):
        with mock.patch.dict(os.environ):
            os.environ.pop("ZKG_TEST_PORT", None)
            self.assertNotEqual(port(), "47800")
            os.environ["ZKG_TEST_PORT"] = "47931"
            self.assertEqual(port(), "47931")

    @unittest.skipUnless(sys.platform.startswith("linux"), "couple_run.py needs Linux")
    def test_no_engine_left_when_the_starter_is_killed(self):
        """couple_run.py with a stand-in for spring-headless, killed like by the timeout of run()."""
        with tempfile.TemporaryDirectory() as base:
            pid_file = os.path.join(base, "engine.pid")
            engine = os.path.join(base, "spring-headless")
            with open(engine, "w") as f:
                f.write("#!/bin/sh\necho $$ > '%s.new'\nmv '%s.new' '%s'\nexec sleep 60\n" % ((pid_file,) * 3))
            os.chmod(engine, 0o755)
            with mock.patch.dict(os.environ):
                os.environ.pop("ZKG_TEST_PORT", None)
                number = port()
            starter = subprocess.Popen(
                [sys.executable, "-B", os.path.join(ROOT, "tests", "couple_run.py"), "behaviour", "--engine", base,
                 "--data", base, "--out", os.path.join(base, "out"), "--port", number],
                stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
            pid = None
            try:
                end = time.monotonic() + 30
                while not os.path.exists(pid_file) and starter.poll() is None and time.monotonic() < end:
                    time.sleep(0.1)
                if not os.path.exists(pid_file):
                    starter.kill()
                    self.fail("stand-in engine not started: %s" % starter.communicate()[0].decode(errors="replace"))
                with open(pid_file) as f:
                    pid = int(f.read())
                self.assertTrue(alive(pid))
                starter.kill()
                starter.wait()
                end = time.monotonic() + 10
                while alive(pid) and time.monotonic() < end:
                    time.sleep(0.05)
                self.assertFalse(alive(pid), "the engine survived its starter")
            finally:
                starter.kill()
                starter.communicate()
                if pid and alive(pid):
                    os.kill(pid, signal.SIGKILL)

    @unittest.skipUnless(sys.platform.startswith("linux"), "couple_run.py needs Linux")
    def test_gadgets_gives_no_result_when_the_engine_dies_at_the_start(self):
        """Scene gadgets with a stand-in engine that reports a running game and then ends."""
        with tempfile.TemporaryDirectory() as base:
            with mock.patch.dict(os.environ):
                os.environ.pop("ZKG_TEST_PORT", None)
                number = port()
            engine = os.path.join(base, "spring-headless")
            with open(engine, "w") as f:
                f.write("#!%s\nimport socket\ns = socket.create_connection(('127.0.0.1', %s), 30)\n"
                        "s.sendall(b'{\"protocol_version\": 8, \"msg\": \"game\", \"phase\": \"running\"}\\n')\n"
                        "s.close()\n" % (sys.executable, number))
            os.chmod(engine, 0o755)
            out = os.path.join(base, "out")
            done = subprocess.run(
                [sys.executable, "-B", os.path.join(ROOT, "tests", "couple_run.py"), "behaviour", "--scene",
                 "gadgets", "--engine", base, "--data", base, "--out", out, "--port", number, "--timeout", "60"],
                capture_output=True, text=True, timeout=120)
            self.assertNotEqual(done.returncode, 0, done.stdout + done.stderr)
            with open(os.path.join(out, "test.log")) as f:
                log = f.read()
            self.assertIn("BROKEN AssertionError('Bridge getrennt", log)
            self.assertNotIn("RESULT", log)
            self.assertIn("SUMMARY functions=0 works=0", log)


def alive(pid):
    """True while the process runs (a zombie has ended)."""
    try:
        with open("/proc/%d/stat" % pid, "rb") as f:
            return f.read().rsplit(b")", 1)[1].split()[0] != b"Z"
    except OSError:
        return False


if __name__ == "__main__":
    unittest.main()
