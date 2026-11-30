# Key bindings compared with Zero-K (ZKG-67)

Source: `LuaUI/Configs/zk_keys.lua` of the game files, every entry of `keybinds` that has a key. Target: the default keys of the Godot client (`client/widgets/host/keys.gd`, `client/input/controls.gd`, `client/input/selection.gd`, the `widget.json` files). Checked headless with a mock bridge; nothing here was tried on the real engine.

Status: **same** (was already there), **added** / **changed** (this package), **differs** (the function exists, the binding is not the same), **no function** (neither client nor bridge handling exists; nothing was built), **not bound** (the bridge could send it, but the client has no handling that could be reused safely).

## Added or changed in this package

| Zero-K action | Key | Status | Behaviour in the client |
| --- | --- | --- | --- |
| `buildfacing inc` / `dec` | Any+Insert / Any+Delete | changed | before only without modifiers, now with any (while placing) |
| `oneclickwep` | D | added | acts at once; order on D as in Zero-K: manual fire, air manual fire, this one, beacon. No ability number is sent |
| `stopproduction` | Ctrl+S | added | wins over the selection key `uikey4` when the selection offers it (a greyed out command is not sent, the selection key acts then) |
| `wait` | Ctrl+W | added | also with Shift (append); the button stays hidden as in Zero-K |
| `areaattack` | Alt+A | added | starts the target selection (circle) |
| `areaterramex` | Alt+W | added | starts the target selection (circle); no button |
| `globalbuildcancel` | Alt+S | added | starts the target selection (circle); offered only with the Zero-K global build widget enabled |
| `firestate` | N | added | next value; while the build menu has a units tab for the selection, N opens that tab instead |
| `pushpull` | O | added | next value; a selection with on/off (`wantonoff`) switches that one first |

## Build helpers while placing (ZKG-188)

| Zero-K | Key | Behaviour in the client |
| --- | --- | --- |
| `gui_persistent_build_height.lua`: height mode, raise, lower | B, C, V (any modifier); Alt+wheel, Alt+middle button | actions `buildheight_toggle`, `buildheight_inc`, `buildheight_dec`; settings `enterSetHeightWithB`, `altMouseToSetHeight` under `[formation]`, no menu yet |
| `unit_building_starter.lua`: only start buildings | Q held (any modifier) | action `buildstarter` (Any+Q and Shift+Q) |

Shared keys while a building is being placed:

* B, C, V open the build menu tabs factory, defence and special otherwise; during placement they belong to the build height, as the Zero-K widget consumes them (C and V also while the height mode is off). With `enterSetHeightWithB` off, B opens the factory tab again. The grid keys of an open factory tab still come first.
* The selection keys with Ctrl on these letters (Ctrl+B, Ctrl+C) keep their meaning while placing.
* Any+Q covers `groupclear` (Shift+Q) while placing, so that queued orders can be given with Q held. Zero-K only reads the key state; this is a difference.
* Alt+wheel changes the height instead of zooming. Not rebuilt: inserting a build at the front of the queue with Space (the protocol has no such order).

An open build tab keeps its grid keys: there Alt+A, Alt+S, Alt+W and N belong to the grid.

## Already the same

