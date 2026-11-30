Godot client (project 4.7.2) for contract v8: displays the state and sends commands.

## Controls

| Input | Effect |
| --- | --- |
| Commander choice before the match starts | a click on a tile chooses, the cross closes without a choice (default Strike), the tile at the right edge opens it again ([README](widgets/commander_select/README.md)) |
| Start position before the match starts (if the match requires it) | left click on the ground chooses, another choice chooses again; the world shows the area, recommended points and the confirmed spot ([README](widgets/start_position/README.md)) |
| Menu: button at the top right, F10, Shift+Esc | resume, keep mouse in window (on by default, off on macOS), quit with confirmation; Shift+Esc also cancels a drag gesture, target selection or placement; Ctrl+Shift+Esc quits at once. The end screen has a button to quit ([README](widgets/menu/README.md)) |
| Chat | Enter opens the input (allies or all by the team), Alt+Enter allies, Ctrl+Enter all, Escape closes ([chat](widgets/chat/README.md)) |
| Players and sharing | list at the right edge with a button that gives the selected units ([player list](widgets/player_list/README.md)); Tab opens the share menu ([share menu](widgets/share_menu/README.md)) |
| Pause | Pause key, tile left of the game clock, or click on the banner (resume); commands remain possible ([README](widgets/pause/README.md)) |
| Left click, frame, double click | select own units as in Zero-K, with modifier keys and rank filter: [selection](#selection-and-control-groups) |
| 0 to 9, with Ctrl or Shift; Shift+Q | control groups: [selection](#selection-and-control-groups) |
| Right click (right button or two fingers) | as in Zero-K, rules under [right click](#right-click): attack, guard, repair, reclaim, wait at a teleport beacon, rearm at an airpad, metal extractor, otherwise move. Shift appends |
| Right drag (with a targeting mode: left drag) | Formation line like Zero-K "Custom Formations": [Line formation](#line-formation) |
| Command menu: tabs X C V B N, grid keys QWERTY / ASDFGH / ZXCVBN, states N K H O Ctrl+R Ctrl+Q | see [build_menu](widgets/build_menu/README.md) and [orders](widgets/orders/README.md) |
| Command buttons or M A P F R S | move, fight, patrol, attack, repair, stop; target commands wait for a left click, Shift appends |
| Area commands: target selection (F, R, E = reclaim), left drag | circle around the pressure point from 25 pixels of mouse path (wide pictures: 50); Shift appends and keeps the target selection, Alt/Ctrl/Meta are sent along. Attack dragged with Alt is an attack line |
| D, Ctrl+S, Ctrl+W, Alt+A, Alt+W, Alt+S | special weapon, stop production, wait, area attack, terra mex, global build cancel: [hotkeys](../docs/hotkeys.md) |
| Space (or Meta) with a command | queue at the front as in Zero-K "CommandInsert" (`cmd` with `meta`; with Shift at the place with the smallest detour). Also applies to clicks on the minimap and to the buttons of the command menu (target commands on clicking the target, instant commands at once). Stop (button or S) then does not empty the queue, but is queued at the front as `cmd` Stop with `meta`; if Stop is missing from the command catalog, nothing is sent. Meta also works together with the command keys M A P F R E S (with and without Shift); if the key is currently a grid key of an open build menu, Meta does nothing, likewise with the state and tab keys (with Space these act as without it). States ignore the key (the protocol forbids `meta` for them). Building at the front is not known to the protocol: nothing is sent |
| Build menu | select a building, left click places (Shift: several); `[` or Insert turns it in one direction, `]` or Delete in the other (both also with modifier keys) (R is repair, as in Zero-K); right click/Esc cancels. Shift-drag places a row (with Ctrl straight, with Alt a filled rectangle, with Alt+Ctrl only its edge; at most 256 places, occupied ones skipped); without Shift, releasing creates a building at the release point. Z/X or Shift+mouse wheel change the build spacing (per step 16 elmos; default per building from the catalog `default_spacing`, without it 4; changed values per type in `user://build_spacing.cfg`). Extractors snap to metal spots and are placed individually |
| Factory | click +1, Shift +5, Ctrl/Cmd +20 (with Shift +100), Alt directly behind the running build (as in Zero-K, only in the first selected factory; if it has a repeat order, at the front in all), right click removes (Alt then does not count); grid keys work like clicks (+1, Shift +5, Alt behind) |
| Selection bar | click: only this type; Shift-click: deselect type |
| Minimap at the top left (button with the arrows: bottom right) | left or middle button, also dragged: camera goes there; a right click commands as in the world; during target selection or placement the left click belongs to the command; if the command has no target there (e.g. reclaim without a unit), it moves the camera and the target selection stays ([README](widgets/minimap/README.md)) |
| Pointer over a unit, selection box | a ring shows which units a click or the release would take ([README](widgets/preselection/README.md)) |
| Middle button with the setting `middle_scroll` | camera moves towards the pointer; setting `smoothness` sets how soft the camera moves ([README](widgets/camera_motion/README.md)) |
| Camera positions (keys to be bound) | ten positions to save and recall, jump to the own start ([README](widgets/camera_positions/README.md)) |
| Ctrl+F5 | hide the interface; Ctrl+F5 or Escape shows it ([README](widgets/hud_hide/README.md)) |
| Camera | arrow keys or pointer at the window edge (4 points), drag with the middle button, trackpad two fingers; mouse wheel, pinch or Page up/down zoom; Alt+Left/Right rotate; Ctrl+Tab shows the whole map. No WASD |
| Esc | in an open build tab (except the factory one) back to the commands, discarding command line, target selection or placement; otherwise cancel line, target selection or placement, otherwise close the open menu, otherwise clear the selection, otherwise open the menu |
| Ctrl+L | fog on/off (like `togglelos` in Zero-K); on at start |
| Ctrl+Shift+B | frame rate display on/off (FPS and longest frame of the last second) |

Keys as in Zero-K (`LuaUI/Configs/zk_keys.lua`), centrally in `widgets/host/keys.gd`; the command buttons show the valid binding. Changes are stored in `user://keys.cfg`, one line per action, for example `fight=["Y"]` under `[tasten]` (empty list: no key); there is no menu for it yet. Deviations from Zero-K: rotation is on Alt+Left/Right, "move to selection" (`camera_selection`) is unbound, and the factory keys with Alt do not yet match Zero-K; deviations of the selection are listed under [selection](#selection-and-control-groups).

UI in the "Glas" style (colours and shapes in `widgets/shared/`, no blur): game time top right, metal and energy top centre, command and build menu bottom left (tabs, 6 x 3 grid by `catalog.menu`, states from `command_descs`, modelled on the Chili menu), selection next to it, health and build bars above units, radar contacts as diamonds, muzzle and impact effects from `events`, result screen at game end. Tiles show the build picture from the foreign assets if there is one, otherwise the client renders it from the model (headless: short name).

With `../assets-extern/` (or `--assets=<folder>`, `ZKG_ASSETS`) the client shows the map as a height field with the original texture and own details, occlusion from the heights, light and sky from the SMD, an angular rock rim instead of the map edge, rubble and boulders in space (`view/decor.gd`, own shapes) and converted models (all shield bots, commanders of all chassis, buildings, cloak bots) with team colour, PBR, the original normal map, shadows, walk cycle and rotating parts (wind turbine, radar), plus the Zero-K build pictures and command icons in the build menu, unit tiles and command bar. Without the folder or with `--no-assets` the own placeholders apply (flat ground, walkers, buildings). Units stand at the terrain height of the client; `pos.y` from the contract is not used for display.

Window: base size 1280 x 720 with stretch `canvas_items`/`expand`; HUD and pick radius scale with the window. On HiDPI screens the start window grows by the screen factor (`view/window_fit.gd`; untested on the Mac).

Display:

- Ground (`view/terrain.gdshader`): dust and basalt fields, cracked slabs, gravel, rock slopes; the detail textures are generated by `view/ground_detail.gd` at start (no image files in the repo). The metal patches painted into the map texture (`spots` in the manifest) are painted over and redrawn as ore deposits.
- Fog (`view/fog.gdshaderinc` in terrain, rock and flat ground): in sight unchanged, explored darker and desaturated, unknown darkest and blue-grey, radar without sight greenish, own jammer reddish; a bright line at the sight border, blue at the radar border. Units, rubble in space and the picture without sight data stay untouched. Settings in `user://widgets.cfg` under `[fog]`: `helligkeit` (0.7 to 1.5, default 1) and `erkundet` (default `true`; `false` shows explored like unknown); `view/fog_control.gd`; they also apply on the minimap; there is no menu for them yet.
- Range rings (`view/range_rings.gd` with `view/range_pick.gd` selects, `view/range_rings.gdshaderinc` draws in terrain and flat ground, without own geometry): for selected own units sight (white), radar (green) and jammer (red, dashed) from `catalog.units[*].sensors`; runtime values from `units[*].sensors` take precedence per sensor, 0 means no ring. Overlapping circles of one kind show only the shared outer contour. When placing a building with radar or jammer, its ring lies more strongly at the build spot (build row: one per place); the preview cannot be switched off. At most 32 rings: build spots first, then one after another the circle that extends furthest beyond those shown of its kind (up to 5 % of the radius it is dropped). The selection works at most 0.8 ms per frame and spreads over several frames for large selections (measured headless, 2000 units: under 2 ms per frame, complete after about 20 to 40 frames); with a new selection the most important rings appear first, deselected ones vanish at once. It is recomputed after a change of selection, settings or catalog, otherwise 0.2 s after the last selection and only with a new game frame; if the build preview fills all 32 places, the selection rests. The centres follow the displayed unit every frame. Settings in `user://widgets.cfg` under `[ranges]`: `sicht`, `radar`, `stoersender` (default `true` each); there is no menu for them yet.
- Info displays: changed game options before the match ([modoptions_info](widgets/modoptions_info/README.md)), map points of allies ([point_tracker](widgets/point_tracker/README.md)), pressed keys and mouse buttons, off by default ([input_display](widgets/input_display/README.md)).
- Range and aim previews (`view/reach_overlay.gd`, values checked by `state/reach.gd`), ground-following rings, one mesh per layer, rebuilt only on change: rings of fixed defences with the types, colours and default visibility of Zero-K `gui_defenserange.lua` (enemy ground, air, antinuke and shield; own only antinuke; enemy defences are remembered until their place is in sight without them); decloak radius of selected own units; weapon ranges of selected own units (setting `[reach] weapons` in `user://widgets.cfg`, default `false` as in Zero-K, no menu yet); blast radius at the build site (fusion, singularity, geothermal, caretaker and nuke silo always, others while Space or Meta is held); while aiming an attack, area of effect and spread at the pointer. Missing compared with Zero-K: merged circles, damage text, ballistic impact points, special previews for manual fire and jump, range ring of the building being placed, spectator defaults.
- Units: team colour, wear and dust (`view/team_unit.gdshader`), own additional light only for units (render layer 2). Team colours: own blue, allies green, enemies red, magenta, yellow or violet (`view/unit_model.gd`); team paint stays free of dust and glows faintly.
- Shields: team-coloured, mixed in (not additive), clear inside, with only a faint light on the ground (`view/shield.gdshader`, `view/lights.gd`).
- Light: near-neutral sun and ambient light with mildly tinted ground (`view/terrain.gd`, `view/terrain_pbr.gdshader`).
- Wrecks and debris (`state/features.gd`, `view/wrecks.gd`, `view/wreck.gdshader`): the features of `snapshot.features` stand on the terrain with the Zero-K wreck models (darkened, dusty; a fresh one under a destroyed unit glows for a few seconds), drawn as one MultiMesh per model and 2048-elmo cell. Wreck and debris names without a converted model get a generic debris heap; other features (trees, rocks) are not drawn. Terrain craters are not transported.
- Scorch marks (`view/effects.gd`): up to 0/32/56/56 decals (low/medium/high/hero) for 90 s; hits close to a mark renew it, marks under destroyed units outlast those of hits.
- Overview: from camera distance 1900 on, screen symbols in team colour fade in and the team rings fade out (`view/unit_icons.gd`; diamond mobile, square buildings, star commander).
- `--shots` renders independently of window and screen at 1920 x 1080.
- `--graphics=low|medium|high|hero` (default high; `view/graphics.gd`): low keeps the procedural ground and no dynamic lights; medium adds the textured ground (`view/terrain_pbr.gdshader`), glow and up to 12 effect lights; high adds screen space ambient occlusion, up to 32 lights and SMAA on top of the 4x MSAA of `project.godot` (no TAA, which would smear moving units); hero, the most expensive tier and made for still pictures, adds indirect light and reflections in screen space, 64 lights (6 with shadows) and renders the 3D picture 1.5 times as wide and high (2.25 times the pixels). Ambient occlusion, indirect light, reflections and scorch marks need the Forward+ renderer. Muzzle flashes, impacts, destruction and their lights follow the bridge events; all running effects together use at most 240 (low), 480 (medium), 720 (high) or 2400 (hero) mesh nodes, new effects get thinner above 70 % of this budget and then replace the oldest ones (destructions last), mesh nodes and materials are reused (idle ones stay hidden), effects outside the view are not drawn or animated, and a new map removes them (`view/effects.gd`). The textured ground needs the layers in `<assets>/original/ambientcg/`; without them the client warns once and keeps the procedural ground; beams, tracers and nano streams exist in `view/effects.gd` but the bridge sends no target or builder link yet, so only the staged pictures show them.
- `--texture-compression=on` and `--shadow-16bit=on` (each off by default; `view/graphics.gd`): two memory savings, switchable separately for A/B measurements. The first block compresses the textures of unit models, wrecks and ground layers when they are loaded (`view/texture_pack.gd`; only where the renderer supports S3TC or RGTC respectively), the second uses a 16 bit instead of a 32 bit directional shadow atlas (`--shots` with `hero` or maximum quality sets its own 32 bit atlas). Without them textures and shadows are as before. On the software renderer both together drew about 15 % slower (`docs/measurements.md`); the effect on a real GPU is unmeasured. Mac start file: `launcher/macos/README.md`.

Renderer: Forward+ (Vulkan/Metal), fallback to OpenGL 3 (`rendering_device/fallback_to_opengl3`); SSAO and screen AA only under Forward+.

## Selection and control groups

Rules in `input/selection.gd` and `input/groups.gd`. Sources: Zero-K v1.14.10.3 (paths under `LuaUI/`) and the engine Recoil (`rts/Game/`).

| Input | Effect | Source |
| --- | --- | --- |
| Click | only this own unit; into empty space: clear the selection (with Shift or Ctrl it stays) | engine `UI/MouseHandler.cpp` |
| Shift-click | add unit, deselect selected one | `Widgets/gui_selection_modkeys.lua:127-158` |
| Ctrl-click | all of the type in the picture; with Shift add to it, on a selected one: deselect type in the picture | ditto |
| short drag from a unit (under 0.15 s and 150 pixels; settings `leeway_time`, `leeway_distance`, 0 switches it off) | counts as a click | ditto (`leeway`) |
| Frame | replaces; Shift appends; Ctrl deselects the selected ones in the frame and adds the others | engine `UI/MouseHandler.cpp`, `SelectedUnitsHandler.cpp` |
| Double click | all of the type in the picture, with Ctrl on the map; Shift and Ctrl keep the selection | engine `SelectedUnitsHandler.cpp` |
| Rank filter (frame, click with several hits, groups) | only the highest rank remains: building 1, builder and factories 2, otherwise 3 (catalog value, `rank`). Alt removes rank 3, Ctrl and group key no longer distinguish from rank 1, Shift not at all; a single unit and pure deselection remain | `Widgets/gui_selection_hierarchy.lua:315-422`, `Configs/selection_rank.lua:6-18` |
| Ctrl+A / Ctrl+Z / Ctrl+X | all / all types of the selection / these types in the picture | `Configs/zk_keys.lua:173-183`, engine `UI/SelectionKeyHandler.cpp` |
| Ctrl+E / Ctrl+I | from the selection: at most 30 % health / the idle ones | ditto |
| Ctrl+F / Ctrl+G | mobile without builders / name contains «Raptor» | ditto |
| Ctrl+S / Ctrl+T | aircraft with radar, without builders and transporters / flying transporters | ditto |
| Ctrl+C | next commander with camera | `Widgets/gui_chili_core_selector.lua:456-490`, `zk_keys.lua:92` |
| Ctrl+B / Z | all idle builders / cycling through one with camera, Shift+Z: the one nearest to the pointer added (without factories, air pads, reef) | ditto `:122-142, 536-590`, `zk_keys.lua:174, 181` |
| Ctrl+0 to 9 / Ctrl+Shift+digit | set group to the selection (without selection clear it) / add the selection to it; a unit has at most one group | engine `UI/Groups/GroupHandler.cpp` |
| Digit / Shift+digit | select group / add to selection | ditto |
| digit a second time within 0.4 s (or with Space/Meta) | camera to the selected group | `Widgets/gui_group_recall_fix.lua:24-50, 139-176` |
| Shift+digit with setting `shift_adds` (default off) | the selection joins the group first | `Widgets/gui_group_recall_fix.lua` |
| Alt+digit, Alt+backquote, Ctrl+backquote | automatic groups per unit type ([widget](widgets/auto_group/README.md)) | `Widgets/unit_auto_group.lua` |
| no default key: `select_all_visible`, `select_landw`, `selectairw`, `select_visible_constructor`, `select_same_except_builder`, `select_half`, `select_one`, `select_idle`, `select_constructor`, `select_non_constructor`, `lowhealth_60`, `lowhealth_100`, `highhealth_no_rearm_30`, `_60`, `_100`, `uikey1`, `uikey1a`, `uikey1b`, `uikey2a`, `uikey6`, `uikey7`, `clear_selection` | the Zero-K filters of that name; bind them in the keys window or `user://keys.cfg` | `Widgets/gui_selectkeys.lua`, engine `UI/SelectionKeyHandler.cpp` |
| Shift+Q | take the selection out of its groups | `zk_keys.lua:111` |

The engine manages the groups (snapshot field `group`, message `group`); grouped own units carry their number as a small mark (`input/group_marks.gd`, as `Widgets/unit_auto_group.lua`). Whether new units inherit the group of their factory (Zero-K option «Inherit Factory Control Group», default off) and that a transformed unit keeps its group is handled by `Widgets/unit_start_state.lua:1212-1230` in the engine itself; the client does nothing for it. Zero-K's key widgets do not see the client's inputs, therefore the client implements their rules itself.

macOS: as in Zero-K, Ctrl-click serves the selection, right click is the right button or two fingers. Godot turns Ctrl-click into the right button; `input/mac_ctrl.gd` reverts this as the only place. Consequence: on the Mac, also a right click with Ctrl held counts as a left one (untested on the Mac).

Deviations from Zero-K: no `selectmissiles`, no health/ammo filters with rearm orders, no selection by transport load, no rank setting per unit, and no consideration of retreat in the rank filter; while a build menu is open, Shift+Q and Z belong to the grid keys.

## Right click

`state/commands.gd` (`context_type`) determines the command, the first matching row applies. World and minimap behave the same. Sources: Zero-K v1.14.10.3, `LuaUI/Widgets/`; the bridge does not apply these `DefaultCommand` rules.

| Under the pointer, selection | Command | Source |
| --- | --- | --- |
| enemy or radar contact, selection with weapon | attack | as before |
| unfinished enemy, no weapon, reclaim offered | reclaim (finished enemies: move) | `unit_default_commands.lua:47-54` |
| own or allied teleport beacon, selected units can wait there | wait at the beacon (also with Meta at the front) | `unit_teleporter.lua`, `DefaultCommand` |
| own or allied airpad (airpad, plane factory, carrier), selection with an aircraft that builds nothing | rearm at this pad | `unit_bomber_command.lua`, `DefaultCommand` |
| finished own or allied factory or finished mobile builder, guard offered (damaged or not) | guard | `unit_default_commands.lua:13-45, 55-69`; undamaged as the engine |
| otherwise damaged or unfinished own or allied unit, selection with builder | repair | as before |
| ground at most 60 elmos next to a free metal spot, all selected build extractors | extractor on the spot; if an unfinished own or allied one stands there, continue building it; with Meta nothing (the protocol cannot queue building at the front) | `cmd_mex_placement.lua:357-374, 1322-1347, 1392-1397`, `api_shared_functions.lua:290-316` |
| otherwise | move | as before |

Right drag over something guardable draws a line; only releasing without a line guards (`cmd_customformations2.lua:95-109, 182-184`). On the metal spot the press already builds; dragging draws no line there. A short drag over a guardable unit stays a guard order, see [Line formation](#line-formation) for the guard override.

## Target commands

A button of the orders widget or the key starts the target selection; a left click gives the target, a drag draws a circle (area commands), right click or Esc cancels, Shift appends and keeps the selection.

| Key | Command | Click on a unit | Click on empty ground | Drag |
| --- | --- | --- | --- | --- |
| J | jump | ground under it | jump there | line (several jumpers) |
| G | area guard | the unit | circle of radius 0 | circle |
| E | reclaim | the unit | nothing, as the engine | circle |
| T | set target circle, else resurrect | set target circle: the unit; resurrect: nothing | set target circle: radius 0; resurrect: nothing | line with Alt for set target circle, else circle |
| L | load units | the unit | nothing, as the engine | circle |
| U | unload units | the unit | radius 0 | circle (line with Alt) |
| D | manual fire, else air manual fire, else place beacon | the unit (beacon: the ground) | the point | line (Alt for the weapons) |
| W | mex | circle of radius 0 | circle of radius 0 | circle |

While jump is selected and the pointer is over the world, `view/jump_arc.gd` shows what Zero-K's `gui_jumpjets.lua` shows: per selected jumper the arc to the pointer and the range circle (catalog field `jump`). Green in range, dull red out of range, red from where terrain blocks the arc. With Shift the arc starts at the unit's last open target; the circle is orange if that is only an estimate (not a move, fight or jump).

The target marks of jumps follow the jump queue of the unit (snapshot field `jumps`), not the distance to the target: group jumps land beside it and the game drops refused targets. A mark ends when its jump has been in the queue and left it, or when the queue has not shown it within 90 frames after the command was accepted. Without the field (units that cannot jump, an older bridge) the distance rule applies.

## Line formation

After `cmd_customformations2.lua`. A line gives every unit its own point at equal spacing with short ways; it is visible from the start of the drag and fades after release. Under 20 elmos it counts as a click; another button or Esc discards it.

| Input | Effect |
| --- | --- |
| Right drag, or left drag with M, A, P, J (jump), placing a beacon | line order; Shift on release appends and keeps the targeting mode until Shift is released |
| Alt + drag with attack, manual fire (D), unload (U), set target, set target circle (T) | the targets are spread along the line |
| One unit, or Alt with a movement order | path mode: waypoints while dragging, at least 50 elmos apart; Esc only stops further ones |
| Ctrl with a line; with a right click that moves; with a targeting click for move, fight, patrol, jump or placing a beacon; for attack, manual fire, unload, set target and set target circle only if Alt is held too | group speed: the units drive at the pace of the slowest one (Zero-K wanted speed); counts at release, in path mode when the first waypoint is sent |
| Space (Meta) | insert at the front of the queue |
| Drag starting on a guardable unit | a long drag becomes a movement line (setting `override_guard`), a click or short drag guards |
| Drag on the minimap | the same line, shown on the minimap |

Such a line or click without Ctrl lifts the cap again, only for selected units this client has capped. Other orders leave it: an attack, manual fire, unload or set target click without Alt, a right click that attacks, guards or repairs at once, area circles, building, command buttons. Unlike Zero-K, an Alt right click on an enemy also attacks at once here (Zero-K handles it in the line widget, with group speed). After a new connection the client no longer knows which units it capped.

Units with another formation rank (state button, 0 to 3) get their own line per rank, offset by `rank_gap` per step below the highest rank (movement orders only). With an active targeting mode the right button cancels, as in Zero-K, unless `right_line` is set.

Settings in `user://widgets.cfg` under `[formation]` (no menu yet): `spread` (`never`, `move` default, `all`: spread unit types evenly), `ignore_size` (1: types with at most this many units join the largest type), `rank_gap` (100), `draw_mode` (`both`, `lines`, `dots`), `line_width` (1 or 2), `dot_size` (0.5 to 2), `override_guard` (`true`), `right_line` (`false`).

## Structure

`main.gd` wires connection, state, display and input, creates the unit pictures (the host passes them on to widgets), starts the widget host and the test modes; it builds no menus. Each part is individually replaceable. `--port=<n>` changes the port of the bridge (default 47800).

| Folder | Task | Knows |
| --- | --- | --- |
| `net/` | `bridge_link.gd`: TCP, line framing, JSON objects in and out (4096-byte limit); `activity.gd`: life sign `afk` on real user input (at most every 2 s, never without input; Zero-K lag monitor) | only the transport format; `activity.gd` the contract version from `state/world_state.gd` |
| `state/` | `world_state.gd` interprets all messages (with type check), units, selection, open targets; `catalog.gd` types, build menu, metal spots, command and state catalog of the selection (`command_descs`), sensor ranges per type; `sight.gd` sight grid (`snapshot.sight`): picture with sight, radar, jammer, explored (per game), textures now/before and the global shader parameters `zkg_sight*` (display: `view/fog.gdshaderinc`); `commands.gd` creates `command` (also `cmd`, `set_state`; right clicks with `right`) and `select` and sends at most 32 lines / 8000 bytes per 50 ms, counted from the last line really sent (bridge limits; the rest waits in order). Without scene nodes | nothing else |
| `view/` | ground, sky, camera, units (`unit_catalog.gd`: defid -> appearance), target markers, bars, effects, build preview, range rings, status display and hints (`hud.gd`); reads the state | `state/`, `input/placement.gd`, `input/formation.gd` (length), `widgets/shared/` (colours) |
| `input/` | mouse, trackpad, keyboard (`controls.gd`), placement and build row (`placement.gd`), calculation of the command lines (`formation.gd`), selection frame while dragging (`selection_box.gd`, on the HUD below the widgets) | `state/`, `view/` (camera, selection on screen), `widgets/host/` (keys, user files), `widgets/shared/` (colours) |
| `widgets/host/` | widget host, interface `api`, settings storage and key binding (ADR 0011), see [README](widgets/host/README.md); knows no widget by name | `state/` (signals and read access), `input/controls.gd` and `state/commands.gd` (intents) |
| `widgets/<id>/` | menus and displays of the interface: one widget each with manifest and README: `menu` (menu button and game menu), `minimap` (map at the top left or bottom right), `economy` (resource bar), `game_end` (result screen), `debug_perf` (frame rate at the top right, log line `perf:`), `selection` (selection panel), `commander_select` (commander choice before the game starts), `orders` (commands and states), `build_menu` (tabs, build grid, build queue), `pause` (tile and banner), `start_position` (area and choice before the game starts), `start_countdown` (time until the game starts and whom it waits for), `morph_notice` (message after a morph), `unit_marker` (markers for spotted enemy types), `ignore` (hide the chat of chosen players) | only its own folder, `widgets/shared/`, the host's `api` |
| `widgets/shared/` | shared theme (ADR 0011), style A "Glas": `theme.gd` colours and metrics, `style.gd` surfaces, bars, text, tooltips and drawn symbols, `tile.gd` tile, `card.gd` menu surface, `portraits.gd` unit and command pictures (`command_pictures.gd`: action -> picture), `health.gd` bar colour; knows no widgets | `view/unit_catalog.gd`, `view/unit_model.gd` (unit pictures), `view/external_assets.gd` (via `portraits.assets`) |

Signals of the state: `map_changed`, `frame_changed`, `catalog_changed`, `spots_changed`, `game_changed`, `economy_changed`, `unit_added`, `unit_changed`, `unit_removed`, `unit_destroyed`, `unit_killed`, `unit_morphed`, `events_received`, `selection_changed`, `orders_changed`, `command_answered`, `commanders_changed`.

## Tests and pictures

- `GODOT=<path> python3 -B tests/test_client.py`: `play_test.gd` (`godot --headless --path client -- --play-test`) plays via mouse and keyboard events against `mock_bridge.py --scene skirmish`. `--ui-shots=<folder>` saves pictures of the menus with graphics. `commander_test.gd` (`--commander-test`) likewise checks the commander choice against `mock_bridge.py --scene skirmish --pregame 240`, `start_test.gd` (`--start-test`) start position, start countdown and pause against `mock_bridge.py --scene skirmish --pregame 240 --startpos --countdown 5`.
- The same call checks with `targets_test.gd` (`--targets-test`, `mock_bridge.py --scene targets`) the target commands: button, key, click, circle, cancel, Shift queue and the data of the jump arc.
- The same call checks with `host_test/run.gd` without bridge the widget host, settings storage and key binding (test widgets in `host_test/`).
- The same call checks with `formation_test.gd` (`--formation-test`, `mock_bridge.py --scene army`, 300 units) command lines, send rhythm and the gestures (build row, rectangle, build spacing, area commands, formation ranks, front queueing, split from 256 units, commands from the minimap, compute time of the build row). It also covers the unit assignment, path mode, group speed, target commands as lines, guard override, line settings and minimap lines.
- `GODOT=<path> python3 -B tests/test_reach.py`: range and aim previews (`host_test/reach_run.gd`).
- `GODOT=<path> python3 -B tests/test_ranges.py`: range rings (`host_test/ranges_run.gd`), see [tests](../tests/README.md).
- Every second the client writes a line `perf: fps=… worst_ms=… units=… snapshot_age_ms=…` (longest frame, age of the last snapshot, -1 without). Positions and rotations move smoothly over the measured snapshot interval (10 and 5 Hz alike).
- `shots.gd` saves a fixed camera move as PNG (1920 x 1080) with camera data (`godot --path client -- --shots=<folder>`, scene: `tests/mock_bridge.py --scene showcase --assets assets-extern`), plus one close-up per model kind `n-<defid>`; `ZKG_SHOTS_ONLY=<name>,…` limits to single views. `ZKG_SHOTS_STAGE=1` with `--scene battle` adds the staged battle views (`shots_stage.gd`); `ZKG_SHOTS_MSAA=2|4` lowers anti-aliasing and `ZKG_SHOTS_SETTLE=<s>` shortens the wait per view, and `ZKG_SHOTS_FRAMES=<n>` records the mean frame time over n frames in the JSON. `ZKG_SHOTS_QUALITY=max` takes pictures in a quality far beyond the game, with its own settings (`max_quality`: MSAA 8x requested, SMAA, 16x anisotropic filtering, full meshes, 8192 shadow atlases, softest shadows, ambient occlusion and indirect light at full resolution), up to 3840 x 2160, 3D rendered at `ZKG_SHOTS_SCALE=1..2` (default 1.5); a software renderer needs minutes and about 5 GB at 4K and scale 1. `ZKG_SHOTS_VIEWS=<file.json>` replaces the views by own staged pictures `{name: {"eye": [x, y, z], "target": [x, y, z], "sun": [[x, y, z], [r, g, b], energy], "dof": bool, "fov": degrees, "hud": bool, "select": [unit ids], "tab": "economy"}}` (all but eye and target optional); with `hud` in any view the picture is the game window with its HUD, health bars and selection (use a screen at least as large, e.g. `--resolution 3840x2160`).
