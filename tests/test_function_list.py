#!/usr/bin/env python3
"""Check of the function list docs/functions/function_list.tsv (stdlib only, no Godot, no engine).

Checked: header and field count, the fixed set of expected row IDs per section, allowed values,
readable function texts, status and evidence, a reason for every "unclear" path, every source file of
docs/functions/source_files.tsv and the user widgets ZKG-121/122.

Status and evidence are fixed per row:
- rows in EVIDENCE are partial (with a note) or done and cite exactly the registered evidence
  (Test or Code); done additionally needs a Test and an entry in DONE;
- rows in ASKED are open and carry "ask user (dropping not approved)";
- rows in APPROVED are dropped with the exact approval text;
- every other row is open with evidence "none".

A Code evidence only shows that the named symbol exists in the named file; it claims no test.

A package that adds or removes a function changes the expected IDs here; a package that implements or
proves a function registers it in EVIDENCE (and DONE). All changes are visible in review.

Run: python3 tests/test_function_list.py
Environment variable FUNCTION_LIST_TSV: check another list (for mutation checks).
"""
import csv
import os
import re
import subprocess
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TSV = os.environ.get("FUNCTION_LIST_TSV", os.path.join(ROOT, "docs", "functions", "function_list.tsv"))
SOURCES = os.path.join(ROOT, "docs", "functions", "source_files.tsv")

HEADER = ["ID", "Widget", "Function", "Path", "Status", "Ticket", "Evidence", "Source", "Note"]
PATHS = {"runs itself", "via bridge", "rebuild", "widget button", "unclear"}
STATUS = {"done", "partial", "open", "dropped"}
TICKET = re.compile(r"^(none|ZKG-\d+)$")
USER_TICKETS = {"ZKG-121", "ZKG-122"}
NO_EVIDENCE = "none"
ASK_USER = "ask user (dropping not approved)"
TEST_EVIDENCE = re.compile(r"^Test: (?P<file>tests/test_\w+\.py)::(?P<name>test_\w+)(@(?P<sha>[0-9a-f]{7,40}))?$")
CODE_EVIDENCE = re.compile(r"^Code: (?P<file>(client|bridge)/[\w/]+\.(gd|lua))::(?P<name>\w+)(@(?P<sha>[0-9a-f]{7,40}))?$")
# Definition of a symbol in GDScript or Lua (a mere mention does not count).
DEFINITION = r"(?m)^[ \t]*(?:static[ \t]+)?(?:local[ \t]+)?(?:func|function|const|var)[ \t]+{}\b"


def ids(prefix, spec, width=3):
    """Expand "1-3 7" to {prefix-001, prefix-002, prefix-003, prefix-007}."""
    out = set()
    for part in spec.split():
        first, _, last = part.partition("-")
        out.update(f"{prefix}-{n:0{width}d}" for n in range(int(first), int(last or first) + 1))
    return out


def split(group, counts):
    """Expand {42: 4} to {group-042-1 ... group-042-4}."""
    return {f"{group}-{n:03d}-{k}" for n, c in counts.items() for k in range(1, c + 1)}


# Expected rows per section. G0/G1: one row per single function; "-k" rows split one inventory entry.
EXPECTED = {
    "G0 commands": ids("G0-A", "1-91"),
    "G0 engine states": ids("G0-Z", "1-10"),
    "G0 gadgets": ids("G0", "1-41 46-75 77-90 93-110 139-140"),
    "G0 gadgets, split": split("G0", {
        42: 4, 43: 2, 44: 6, 45: 4, 76: 4, 91: 1, 92: 1, 111: 2, 112: 4, 113: 4, 114: 4, 115: 3,
        116: 1, 117: 1, 118: 4, 119: 2, 120: 1, 121: 2, 122: 3, 123: 2, 124: 3, 125: 1, 126: 1,
        127: 2, 128: 2, 129: 1, 130: 2, 131: 1, 132: 1, 133: 1, 134: 2, 135: 3, 136: 1, 137: 1,
        138: 3}),
    "G1": ids("G1", "1-15 17-29 31-35 37-50 52-64 68-71 74-76 79-81 86-90 93-96"),
    "G1, split": split("G1", {
        36: 1, 65: 1, 66: 2, 67: 1, 72: 1, 73: 2, 77: 3, 78: 2, 82: 2, 83: 1, 84: 2, 85: 1,
        91: 3, 92: 1}),
    "G2": ids("G2", "1-15"),
    "G3": ids("G3", "1-21"),
    "G4": ids("G4", "1-17"),
    "G5": ids("G5", "1-16"),
    "G6": ids("G6", "1-37"),
    "G7": ids("G7", "1-25"),
    "G8": ids("G8", "1-11"),
    "G9": ids("G9", "1-37"),
    "user widgets": ids("NUT", "1-8"),
}

