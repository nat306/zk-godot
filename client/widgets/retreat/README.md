# Retreat zones (`retreat`)

## Purpose

Place and remove retreat zones, see them on the ground and choose what is shown.

## Template

`LuaUI/Widgets/gui_havens.lua` (Zero-K v1.14.10.3), with the button of `LuaUI/Configs/border_menu_commands.lua` and the rules of `LuaRules/Gadgets/cmd_retreat.lua`. Only the behaviour is rebuilt.

## Function

- Tile left of the camera tile (players only, before and during the match): left click starts choosing a place (widget command `sethaven`, sent as `cmd`), a second click ends it. A click on the map or minimap places a zone; a click inside a zone removes it (the gadget decides). With Shift the choice stays active.
- The zones come from `game.havens` (own alliance; spectators all teams). Each zone is a white and a coloured ring of the zone radius (160 elmos) with a pulsing cross; player names are off by default.
- Right click on the tile opens the options (only one card at the top is open, so it closes the order options): retreat off for the selected units (ZK `cancelretreat`), show zones of allies (setting `zones`, default `own`; spectators always see all), player names (`names`), colour of the own zones: team colour (`own_colour` off) or a swatch (`colour`, default red).

## Deviation

- Placing needs a selection whose catalog offers the command; the Zero-K button also places without one.
- No hotkey (Zero-K binds none by default). The right-click options replace the entries of the Zero-K options menu; the variants "by line of sight" of "whose zones are shown" are missing, and the colour is chosen from four swatches instead of a colour picker.
- The symbol is a cross drawn by the widget, not the Zero-K image; it pulses in real time, also during a pause.
