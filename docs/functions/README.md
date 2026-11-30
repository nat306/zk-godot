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
  - `runs itself`: the engine, a gadget or a Zero-K widget without player control does it; Godot only must not get in the way.
  - `via bridge`: needs a command or data through the bridge. The bridge command `cmd` can send any command id; that alone is no proof.
  - `rebuild`: Godot builds the control or display itself.
  - `widget button`: a Zero-K widget adds the button; the bridge calls `CommandNotify` and Godot needs its own button list.
  - `unclear`: not determined yet; the note must give the reason.
- **Status**:
  - `done`: complete and proven by a test.
  - `partial`: something of the function is in the Godot client or the bridge, or, for a `runs itself` row, a part of it is proven on the real engine; the note says what is there, tested or missing.
  - `open`: nothing of the function is implemented in Godot or the bridge, or nothing of it is proven (for example behaviour that only the real engine could show).
  - `dropped`: only with user approval.
- **Ticket**: open ticket that carries the (remaining) implementation; `none` means no open ticket.
- **Evidence**:
  - `Test: <file>::<test function>` (with `@<sha>` if the test is in another commit); the test name is mandatory.
  - `Code: <file>::<symbol>` (`.gd` or `.lua` under `client/` or `bridge/`): the code exists; no test is claimed for the row.
  - `UserApproval: ...`: the exact wording of a user decision (dropped rows only).
  - `ask user (dropping not approved)`: the inventory proposes dropping; the user has not agreed.
  - `none`: no evidence (only open rows).
- **Source**: inventory file and line, or the source file from the group's status list.
- **Note**: deviation or reservation; may be empty.

## How a package finds its rows

1. Filter the **Ticket** column for the package's ticket.
2. Most rows have `none`: search **Widget** and **Source** for the files the package touches (`source_files.tsv` lists the files per group), or take the ID prefix of the group.
3. Enter the ticket in those rows, then update status, evidence and note.

## Changing the list

The check script holds fixed lists, so that changes show up in review:

- `EXPECTED`: the row IDs per section. A missing or additional row fails; change it together with the list.
- `EVIDENCE`: the partial and done rows, each with the only evidence it may cite. Every other row is open or dropped. Register a row there when something of it is implemented, with a test for exactly the rows it proves.
- `DONE`: the done rows. A done row needs a test.
- `ASKED`: the open rows that wait for a user decision about dropping.
- `APPROVED` and `APPROVAL`: rows the user agreed to drop and the exact wording. Extend only after a real user decision.

## State

- Code checked at `zk-godot` @ `0c75869` (main merged into this package; ZKG-113, selection and control groups, is included).
- ZKG-115 (menu bar) was merged after that check; no row takes a status from it.
- Line formation rows (`G1-001` to `G1-015` of Custom Formations, `G0-A-021`, `-050`, `-052`, `-055`, `-074`, `-077`, `-079`) were compared again on the ZKG-119 branch (main `7ade937` merged) with `client/formation_test.gd`: headless with a mock bridge, not the real engine.
- Target command rows (`G0-A-014`, `-025`, `-052`, `-074`, `-079`, `G0-027`, `G0-028`, `G6-017`) were compared on the ZKG-130 branch with `client/targets_test.gd`: headless with a mock bridge. `tests/couple_run.py targets` (headless real engine, ZKG-130) additionally covers jump, load and unload, manual fire on the ground and from the air, area reclaim, area resurrect and area mex; area guard and set target did not run on the real engine.
- Warning rows (`G8-002`, `G8-006`, `G8-009`) were rebuilt in ZKG-186 as the widgets `nuke_warning`, `noises` and `attack_warning`, compared with the Zero-K files of the installed game and checked with `tests/test_warnings.py`: headless client without a bridge, not the real engine.
- Rows `G6-033`, `G7-019` and `G8-011` (ZKG-189) were rebuilt as the widgets `unit_marker`, `ignore` and `morph_notice`, compared with the Zero-K files of the installed game and checked with `tests/test_notices.py`: headless client without a bridge and plain Lua for the bridge, not the real engine.
- `ablage/docs/inventur/abgleich-2026-11-27.md` (ZKG-110) is older than ZKG-113 and was only used as a hint, not as evidence.
- Ctrl click selects the units of a type **in camera view** (Zero-K `gui_selection_modkeys.lua`); the inventory text "whole map" is wrong (row G2-004).

