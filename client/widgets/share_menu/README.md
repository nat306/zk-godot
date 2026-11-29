# Share menu (`share_menu`)

## Purpose

Give allies units, metal or energy and share control with them.

## Template

`LuaUI/Widgets/gui_chili_share.lua` with `LuaRules/Gadgets/game_share_mode.lua`, Zero-K v1.14.10.3.

## Function

- Tab or the cross opens and closes it; only in a running match and not for spectators.
- One row per ally with something to do (`actions` of the bridge message `players`): units (the selection), metal, energy, invite or accept (squad), remove from the squad, leave.
- Metal and energy: 100, with Ctrl 20, Shift 500, Alt everything.
- Units, everything with Alt and all squad actions need a second press after 0.35 s and within 4 s; the button turns into a red check mark. Right click, leaving it or closing the menu disarms it.
- The bridge checks every action again and writes the notes to the allies chat as Zero-K does.

## Deviation

- Tab toggles; Zero-K shows the menu while the key is held. Escape stays with the menu widget.
- No lobby parts: report, battle kick poll, clan merge. No metal and energy bars of allies.