| Zero-K action | Key |
| --- | --- |
| `rawmove`, `fight`, `patrol`, `attack`, `repair`, `stop` | M, A, P, F, R, S |
| `reclaim`, `areaguard`, `areamex`, `jump`, `unloadunits`, `loadunits` | E, G, W, J, U, L |
| `manualfire`, `airmanualfire`, `placebeacon` | D |
| `settargetcircle`, `resurrect` | T |
| `movestate`, `repeat`, `priority`, `wantcloak`, `wantonoff` | H, Ctrl+R, Ctrl+Q, K, O |
| `buildfacing inc` / `dec` on `[`, Shift+`[` / `]`, Shift+`]` | (Insert and Delete: see above) |
| `pause`, `toggleoverview`, `togglelos` | Pause, Ctrl+Tab, Ctrl+L |
| `buildspacing inc` / `dec` | Any+Z / Any+X (while placing) |
| `group0` to `group9`, `groupclear` | Any+0 to Any+9, Shift+Q |
| selection filters of the `select ...` entries, `selectcomm`, `selectidlecon_all`, `selectidlecon` | Ctrl+A/E/F/G/I/S/T/X/Z, Ctrl+C, Ctrl+B, Any+Z |
| `moveforward`, `moveback`, `moveleft`, `moveright`, `moveup`, `movedown` | Any+arrows, Any+PageUp/PageDown |
| `crudemenu`, `exitwindow`, `quitforce`, `crudesubmenu` | Esc, Shift+Esc, Ctrl+Shift+Esc, F10 |
| `hideinterfaceandcursor` | Ctrl+F5 (hides the interface; the cursor stays) |
| `chat`, `chatally`, `chatall`, `edit_escape` | Enter, Alt+Enter, Ctrl+Enter (also Shift+Enter), Esc ([chat](../client/widgets/chat/README.md)) |

## Differences kept

| Zero-K action | Zero-K key | Client |
| --- | --- | --- |
| `epic_chili_integral_menu_tab_economy` / `defence` / `special` / `factory` / `units` | Any+X / C / V / B / N | the letter and Shift+letter; not with Ctrl (selection keys, Zero-K can ignore Ctrl too) or Alt (Zero-K ignores Alt) |
| `moveup`, `movedown` | Any+PageUp/PageDown | same keys, in the client they zoom |
| `selfd` | Ctrl+K | not bound: the client has no self-destruct handling, and sending it was not checked on the engine |
| `loadselected` | L | not bound: L starts load units; how Zero-K chooses between the two commands on L was not checked |
| `selectmissiles` | Any+D | not bound: a Zero-K widget action the bridge does not report as a command |
| `field_fac_select` | I | not bound: needs a unit target the client cannot aim for this command |
| `build_field_unit`, `techup` | U | not bound: no handling in the client (U unloads) |

`lastmsgpos` (F3) is bound in part: it moves the camera to the last "under attack" warning (`widgets/attack_warning`).

`showeco` (F4) is bound in part: it switches the geothermal pillars, crosses and right click building of `widgets/highlight_geos`; there is no metal map view.

## No function in the client or bridge

| Zero-K action | Key |
| --- | --- |
| `chatswitch...`, text editing (`edit_...`, `pastetext`) beyond the keys of the Godot text field | Alt/Ctrl variants, editing keys |
| `drawinmap`, `clearmapmarks` | backquote and similar, Alt+backquote |
| `speedup`, `slowdown`, `singlestep`, `forcestart` | + / -, Alt+O, Alt+F |
| `specteam 0` to `19` | 0 to 9, Ctrl+0 to 9 (the digits select groups in the client) |
| `togglecammode`, `movereset`, `movetilt`, `increaseviewradius`, `decreaseviewradius`, `controlunit` | Ctrl/Shift+Backspace, Alt, Ctrl, Home, End, Alt+P |
| `showelevation`, `showpathtraversability`, `togglestatsgraph`, `luaui showhealthbars` | F1, F2, Alt+F1, Alt+F9 |
| `savegame`, `createvideo`, `screenshot png` / `jpg` | Ctrl+Shift+F8, Ctrl+Shift+F10, F12, Ctrl+F12 |
| `viewlobby`, `luaui tweakgui`, widget list, console, `gameinfo` | F11, Ctrl+F11, Alt+F11, F8, Ctrl+Alt+I |
| `debug`, `debugcolvol` | Ctrl+Alt+N, Ctrl+Alt+B |

## Keys only the client has

Tab opens and closes the share menu (Zero-K shows it while Tab is held). Alt+Left/Right (camera rotation), Ctrl+Shift+B (frame rate), Alt+0 to 9, Alt+backquote and Ctrl+backquote (automatic groups; Zero-K defines them in the widget, not in `zk_keys.lua`).

## Tests

`tests/test_hotkeys.py` (`client/host_test/hotkeys_run.gd`) covers every added or changed binding; the selection keys are covered by `tests/test_selection.py`.
