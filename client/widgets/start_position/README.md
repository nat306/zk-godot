# Start position (`start_position`)

## Purpose

Choose the start position before the match starts, without a Zero-K window, if the match requires it.

## Template

`LuaUI/Widgets/minimap_startbox_new.lua`, Zero-K v1.14.10.3.

## Function

- Visible as long as the bridge reports `startbox` with `open` = true; everything disappears when the match starts.
- In the world: edge of the allowed area, rings at the recommended points, green ring with a mast at the position confirmed by the game rules (`api.world`).
- Left click on the ground (core, `input/controls.gd`) sends the position; another click chooses again. Outside the area the game changes nothing.
- The hint at the top edge asks for the choice and, after confirmation, shows the tick. Spectators see only the area.

## Deviation

- No markings on the minimap and no choice via the minimap; lines in one colour instead of filled areas per side.
- Own design of the hint; a click outside the area gets no message of its own.
