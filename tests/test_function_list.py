#!/usr/bin/env python3
"""Check of the function list docs/functions/function_list.tsv (stdlib only, no Godot, no engine).

Checked: header and field count, the fixed set of expected row IDs per section, allowed values,
readable function texts, evidence (only the test registered for an ID in EVIDENCE, user approval
only for the IDs in APPROVED with the exact approval text), a reason for every "unclear" path,
every source file of docs/functions/source_files.tsv and the user widgets ZKG-121/122.

A package that adds or removes a function changes the expected IDs here; a package that proves a
function with a test registers it in EVIDENCE. Both changes are visible in review.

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

# The only test accepted as evidence for a row. Rows not listed here cannot cite a test.
EVIDENCE = {}
for _test, _rows in {
    "tests/test_client.py::test_formation": [
        "G0-A-021", "G0-A-025", "G0-A-029", "G0-Z-008", "G1-001", "G1-002", "G1-006", "G1-011",
        "G1-031", "G1-075"],
    "tests/test_client.py::test_play": ["G0-A-044", "G0-A-046", "G1-068"],
    "tests/test_rightclick.py::test_rules": [
        "G0-A-014", "G0-Z-009", "G0-108", "G1-004", "G1-079", "G1-080", "G1-081"],
    "tests/test_selection.py::test_rules": ["G2-003", "G2-004", "G2-005", "G2-006"],
}.items():
    EVIDENCE.update({row: f"Test: {_test}" for row in _rows})

# Rows the user agreed to drop, with the exact wording of that decision.
APPROVAL = "UserApproval: user decision 2026-11-26 (inventory README: no shader/graphics widgets)"
APPROVED = ids("G9", "17-34 37")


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

    def test_evidence(self):
        for r in self.rows:
            row, status, evidence = r[0], r[4], r[6]
            if status == "dropped" or evidence.startswith("UserApproval"):
                self.assertIn(row, APPROVED, f"no user approval for dropping: {row}")
                self.assertEqual((status, evidence), ("dropped", APPROVAL), f"approval wrong: {row}")
                continue
            if status == "done":
                self.assertTrue(evidence.startswith("Test: "), f"done without test: {row}")
            if evidence in (NO_EVIDENCE, ASK_USER):
                continue
            m = TEST_EVIDENCE.match(evidence)
            self.assertTrue(m, f"evidence needs the form Test: <file>::<test>[@sha]: {row} {evidence}")
            self.assertNotEqual(status, "open", f"open row with a test: {row}")
            self.assertEqual(evidence.split("@")[0], EVIDENCE.get(row),
                             f"test not registered for this row: {row} {evidence}")
            text = content(m.group("file"), m.group("sha"))
            self.assertIsNotNone(text, f"evidence file missing: {row} {evidence}")
            self.assertRegex(text, rf"def {m.group('name')}\(", f"test missing in file: {row} {evidence}")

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
