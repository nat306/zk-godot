# unit_highlight

## Purpose

Makes the unit under the pointer glow in the colour of its side, also units of allies and enemies.

## Template

`LuaUI/Widgets/gui_highlight_unit_gl4.lua` (enabled by default), shader of `gfx_highlight_api_gl4.lua`, colours of `LuaUI/Configs/TeamColorConfig.lua`.

## Function

| Option | Default | Original | Here |
| --- | --- | --- | --- |
| `highlightStrength` / `strength` | 0.35 | edge alpha, 0 switches off | same |
| `highlightSat` / `saturation` | 0.5 | `c * sat + (1 - sat)` | same |
| `selfHoverSameAsAllies` / `self_as_ally` | off | own units in the ally colour if on | same; spectators see both as allies |
| colours | | own (50,250,50), ally (50,110,255), enemy (255,65,65) | same |
| shape | | plain alpha 0, edge exponent 1.2, fade 0.05 s | same |
| when | | unit under the pointer; not over the interface, outside the window or with the interface hidden | same |

## Deviation

- Only the default team colour mode.
- Hit area is that of a click in this client (`view/world_view.gd` `pick`).