# The only evidence accepted for a row; exactly these rows are partial or done.
EVIDENCE = {}
for _evidence, _rows in {
    "Test: tests/test_view_controls.py::test_preselection":
        "G2-001",
    "Test: tests/test_view_controls.py::test_camera_positions":
        "G2-008",
    "Test: tests/test_view_controls.py::test_middle_button_scrolling":
        "G2-010",
    "Test: tests/test_view_controls.py::test_camera_smoothness":
        "G2-011",
    "Test: tests/test_view_controls.py::test_hide_interface":
        "G2-013",
    "Test: tests/test_client.py::test_formation":
        "G0-A-021 G0-A-029 G0-Z-008 G1-001 G1-002 G1-006 G1-011 G1-075 G3-008 "
        "G1-005 G0-A-077 G1-003 G1-004 G1-007 G1-008 G1-009 G1-010 G1-012 "
        "G1-013 G1-014 G1-015",
    "Test: tests/test_client.py::test_play":
        "G0-001 G0-009 G0-A-044 G0-A-046 G1-068 G3-001 G3-009 G4-003 G5-002 G5-008 G7-001 "
        "G0-113-2 G1-069",
    "Test: tests/test_client.py::test_targets":
        "G0-A-014 G0-A-025 G0-A-052 G0-A-074 G0-A-079 G0-027 G0-028 G6-017",
    "Test: tests/test_client.py::test_host": "G4-001 G4-017",
    "Test: tests/test_client.py::test_start": "G5-005 G7-015",
    "Test: tests/test_client.py::test_commander": "G7-021",
    "Test: tests/test_rightclick.py::test_rules":
        "G0-Z-009 G0-070 G0-108 G1-079 G1-080 G1-081 G3-006",
    "Test: tests/test_selection.py::test_rules": "G2-003 G3-002 G0-A-020",
    "Test: tests/test_selection.py::test_click_leeway": "G2-004",
    "Test: tests/test_selection.py::test_select_hotkeys": "G2-005",
    "Test: tests/test_selection.py::test_shift_adds_to_group": "G2-006",
    "Test: tests/test_selection.py::test_auto_group": "G2-007",
    "Test: tests/test_economy.py::test_economy": "G5-001",
    "Test: tests/test_chat.py::test_widget": "G7-008",
    "Test: tests/test_reclaim.py::test_reclaim_totals": "G5-007",
    "Test: tests/test_reclaim.py::test_metal_highlight": "G6-024",
    "Test: tests/test_reclaim.py::test_unit_hover": "G6-036",
    "Test: tests/test_share.py::test_widgets": "G7-007",
    "Test: tests/test_share.py::test_bridge": "G7-010",
    "Test: tests/test_minimap.py::test_widget": "G5-003",
    "Test: tests/test_ranges.py::test_logic": "G6-011",
    "Code: client/widgets/orders/state_tile.gd::_draw":
        "G0-A-062 G0-A-069 G0-Z-004 G0-Z-005",
    "Code: client/state/commands.gd::_mirror_selection": "G2-002",
    "Code: client/state/catalog.gd::load_command_descs": "G4-004",
    "Code: client/widgets/host/manifest.gd::SLOTS": "G4-007",
    "Code: client/view/order_marker.gd::COLORS": "G4-013",
    "Code: client/view/health_bars.gd::_draw": "G6-001",
    "Code: client/view/unit_view.gd::setup": "G6-002",
    "Code: client/view/world_view.gd::_on_selection": "G6-003",
    "Code: client/view/world_view.gd::_on_orders": "G6-018",
    "Code: client/view/order_marker.gd::animate": "G6-019",
    "Code: client/view/terrain.gd::_spots": "G6-021",
    "Code: client/view/unit_model.gd::team_color": "G6-026",
    "Code: client/widgets/orders/widget.gd::_state":
        "G0-010 G0-030 G0-044-3 G0-045-3 G0-076-1 G0-093 G0-122-2 G0-123-1 G0-124-1 G0-127-1 "
        "G0-135-2 G0-138-2 G0-139 G0-A-013 G0-A-028 G0-A-042 G0-A-045 G0-A-048 G0-A-059 G0-A-060 "
        "G0-A-063 G0-A-064 G0-A-066 G0-A-068 G0-A-072 G0-A-073 G0-A-078 G0-Z-006 G0-Z-007",
    "Code: client/widgets/orders/widget.gd::_refresh":
        "G0-015 G0-017 G0-063 G0-088 G0-114-2 G0-115-2 G0-126-1 G0-130-1 G0-A-011 "
        "G0-A-022 G0-A-031 G0-A-039 G0-A-041 G0-A-057 G0-A-058 G0-A-090 G0-A-091 G1-052 "
        "G1-089 G0-019 G0-072 G0-075 G0-130-2 G0-A-017 G1-083-1",
    "Code: bridge/recoil/zkg_bridge.lua::handleCommand":
        "G1-060 G1-062 G1-070",
    "Code: client/widgets/orders/widget.gd::_on_state":
        "G0-011",
    "Code: client/widgets/build_menu/widget.gd::_show_tab":
        "G0-A-007",
    "Code: client/widgets/orders/widget.gd::_cycle":
        "G1-071",
    "Code: client/state/commands.gd::area":
        "G1-025 G1-027 G1-029 G1-033 G1-091-1 G1-092-1",
    "Code: client/input/controls.gd::_right":
        "G1-074",
    "Code: client/input/controls.gd::_process":
        "G2-015",
    "Code: bridge/recoil/zkg_bridge.lua::buildMexSpots":
        "G9-012",
    "Test: tests/test_avoid.py::test_engine": "NUT-005 NUT-006 NUT-007 NUT-008",
    "Test: tests/test_camera.py::test_widget": "NUT-001 NUT-002 NUT-003 NUT-004",
    "Test: tests/test_hotkeys.py::test_fire_state": "G0-Z-001",
    "Test: tests/test_hotkeys.py::test_instant_commands": "G0-A-019 G0-A-053",
    "Test: tests/test_hotkeys.py::test_impulse_mode": "G0-A-061",
    "Test: tests/test_hotkeys.py::test_area_commands": "G0-A-018 G0-A-026",
    "Test: tests/test_engine_behaviour.py::test_move_state": "G0-Z-002 G0-048",
    "Test: tests/test_engine_behaviour.py::test_repeat": "G0-Z-003",
    "Test: tests/test_engine_behaviour.py::test_jump": "G0-053 G0-054 G0-055 G0-056",
    "Test: tests/test_engine_behaviour.py::test_air_strafe": "G0-128-1 G0-128-2",
    "Test: tests/test_engine_behaviour.py::test_gestures_act": "G1-037 G1-065-1",
    "Test: tests/test_engine_behaviour.py::test_retreat_switched_off": "G0-002 G1-021",
    "Test: tests/test_engine_behaviour.py::test_retreat_zone_and_retreat":
        "G0-003 G0-004 G0-005 G1-018 G1-019",
    "Test: tests/test_engine_behaviour.py::test_retreat_interrupted_by_order": "G0-007 G1-020",
    "Test: tests/test_engine_behaviour.py::test_meta_shift_inserts_at_smallest_detour": "G1-031",
    "Test: tests/test_engine_behaviour.py::test_repair_in_factory_adds_guard": "G1-038",
    "Test: tests/test_engine_behaviour.py::test_keep_target_on_move": "G1-040",
    "Test: tests/test_engine_behaviour.py::test_keep_target_on_attack": "G1-041",
    "Test: tests/test_engine_behaviour.py::test_keep_target_cleared_by_stop": "G1-042",
    "Test: tests/test_engine_behaviour.py::test_repeated_right_click_attack": "G1-061",
    "Test: tests/test_engine_behaviour.py::test_caretaker_patrols_by_itself": "G1-077-1",
    "Test: tests/test_engine_behaviour.py::test_caretaker_stop_suspends_patrol": "G1-077-2",
    "Test: tests/test_engine_behaviour.py::test_smart_bomber_fire_state": "G1-084-1",
    "Test: tests/test_engine_behaviour.py::test_smart_bomber_keeps_player_choice": "G1-084-2",
    "Test: tests/test_engine_behaviour.py::test_move_and_build_order_become_raw_moves":
        "G0-023 G0-024",
    "Test: tests/test_engine_behaviour.py::test_constructors_assist_their_factory":
        "G0-031 G0-032",
    "Test: tests/test_engine_behaviour.py::test_factory_passes_its_set_target_on":
        "G0-039",
    "Test: tests/test_engine_behaviour.py::test_bait_levels_hold_fire_on_cheap_targets":
        "G0-044-1",
    "Test: tests/test_engine_behaviour.py::test_dont_fire_at_radar":
        "G0-045-1",
    "Test: tests/test_engine_behaviour.py::test_jumps_to_one_point_are_spread":
        "G0-059",
    "Test: tests/test_engine_behaviour.py::test_empty_bomber_rearms":
        "G0-062",
    "Test: tests/test_engine_behaviour.py::test_new_aircraft_inherit_land_state":
        "G0-076-2",
    "Test: tests/test_engine_behaviour.py::test_extractor_snaps_to_metal_spot":
        "G0-109",
    "Test: tests/test_engine_behaviour.py::test_capture_changes_owner":
        "G0-122-1",
    "Test: tests/test_engine_behaviour.py::test_area_cloak":
        "G0-123-2",
    "Test: tests/test_engine_behaviour.py::test_client_retreat_zone_placed_and_removed": "G1-017",
    "Test: tests/test_retreat.py::test_widgets": "G1-022 G1-023",
    "Test: tests/test_engine_behaviour.py::test_client_double_click_attack_move": "G1-036-1",
    "Test: tests/test_engine_behaviour.py::test_client_guard_remove_switch": "G1-039",
    "Test: tests/test_selfd.py::test_stop_cancels_self_destruct": "G1-072-1",
    "Test: tests/test_engine_behaviour.py::test_rearm_at_the_ordered_airpad":
        "G0-A-040",
    "Test: tests/test_engine_behaviour.py::test_excluded_airpad_is_not_chosen":
        "G0-A-043 G0-064 G0-068",
    "Test: tests/test_engine_behaviour.py::test_teleport_beacon_placement":
        "G0-A-055 G0-077 G0-078",
    "Test: tests/test_engine_behaviour.py::test_teleport_of_a_waiting_unit":
        "G0-A-056 G0-080 G0-081 G0-083",
    "Test: tests/test_engine_behaviour.py::test_set_target_on_a_unit":
        "G0-033 G0-034",
    "Test: tests/test_engine_behaviour.py::test_set_target_on_ground_and_area":
        "G0-035 G0-036",
    "Test: tests/test_engine_behaviour.py::test_fire_towards":
        "G0-037",
    "Test: tests/test_engine_behaviour.py::test_cancel_target":
        "G0-040",
    "Test: tests/test_engine_behaviour.py::test_new_order_aborts_teleport":
        "G0-084",
    "Test: tests/test_engine_behaviour.py::test_client_firezone_set":
        "G0-A-008 G1-054",
    "Test: tests/test_engine_behaviour.py::test_client_firezone_removed":
        "G0-A-009",
    "Test: tests/test_engine_behaviour.py::test_client_ferry_route_placed":
        "G0-A-010 G1-046",
    "Test: tests/test_engine_behaviour.py::test_client_ferry_route_removed":
        "G1-047",
    "Test: tests/test_engine_behaviour.py::test_client_ferry_transport_assigned":
        "G1-048",
    "Test: tests/test_ferry_firezone.py::test_widgets":
        "G1-050 G1-056 G1-059",
    "Test: tests/test_reach.py::test_attack_preview": "G6-008",
    "Test: tests/test_reach.py::test_blast_radius_at_build_site": "G6-009",
    "Test: tests/test_reach.py::test_defence_rings": "G6-010",
    "Test: tests/test_reach.py::test_decloak_radius": "G6-013",
    "Test: tests/test_reach.py::test_selected_weapon_ranges": "G6-016",
    "Test: tests/test_build_helpers.py::test_dragged_queue_icon": "G3-016",
    "Test: tests/test_build_helpers.py::test_build_eta": "G3-021",
    "Test: tests/test_build_helpers.py::test_antinuke_coverage": "G6-014",
    "Test: tests/test_build_helpers.py::test_missile_silo_range": "G6-015",
    "Test: tests/test_unit_status.py::test_icon_row": "G6-004",
    "Test: tests/test_unit_status.py::test_rank_icons": "G6-005",
    "Test: tests/test_unit_status.py::test_state_icons": "G6-006",
    "Test: tests/test_build_helpers.py::test_build_height": "G3-007",
    "Test: tests/test_build_helpers.py::test_building_starter_key": "G3-012",
    "Test: tests/test_build_helpers.py::test_first_build_facing": "G3-013",
    "Test: tests/test_warnings.py::test_attack_warning": "G8-009",
    "Test: tests/test_warnings.py::test_nuke_warning": "G8-002",
    "Test: tests/test_warnings.py::test_noises": "G8-006",
    "Test: tests/test_info_widgets.py::test_input_display": "G4-014",
    "Test: tests/test_info_widgets.py::test_point_tracker": "G6-029",
    "Test: tests/test_info_widgets.py::test_modoptions": "G7-013",
    "Test: tests/test_notices.py::test_unit_marker": "G6-033",
    "Test: tests/test_notices.py::test_ignore": "G7-019",
    "Test: tests/test_notices.py::test_morph_notice": "G8-011",
    "Test: tests/test_world_marks.py::test_highlight_geos": "G6-023",
    "Test: tests/test_world_marks.py::test_sudden_death": "G6-032",
    "Test: tests/test_world_marks.py::test_missile_impacts": "G6-034",
}.items():
    EVIDENCE.update(dict.fromkeys(_rows.split(), _evidence))

