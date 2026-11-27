# game_end

## Zweck

Das Ergebnis der Partie zeigen.

## Vorlage

`LuaUI/Widgets/gui_chili_endgamewindow.lua` (Zero-K v1.14.10.3).

## Funktion

Inventur (in der Ablage des Teams, nicht im Repo): `docs/inventur/gruppe-5-wirtschaft-info-minimap.md`, Abschnitt «Nachtrag ZKG-77 m12», Zeilen «Chili EndGame Window», «EndGame Stats» und «Chili Inactivity Win».

In phase `over` the screen darkens and a card names victory, defeat, draw or end of game with a symbol; it fades in within a good half second. Outside the button the mouse passes through and the camera stays usable. The button with the door (tooltip "Quit") quits the Godot client without confirmation (`api.intents.quit`; source "Exit to Lobby", lines 498 to 512). The screen lies above the rest of the interface with `z_index` 1. Rights: `zustand`, `absichten`. No keys, no settings.

## Abweichung

Es fehlen gegenüber der Vorlage:

- Return to the lobby (here the button quits the client).
- Auszeichnungen, Statistikverlauf (`gui_chili_endgraph.lua`) und APM.
- Sieg durch Untätigkeit (`gui_chili_inactivity_win.lua`).
