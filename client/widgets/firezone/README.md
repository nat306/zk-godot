# Newton firezone (`firezone`)

## Purpose

Give Newtons an area into which they throw units, and see zones and predicted landings.

## Template

`LuaUI/Widgets/cmd_newton_firezone.lua` (Zero-K v1.14.10.3). The widget in the engine aims, fires and predicts; only its operation and drawing are rebuilt.

## Function

- With Newtons selected two tiles show at the top right: drag a firezone rectangle (`setfirezone`; Shift keeps it armed) and remove the firezone of the selected Newtons (`cancelfirezone`).
- Zones come from `game.firezones`: rectangles in the colour of the group and a triangle at each of its Newtons, shown while Newtons are selected (setting `always_draw`: always).
- Predicted landing places show as nine red rings (radius up to 100 elmos).

## Deviation

- A click without dragging gives no zone (the Zero-K widget ignores single points and units as well).
- The rectangle preview is red, not green; the engine limits it to the Newton range and the 16 elmo grid when the zone is set.
- The other options of "Falling Units" (prediction, jump, drop) stay at the Zero-K defaults of the engine widget.
- No hotkeys (Zero-K binds none by default).
