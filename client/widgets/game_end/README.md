# game_end

## Purpose

Show the result of the match.

## Template

`LuaUI/Widgets/gui_chili_endgamewindow.lua` (Zero-K v1.14.10.3).

## Function

Inventory (in the team's archive, not in the repo): `docs/inventur/gruppe-5-wirtschaft-info-minimap.md`, section «Nachtrag ZKG-77 m12» (supplement ZKG-77 m12), lines «Chili EndGame Window», «EndGame Stats» and «Chili Inactivity Win».

In phase `over` the screen darkens and a card names victory, defeat, draw or end of game with a symbol; it fades in within a good half second. Outside the button the mouse passes through and the camera stays usable. The button with the door (tooltip "Quit") quits the Godot client without confirmation (`api.intents.quit`; source "Exit to Lobby", lines 498 to 512). The screen lies above the rest of the interface with `z_index` 1. Rights: `zustand`, `absichten`. No keys, no settings.

## Deviation

Compared with the template, these are missing:

- Return to the lobby (here the button quits the client).
- Awards, statistics history (`gui_chili_endgraph.lua`) and APM.
- Victory by inactivity (`gui_chili_inactivity_win.lua`).
