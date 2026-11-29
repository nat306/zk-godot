# build_menu

## Purpose

Upper part of the command menu at the bottom left: tab bar, build grid with build buttons, factory orders and build queue. Commands and states are shown by [orders](../orders/README.md) in the same window.

## Template

`LuaUI/Widgets/gui_chili_integral_menu.lua`, `LuaUI/Widgets/api_draw_mouse_build.lua`, `LuaUI/Configs/zk_keys.lua` (Zero-K v1.14.10.3).

## Function

Inventory (in the team's archive, not in the repo): `docs/inventur/gruppe-3-bau-befehlsmenue.md`, section «Chili Integral Menu».

- Tabs as symbols in fixed order: commands, economy, defense, special, factories, mobile buildings, units. Only tabs with content; the bar appears only from two tabs. Name and key are shown in the hint.
- If the selection newly contains a factory (before there was none), «Einheiten» (units) opens; otherwise the open tab stays as long as it exists.
- Tab keys X, C, V, B, N (N: mobile buildings, without such the units of the factory; N again returns to the commands). Without a units tab for the selection, N sets the fire behaviour ([orders](../orders/README.md)).
- Grid 6 x 3 with the slots of the bridge, picture, metal cost and key. Grid keys QWERTY / ASDFGH / ZXCVBN by the position of the key; the label follows the keyboard layout.
- Build tab: the grid keys take precedence over all others (including X, C, V, B, N: there the bottom row). A grid key without a button and Escape lead back to the commands; Escape also discards a running command line, target selection or placement (Shift+Escape and Ctrl+Shift+Escape belong to the [menu](../menu/README.md); Shift+Escape cancels as well but does not close the tab by itself). After building or cancelling, the menu shows the commands again; during placement the grid keys are inactive. Switching tabs does not cancel the placement. Right-clicking a button cancels it.
- Factory: two rows of units. Click or key +1, Shift +5, Ctrl/Cmd +20 and Shift+Ctrl +100 (mouse only), Alt directly behind the running build (`behind`; only the first selected factory, with a repeat order at the front in all); right-click removes and ignores Alt. Slots without a button leave their key alone; A stays attack-move. In the factory tab, Escape belongs to the core (cancel target selection, otherwise clear the selection).
- Factory, third row: build queue of all selected factories per type with the count, the running build first with its progress; from seven types on, «...» in the hint names the rest.
- Dragging a build queue field shows its picture half transparent at the pointer with the count (ZK `api_draw_mouse_build.lua`), as long as the pointer is outside that field. Releasing changes nothing yet (see below).

Rights: `zustand` (selection, catalog, queue), `absichten` (build, factory order, cancel), `bilder` (unit pictures: the Zero-K build picture if the foreign assets provide one, else the picture from the model; headless the short name). Keys: see `widget.json`; the grid keys live in context `menue` and take precedence over all others while a build tab is open. No settings.

## Deviation

- The dragged icon names the count from two units on (the original from three). A queue change that rebuilds the queue fields ends the drag display.
- Tabs and buttons without labels (own tab symbols, own style).
- Alt in the factory follows Zero-K in the default setting ("Alt Inserts Behind"); there is no option to switch it off. Which factory is the first is determined by the selection order of the client, and unlike Zero-K the bridge passes the insertion first to `CommandNotify` (ADR 0011 W12).
- Grid at most three rows (factory: two): entries below move into free slots; what does not fit is not shown.

Compared with the template, these are missing:

- Clicks on the build queue (insert into block, remove, drag to the front, move; needs `queue_edit` in the protocol).
- The only free build option of a builder in the command tab.
- Terraform buttons and Build Plate (the bridge does not supply them), Alt on buildings (level rectangle).
- Tabs locked by mod options, locked build buttons, radar icons, special weapon progress.
- Further keyboard layouts for the grid to choose from, own grid assignment per tab (each grid key can be reassigned individually, but still without a menu).
- Meta+click to settings, keys or the value sheet; all options of the menu.
