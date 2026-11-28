# Order options (`behaviour`)

## Purpose

Switch the two order rules of the client that Zero-K offers under "Unit Behaviour".

## Template

`LuaUI/Widgets/cmd_doubleclick_attackmove.lua` and `LuaUI/Widgets/cmd_guard_remove.lua` (Zero-K v1.14.10.3). Only the behaviour is rebuilt.

## Function

- Tile left of the retreat tile (players only): opens a card with one switch per option (opening it closes the retreat options, and the other way round); the values are stored with the settings of the core input (section `formation`).
- `double_click_fight`, off by default as in Zero-K: a second movement order within the engine's double click time (setting `DoubleClickTime`, reported by the bridge as `hello.double_click_ms`; 200 ms if unset or not reported) and less than about 7 elmos of the one before becomes an attack move (`fight`) of the selected units that can take it, with the same queue and front modifiers. The first order stays sent.
- `shift_removes_guard`, on by default as in Zero-K: off, the client no longer reports a Shift press to the bridge, so Zero-K "Guard Remove" does not drop guard and patrol at the next queued command.

## Deviation

- "Repair in factory queues guard" and the options of "Keep Target" belong to widgets that run in the engine; the client cannot set them (missing).
- A card of icons instead of the Zero-K options menu.