# Complete and proven rows.
DONE = {"NUT-001", "NUT-002", "NUT-003", "NUT-004", "NUT-006", "NUT-007",
        "G1-077-2", "G1-084-1", "G1-084-2", "G1-036-1",
        "G0-031", "G0-032", "G2-004", "G2-006"}

# Rows the user agreed to drop, with the exact wording of that decision.
APPROVAL = "UserApproval: user decision 2026-11-26 (inventory README: no shader/graphics widgets)"
APPROVED = ids("G9", "17-34 37")

# Rows the inventory proposes to drop (or to ask about) without a user decision.
ASKED = ids("G0", "99-103") | ids("G1", "93-96") | {"G4-016", "G6-025", "G8-005", "G8-008", "G8-010"}


def read(path):
    with open(path, encoding="utf-8", newline="") as f:
        return list(csv.reader(f, delimiter="\t", quoting=csv.QUOTE_NONE))


def content(path, sha):
    """File content in the working tree or, with @sha, in that commit."""
    if sha:
        r = subprocess.run(["git", "-C", ROOT, "show", f"{sha}:{path}"], capture_output=True, text=True)
        return r.stdout if r.returncode == 0 else None
    p = os.path.join(ROOT, path)
    if not os.path.isfile(p):
        return None
    with open(p, encoding="utf-8", errors="replace") as f:
        return f.read()


