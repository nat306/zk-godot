# selection

## Purpose

Selection window at the bottom: what is selected, and for one unit its values and queue.

## Template

`LuaUI/Widgets/gui_chili_selections_and_cursortip.lua` (Zero-K v1.14.10.3).

## Function

Inventory (in the team's archive, not in the repo): `docs/inventur/gruppe-5-wirtschaft-info-minimap.md`, section «Chili Selections & CursorTip v2».

Visible while something is selected; right of the command menu, or at the left edge without it (spectator, end of game). The panel catches the mouse. If the minimap occupies the bottom right corner, the panel shrinks so far that it stays left of it.

- Several units: one tile per type with picture (without graphics an abbreviation), count, average health (unknown counts as full) and names as hint, at most 10 types. Left click selects only this type; Shift+left click deselects it.
- One unit: picture, name, health bar with points, build state and up to 7 entries of the queue with count; the first one shows the build progress.

Rights: `zustand` (selection, units, catalog), `absichten` (`select` on click), `bilder` (unit pictures). No keys, no settings.

## Deviation

Compared with the template, these are missing:

- Grouping only when space is short (`groupbehaviour`; here always by type), pictures per unit, group info, sorting by health, symbol size.
- Bars for special weapon, jump and ammunition (the bridge and protocol do not deliver them).
- Click rules: Shift+left (whole group; here Shift deselects the type), Alt and Shift+Alt (half or healthy units), Ctrl collects, right click deselects, middle click moves the camera there, space opens the value sheet.
- Values of the single selection: costs, regeneration, shield, resources, build rate, reload, jump charges, ammunition, experience.
- Tooltip at the mouse pointer over units, wrecks and buttons, build preview with costs, terraform and drawing tooltips including the drawing tools.
- Settings.
- More than 10 types or 7 queue entries are not shown.
