# orders

## Purpose

Lower part of the command menu at the bottom left: the commands of the selection and their states. Tabs and the build grid are shown by [build_menu](../build_menu/README.md) in the same window.

## Template

`LuaUI/Widgets/gui_chili_integral_menu.lua`, `LuaUI/Configs/zk_keys.lua` (Zero-K v1.14.10.3).

## Function

Inventory (in the team's archive, not in the repo): `docs/inventur/gruppe-3-bau-befehlsmenue.md`, section «Chili Integral Menu».

Visible as long as own units are selected and may be given orders. The commands are on the tab «Befehle» (commands), the states on every tab. Only the keys are labelled; name, value and key are in the hint.

With converted foreign assets, commands and state values show the original Zero-K icons (`LuaUI/Images/commands/`, commands in the `bold` style, states per value from `states/`); `widgets/shared/command_pictures.gd` maps actions to pictures (modelled on `LuaUI/Configs/integral_menu_config.lua`). Without the folder, with `--no-assets`, for an unknown action, a rejected file or a different number of values, the drawn symbol or the short name stays.

- Commands left, grid 6 x 3: Move, Fight, Patrol, Attack, Repair, Stop (target commands wait for a click, the running one glows) plus, from the command catalog of the bridge (`command_descs`, with short names), instant commands and the target commands Jump, Area Guard, Reclaim, Resurrect, Load Units, Unload Units, Manual Fire, Air Manual Fire, Place Beacon, Set Target Circle and Mex (`layout.gd` `TARGETED`: left click starts the target selection through `start_order`; right click or Esc cancels). Slots as in Zero-K: groups from slot 1, 7 and 13. Click with Shift appends; Alt, Ctrl and the right button pass to the command. Held Space or Meta queues at the front as in the world (Zero-K "CommandInsert"): instant commands go out with `meta`, Stop is queued at the front instead of emptying the queue, and with target commands the key counts at the click on the target. State buttons always apply immediately; the state keys react to Space likewise, not to Meta. Blocked commands are grey.
- States on the right, 4 x 3 from top to bottom and right to left, at most 12: symbol or original picture, one dot per value (the current one lit), key (`^` means Ctrl). With a mixed selection, symbol and dots are yellow (with an original picture, border and dots), and the value reported by the bridge is shown. Left click: next value, right click: previous one; retreat as in Zero-K: left click steps through the thresholds only (after the last one the first), right click sets Off. The absolute value is sent; until the bridge reports it (at most one second, or until the selection changes), the next press counts on from the sent value. If a further press leads back to the initial value, that one counts as reported only after the bridge reported something else in between. The display always shows the reported value.
- «Avoid anti air» (drawn symbol: a flight path around a gun) is a state of the bridge itself, shown whenever the selection contains own aircraft: Off, On, per unit, on by default for the Owl only ([protocol](../../../protocol/PROTOCOL.md#avoid-anti-air-the-bridges-own-button)). It has no key.
- Keys: N fire behaviour (a units tab of the build menu comes first), K cloak, H movement behaviour, Ctrl+R repeat, Ctrl+Q priority, O on/off, else impulse mode. They apply only while the selection has the state. Instant commands with a key (all keys: [hotkeys.md](../../../docs/hotkeys.md)): D special weapon, Ctrl+S stop production, Ctrl+W wait; Alt+A area attack, Alt+W terra mex, Alt+S global build cancel start the target selection. The keys of the basic commands and of the target commands belong to the core (`input/controls.gd`: J jump, G area guard, E reclaim, T set target circle, else resurrect, L load, U unload, D manual fire, else air manual fire, else beacon, W mex).

Rights: `zustand` (selection, command catalog), `absichten` (`start_order`, `cmd`, `set_state`), `bilder` (command icons). Settings `formation_rank`, `areaguard`, `settargetcircle` (see Deviation).

## Deviation

- Without foreign assets: own drawn symbols instead of one picture per state value.
- States in the order of the bridge (Zero-K has fixed slots).
- Movement behaviour and fire behaviour always cycle through all three values. Zero-K skips roam and return fire unless the options «Enable roam move state» and «Enable return fire state» are on.
- Hidden by default as in Zero-K: the commands Area Attack, Area Terra Mex, Cancel Target, Disembark, Exclude Pad, Guard, Area Guard, Set Target, Set Target Circle, Wait and the states Auswahlrang (selection rank), Transporter rufen (call transporter), Formationsrang (formation rank), Unit AI, Overkill-Vermeidung (overkill avoidance), Feuern auf Schilde (fire on shields) (`integral_menu_culling.lua`). Allow Attack Commands, Global Build and Kill Captured are also hidden by Zero-K, but are still shown here.
- The formation rank button (Lowest to High; left click next value, right click previous) appears with the setting `formation_rank=true` under `[orders]` in `user://widgets.cfg` (default off, as in Zero-K).
- Area Guard and Set Target Circle appear with the settings `areaguard=true` and `settargetcircle=true`; their keys G and T work while hidden.
- Action names that do not occur in `zk_keys.lua` (slots and symbols in `layout.gd`) are unchecked: unknown ones stand at the back and get a general symbol.

Compared with the template, these are missing:

- Further catalog commands with a target (for example Set Target, Area Attack, Area Terra Mex, one-click weapons with a target, drones, beacons of other kinds): no button here.
- A single click cannot take a wreck as target (the client knows no features): reclaim and resurrect wrecks with a circle.
- Jump arc (`view/jump_arc.gd`): the range ignores the unit's multiplier `jumpRangeMult`, and the colours do not show whether the landing spot is blocked by a structure or hidden in the fog.
- Widget commands that the bridge does not report; settings for the visibility per command and state, simplified or full state size, Meta+click for key assignment.