class FunctionList(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        rows = read(TSV)
        cls.header, cls.rows = rows[0], rows[1:]

    def test_header_and_field_count(self):
        self.assertEqual(self.header, HEADER)
        for r in self.rows:
            self.assertEqual(len(r), len(HEADER), f"wrong field count: {r[:2]}")

    def test_expected_ids(self):
        found = [r[0] for r in self.rows]
        self.assertEqual(len(found), len(set(found)), "duplicate ID")
        for section, expected in EXPECTED.items():
            self.assertEqual(sorted(expected - set(found)), [], f"{section}: rows missing")
        known = set().union(*EXPECTED.values())
        self.assertEqual(sorted(set(found) - known), [], "rows not in the expected list")

    def test_values(self):
        for r in self.rows:
            self.assertIn(r[3], PATHS, f"unknown path: {r[0]}")
            self.assertIn(r[4], STATUS, f"unknown status: {r[0]}")
            self.assertRegex(r[5], TICKET, f"unknown ticket value: {r[0]}")
            self.assertTrue(all(r[i] for i in range(len(HEADER) - 1)), f"empty field: {r[0]}")
            if r[3] == "unclear":
                self.assertTrue(r[8], f"unclear path without a reason in the note: {r[0]}")

    def test_function_texts(self):
        seen = set()
        for r in self.rows:
            text = r[2]
            self.assertGreaterEqual(len(text.split()), 2, f"function text too short: {r[0]}")
            self.assertEqual(text.count("("), text.count(")"), f"unbalanced parentheses: {r[0]}")
            self.assertEqual(text.count('"') % 2, 0, f"unbalanced quotes: {r[0]}")
            self.assertFalse(text.endswith((",", ";", ":", "-", "...", "…")), f"cut off text: {r[0]}")
            self.assertNotIn((r[1], text), seen, f"same function twice: {r[0]}")
            seen.add((r[1], text))

    def test_evidence_lists(self):
        known = set().union(*EXPECTED.values())
        self.assertLessEqual(set(EVIDENCE) | ASKED | APPROVED, known, "list names an unknown row")
        self.assertFalse(set(EVIDENCE) & ASKED or set(EVIDENCE) & APPROVED or ASKED & APPROVED,
                         "row in two lists")
        self.assertLessEqual(DONE, set(EVIDENCE), "done row without registered evidence")

    def test_evidence(self):
        for r in self.rows:
            row, status, evidence, note = r[0], r[4], r[6], r[8]
            if row in APPROVED:
                self.assertEqual((status, evidence), ("dropped", APPROVAL), f"approval wrong: {row}")
            elif row in ASKED:
                self.assertEqual((status, evidence), ("open", ASK_USER), f"open question to the user: {row}")
            elif row in EVIDENCE:
                self.check_proof(row, status, evidence, note)
            else:
                self.assertEqual((status, evidence), ("open", NO_EVIDENCE),
                                 f"only registered rows may be partial or done: {row}")

    def check_proof(self, row, status, evidence, note):
        self.assertEqual(status, "done" if row in DONE else "partial", f"status not registered: {row}")
        if status == "partial":
            self.assertTrue(note, f"partial without a note: {row}")
        else:
            self.assertTrue(evidence.startswith("Test: "), f"done without test: {row}")
        self.assertEqual(evidence.split("@")[0], EVIDENCE[row], f"evidence not registered: {row} {evidence}")
        test = TEST_EVIDENCE.match(evidence)
        m = test or CODE_EVIDENCE.match(evidence)
        self.assertTrue(m, f"evidence needs the form Test|Code: <file>::<name>[@sha]: {row} {evidence}")
        text = content(m.group("file"), m.group("sha"))
        self.assertIsNotNone(text, f"evidence file missing: {row} {evidence}")
        pattern = rf"def {m.group('name')}\(" if test else DEFINITION.format(m.group("name"))
        self.assertRegex(text, pattern, f"name not defined in file: {row} {evidence}")

    def test_every_source_file_has_a_row(self):
        sources = read(SOURCES)[1:]
        self.assertGreater(len(sources), 200)
        haystack = "\n".join(f"{r[1]}\t{r[7]}" for r in self.rows)
        missing = [f"{g} {name}" for g, name in sources if name not in haystack]
        self.assertEqual(missing, [], "source files without a row")

    def test_user_widgets_included(self):
        tickets = {r[5] for r in self.rows if r[0].startswith("NUT-")}
        self.assertEqual(tickets, USER_TICKETS)


if __name__ == "__main__":
    unittest.main()