- Rows `NUT-005` to `NUT-008` (ZKG-121) take their status from `tests/couple_run.py avoid` (headless real engine, run by `tests/test_avoid.py` when the engine is given).
- Rows `NUT-001` to `NUT-004` (ZKG-122) take their status from `tests/test_camera.py` (headless client with mock start data). The start data itself (`hello.ally_starts`) was checked with `tests/couple_run.py startpos` and `pause` (headless real engine); the client was not run against the real engine.
- Rows `G1-037` and `G1-065-1` (ZKG-154) take their status from `tests/couple_run.py gestures` (real client headless, real engine, with counter run).
- Rows citing `tests/test_engine_behaviour.py` (ZKG-153: orders and states, retreat, queue rules and unit behaviour widgets) take their status from `tests/couple_run.py behaviour` with the scenes `basic`, `orders` and `units` on the headless real engine against NullAI, each with a counter run. The test sends the orders through the bridge in the form the client sends them; the Godot client was not in the loop, so a `via bridge` row stays `partial` and only `runs itself` rows are `done`. Notes of `open` rows that start with "Real engine" record what was seen there (a gap, or a Zero-K command that works although neither Godot nor the bridge holds anything of the function, as with the retreat zones `G0-A-001`, `G0-008` and `G1-017`).
- Rows of ZKG-157 (`G0` gadget behaviour) cite the same module and take their status from the scene `gadgets` with its counter run `--without-gadgets` (the gadgets behind the results removed). State buttons and orders go through the bridge; units, targets and the extractor of `G0-109` are spawned by the test probe, which also keeps metal and energy filled.
- Rows of ZKG-161 (teleporter, set target and airpad orders) cite the same module and take their status from the scene `support` with its counter run `--no-commands`. Orders go through the bridge, the Godot client was not in the loop, so every row stays `partial`. `G0-070` (right click on an airpad) cites `tests/test_rightclick.py` (headless client, mock bridge).
- Rows of ZKG-163 (Ferry Points `G0-A-010`, `G1-046` to `G1-050`; Newton Firezone `G0-A-008`, `G0-A-009`, `G1-054` to `G1-059`) take their status from `tests/couple_run.py ferry` (real client headless, real engine, with counter run; cited through `tests/test_engine_behaviour.py`) and, for lines, rings and the switch, from `tests/test_ferry_firezone.py` (headless client, mock bridge). Flights and firing behaviour are unchecked.
- Rows `G1-017`, `G1-036-1` and `G1-039` (ZKG-158) take their status from `tests/couple_run.py retreat` (real client headless, real engine, with counter run); `G1-022` and `G1-023` from `tests/test_retreat.py` (headless client, mock bridge).
- Rows `G2-001`, `G2-008`, `G2-010`, `G2-011` and `G2-013` (ZKG-165) take their status from `tests/test_view_controls.py` (headless client without a bridge; the pointer warp of middle button scrolling needs a window system and was not tested, so `G2-010` is `partial`; `G2-001` is `partial` because the minimap pre-selection and the suppression by the right button are missing).
- Rows `G0-A-018`, `-019`, `-026`, `-053`, `-061` and `G0-Z-001` (ZKG-67, key bindings) take their status from `tests/test_hotkeys.py` (headless client, mock bridge). `G0-Z-001` was cited with `tests/test_engine_behaviour.py::test_fire_state` before; that run is named in its note. All bindings compared with Zero-K: [hotkeys.md](../hotkeys.md).
- Row `G7-008` (ZKG-179, chat) takes its status from `tests/test_chat.py` (headless client without a bridge; the chat code of the bridge with plain Lua 5.1 and a stubbed engine). No test with the real engine in the repository.
- Rows `G7-007` and `G7-010` (ZKG-183, player list and sharing) take their status from `tests/test_share.py` (headless client without a bridge; bridge with a stubbed engine). `tests/couple_run.py share` gives units, metal and energy to an allied AI on the real engine; squad control is not run there.
- Rows `G6-008`, `-009`, `-010`, `-013` and `-016` (ZKG-178) take their status from `tests/test_reach.py` (headless client without a bridge, one run with graphics). One headless engine run showed the catalog fields and the commander ranges of the bridge; the `cloak` field and the previews in a match were not checked.
- Rows `G3-016`, `G3-021`, `G6-014` and `G6-015` (ZKG-182) take their status from `tests/test_build_helpers.py` (headless client without a bridge; the stockpile function of the bridge with plain Lua 5.1 and a stubbed engine). No test with the real engine.
- Rows `G6-004` to `G6-006` (ZKG-185) take their status from `tests/test_unit_status.py` (headless client without a bridge; the bridge fields with plain Lua 5.1 and a stubbed engine). No test with the real engine.
- Rows `G3-007`, `G3-012` and `G3-013` (ZKG-188) take their status from `tests/test_build_helpers.py` (headless client without a bridge; the terraform and building starter functions of the bridge with plain Lua 5.1 and a stubbed engine). No test with the real engine.
- Rows `G5-007`, `G6-024` and `G6-036` (ZKG-187) take their status from `tests/test_reclaim.py` (headless client without a bridge; the features block of the bridge with a stubbed engine). No test with the real engine; the highlights were not checked as pixels.
- Rows `G6-023`, `G6-032` and `G6-034` (ZKG-190) take their status from `tests/test_world_marks.py` (headless client without a bridge; the bridge functions with plain Lua 5.1 and a stubbed engine). No test with the real engine.
- Rows `G4-014`, `G6-029` and `G7-013` (ZKG-191) take their status from `tests/test_info_widgets.py` (headless client without a bridge; the info block of the bridge with plain Lua 5.1 and a stubbed engine). No test with the real engine.

