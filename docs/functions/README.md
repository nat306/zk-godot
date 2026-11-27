# Function list (ZKG-118)

Maintainable list of every single function from the Zero-K inventory (`ablage/docs/inventur`, as of 2026-11-26) plus the user widgets: what Godot can already do, on which path it works and what proves it.

**Rule: every package that changes functions or controls updates `function_list.tsv` and keeps `python3 tests/test_function_list.py` green.**

## Files

| File | Content |
| --- | --- |
| `function_list.tsv` | One row per single function (tab separated, header in line 1) |
| `source_files.tsv` | Count proof: every source file of the groups G0 to G9 and of the user widgets; the check needs at least one row per file |
| `../../tests/test_function_list.py` | Check script (Python standard library, no Godot) with the fixed lists described below |

## Columns

- **ID**: `G0-A-nnn` Zero-K command from `customcmds.lua` (91), `G0-Z-nnn` engine default state (10), `G0-nnn` gadget function and `G1-nnn` unit behaviour widget function (one row per single function; `-k` suffix where one inventory entry holds several functions), `G2-nnn` to `G9-nnn` one row per widget, `NUT-nnn` user widget.
- **Widget**: name and file.
- **Function**: short description of the function, written from the inventory.
- **Path**:
  - `runs itself`: engine or gadget behaviour; Godot only must not get in the way.
  - `via bridge`: needs a command or data through the bridge. The bridge command `cmd` can send any command id; that alone is no proof.
  - `rebuild`: Godot builds the control or display itself.
  - `widget button`: a Zero-K widget adds the button; the bridge calls `CommandNotify` and Godot needs its own button list.
  - `unclear`: not determined yet; the note must give the reason.
- **Status**:
  - `done`: complete and proven by a test (currently no row).
  - `partial`: part of the function works; the note says what is tested or missing.
  - `open`: not implemented or not proven (including: a run with the real engine is missing).
  - `dropped`: only with user approval.
- **Ticket**: ticket that carries the implementation; `none` means no ticket yet.
- **Evidence**:
  - `Test: <file>::<test function>` (with `@<sha>` if the test is in another commit); the test name is mandatory.
  - `UserApproval: ...`: the exact wording of a user decision (dropped rows only).
  - `ask user (dropping not approved)`: the inventory proposes dropping; the user has not agreed.
  - `none`: no evidence.
- **Source**: inventory file and line, or the source file from the group's status list.
- **Note**: deviation or reservation; may be empty.

## How a package finds its rows

1. Filter the **Ticket** column for the package's ticket.
2. Most rows have `none`: search **Widget** and **Source** for the files the package touches (`source_files.tsv` lists the files per group), or take the ID prefix of the group.
3. Enter the ticket in those rows, then update status, evidence and note.

## Changing the list

The check script holds three fixed lists, so that changes show up in review:

- `EXPECTED`: the row IDs per section. A missing or additional row fails; change it together with the list.
- `EVIDENCE`: the only test each row may cite. Register a new test there for exactly the rows it proves.
- `APPROVED` and `APPROVAL`: rows the user agreed to drop and the exact wording. Extend only after a real user decision.

## State

- Godot code checked at `zk-godot` @ `0c75869` (main merged into this package; ZKG-113, selection and control groups, is included).
- ZKG-115 (menu bar) is not in main; no row takes a status from it.
- `ablage/docs/inventur/abgleich-2026-11-27.md` (ZKG-110) is older than ZKG-113 and was only used as a hint, not as evidence.
- Ctrl click selects the units of a type **in camera view** (Zero-K `gui_selection_modkeys.lua`); the inventory text "whole map" is wrong (row G2-004).
- Behaviour in a real game is unchecked for the partial rows unless the note says otherwise; the cited tests do not run the real engine.
- The path of the `G2` to `G9` rows is given per widget, following the inventory.

## Count proof

| Section | Rows | done | partial | open | dropped |
| --- | --- | --- | --- | --- | --- |
| G0 commands (part A) | 91 | 0 | 8 | 83 | 0 |
| G0 engine states | 10 | 0 | 7 | 3 | 0 |
| G0 gadgets | 185 | 0 | 1 | 184 | 0 |
| G1 unit behaviour | 102 | 0 | 15 | 87 | 0 |
| G2 mouse, selection, camera | 15 | 0 | 5 | 10 | 0 |
| G3 to G8 | 127 | 0 | 0 | 127 | 0 |
| G9 developer, graphics, API | 37 | 0 | 0 | 18 | 19 |
| User widgets (ZKG-121/122) | 8 | 0 | 0 | 8 | 0 |
| **Total** | **575** | **0** | **36** | **520** | **19** |

Inventory entries `G1-016`, `G1-030` and `G1-051` describe no function of their own and have no row (`G1-016` is a note on `G1-015`).

G9: 19 graphics and shader widgets are dropped because the user decided so on 2026-11-26 (inventory README, no shader or graphics widgets).
