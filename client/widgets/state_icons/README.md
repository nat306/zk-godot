# State icons (G6-006)

## Purpose
Shows fire and movement state of own and allied units.

## Template
ZK v1.14.10.3 `LuaUI/Widgets/unit_state_icons.lua`.

## Function
- Fire state for units that can attack and for factories, movement state for units that move or patrol (buildings only if factories); the bridge sends `firestate` and `movestate` under these rules. Places 5 and 6 in the row.
- Setting `show_on_shift` (`showstateonshift` of the template, off): off, the icons never appear; on, they appear only while Shift is held.
- Pictures from the foreign assets (`states/...` command icons), else own drawings.

## Deviation
- States arrive with the next snapshot instead of a refresh every 30 frames.
- The armour and priority icons of the same ZK widget are not part of this widget.
- Spectators see the units the client shows as own or allied.