How the rows were checked:

- `G3` to `G8` (127 rows, one per widget): each row was compared with the inventory and with the client and bridge code at `0c75869` by keyword search and by reading the files that matched. This is a check per widget, not per single function of the widget. "No Godot code for this function found" is the result of that search, not a proof of absence. For `unclear` rows the inventory only read the file header, so the comparison rests on the short function text.
- `G0`, `G1`, `G2`, `G9` and the user widgets: status taken over from the first version of this list; the rows named in reviews, the button rows and the rows changed by the pass below were checked again. Any other `open` row there was not searched for in the code row by row.
- Buttons and state switches: the orders widget (`client/widgets/orders/widget.gd`) shows the commands of the selection generically (states except `HIDDEN_STATES`, at most 12; buttons of type `icon` and the target commands in `layout.gd` `TARGETED`, except `HIDDEN` unless an `OPTIONAL` one is switched on, one per action name, at most 18 slots; commands the game marks hidden are skipped). `G0-A`, `G0-Z` and the `G0`/`G1` rows whose function is such a button or switch were compared with it and with the command descriptions of the game data (`ea34cf76`). Rows that describe behaviour behind a button were not all compared.
- Second pass over the `open` rows: their function texts were read for operations Godot already offers (a button or state tile also cited by a `partial` row, right click, Shift/Ctrl/Alt passed with an order, a state change, own client code for the same function). A row is `partial` if the client or the bridge holds something specific for that operation, even if the effect is left to a Zero-K widget; the note then says so. A row stays `open` if it is a reaction of the game to ordinary orders, or needs a button, targeted command or key that Godot does not offer. Rows in `ASKED` stay `open`. This is a reading of texts and code, not a run in the real game.
- Test citations of the `G3` to `G8` rows were matched by reading the test code; citations taken over from the first version were not all matched again. No cited test was run for this list, and the tests use headless Godot and a mock bridge or no bridge, not the real engine. Behaviour in a real game is unchecked for all partial rows unless the note says otherwise.
- `Code:` evidence was found by reading the code; the check script only verifies that the symbol is defined in the file.
- The path of the `G2` to `G9` rows is given per widget, following the inventory.

## Count proof

| Section | Rows | done | partial | open | dropped |
| --- | --- | --- | --- | --- | --- |
| G0 commands (part A) | 91 | 0 | 50 | 41 | 0 |
| G0 engine states | 10 | 0 | 9 | 1 | 0 |
| G0 gadgets | 185 | 2 | 70 | 113 | 0 |
| G1 unit behaviour | 102 | 4 | 60 | 38 | 0 |
| G2 mouse, selection, camera | 15 | 2 | 10 | 3 | 0 |
| G3 to G8 | 127 | 0 | 61 | 66 | 0 |
| G9 developer, graphics, API | 37 | 0 | 1 | 17 | 19 |
| User widgets (ZKG-121/122) | 8 | 6 | 2 | 0 | 0 |
| **Total** | **575** | **14** | **263** | **279** | **19** |

Inventory entries `G1-016`, `G1-030` and `G1-051` describe no function of their own and have no row (`G1-016` is a note on `G1-015`).

G9: 19 graphics and shader widgets are dropped because the user decided so on 2026-11-26 (inventory README, no shader or graphics widgets).
