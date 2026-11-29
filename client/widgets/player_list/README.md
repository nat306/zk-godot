# Player list (`player_list`)

## Purpose

Who plays on which side, how their connection is, and a quick way to hand units to an ally.

## Template

`LuaUI/Widgets/gui_chili_crudeplayerlist.lua`, Zero-K v1.14.10.3.

## Function

- One row per player that is not a spectator and one per team without such a player (AI, or gone), from the bridge message `players`; own side first.
- Ally team number (own side blue, others red), team colour as in the world, name, state (dead, waiting, lag, afk), two dots for ping and CPU load (values in the tooltip).
- Allies that can receive units have a button; it gives the whole selection and needs a second press after 0.35 s and within 4 s. Right click, leaving the button or another selection size disarms it.
- The head button folds the list (setting `folded`).

## Deviation

- No country flags, clan, faction or rank icons, no metal and energy bars of allies.
- At the right edge instead of bottom aligned; more than 10 rows scroll.
