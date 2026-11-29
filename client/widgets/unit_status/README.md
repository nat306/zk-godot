# Icons above units (G6-004)

## Purpose
One row of status icons over each unit; other widgets supply the icons.

## Template
ZK v1.14.10.3 `LuaUI/Widgets/unit_icons.lua`.

## Function
- Suppliers use `api.unit_icons` (`widgets/host/api_unit_icons.gd`): `set_icon`, `set_order` (lower further left, names without last), `set_pulsing` (blink), `show_name`, `clear_unit`, `clear_name`.
- The row is centred above the health bar, faces the camera and shrinks with the distance. Setting `size` (30, 10 to 40); `when_zoomed_out` (on) keeps it while the overview icons are shown. Hidden with the interface.
- One MultiMesh per picture; changed icons rewrite only the row of their unit (freed slots are taken again), and per frame
  only units that moved are written.
- Hidden names stay in the buffers; the shader leaves them out and centres the rest, so holding or releasing Shift writes no row. At most 11 icon names can be hidden this way (further ones are always shown).

## Deviation
- No depth test: the icons are drawn over terrain and models (the template tests depth).
- The anchor follows the drawn size of the unit (above the health bar) instead of unit definition height + 26 + `health_bar_height` and the model scale.
- The template's option to switch single icon names from the settings has no counterpart; widgets hide their own names.
