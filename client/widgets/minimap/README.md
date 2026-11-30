## Purpose

Overview of the whole map at the top left in the "glass" style (optionally at the bottom right): see where things are, move the camera there and give commands from there.

## ZK template

`LuaUI/Widgets/gui_chili_minimap.lua`, Zero-K v1.14.10.3 (Chili Minimap), bottom right position from `LuaUI/Widgets/gui_hud_presets.lua` (`SetupMinimapRightPreset`, lines 924 to 1023); in Zero-K the engine provides drawing and mouse commands.

## Functions

- Map with north up, in the aspect ratio of the map (at most 223 x 180); map picture from `assets-extern`, without assets a quiet area.
- Units as dots in the team colour of the world, commander larger, selected units outlined in white; radar contacts as a hollow circle.
- Camera frame: the four corners of the view at the height of the focus point, cut off at the map edge.
- Left click or middle button, also dragged: camera there (at wide zoom limited towards the centre, as in the world).
- Right click (right button or two fingers) with a selection: the same rules as in the world ([right click](../../README.md#right-click): attack, guard, repair, reclaim, metal extractor, otherwise move); Shift appends. If a target selection or placement runs, it cancels it.
- With a target selection running, left click applies to the command (ground or unit); with a placement running, it places the building; Shift keeps the mode.
- Redrawn at most ten times per second and only after changes; the frame only when the camera moves. From 2000 units the interval grows (50 µs per unit: 5000 every 0.25 s, from 20000 every second); a changed selection appears at once.
- Fog as soon as the bridge delivers a sight grid (fog-of-war draft, ZKG-105): in sight unchanged, explored without sight about 45 % darker and desaturated, unknown about 65 % darker and slightly blue-grey, radar without sight pale green, own jammer pale red; a bright line at the sight border, blue at the radar border. Only the map is darkened; units, radar contacts and the camera frame lie above it. Without a grid (old bridge, no full grid yet, disconnected), the map stays unchanged.
- Button with an eye right beside the minimap, only with a grid: fog of the minimap on and off. Stored as setting `minimap.nebel`, on by default. If fog is switched off globally (Ctrl+L), the minimap shows none either and the eye is crossed out; one click then switches both on again.
- Button with two arrows beside the map at the bottom: minimap at the bottom right or top left. Stored as setting `minimap.on_right` (off by default). On the right both buttons sit left of the map, and the selection panel shrinks if it would otherwise lie below it (`api.menu.corner`).
- Brightness of the fog and "explored" (`fog.helligkeit`, `fog.erkundet`, see [client](../../README.md)) apply here too.
- Rights: `zustand`, `absichten`, `bilder` (map picture from the local game).

## Deviations

- At the top left by default as in the confirmed HUD design; Zero-K puts the minimap at the bottom right in its preset (`gui_hud_presets.lua:1489-1555`). The right position moves only the minimap, not the other panels; the size cannot be changed.
- Instead of a button bar only the fog and position buttons: views (height, passability, economy), retreat zones, ferry, markers and last message are missing, because the functions behind them are still missing.
- Sight and radar come from the engine's grid (cells of at least 64 elmos), no range circles; the new state jumps without cross-fade.
- No command lines by dragging on the minimap (in Zero-K only with `MiniMapFullProxy`), no waypoints, pings or drawings.
- Dots instead of unit symbols; metal spots only as far as they are painted in the map picture.
- With a placement running, the world does not show the preview at the minimap point, and the click always places a single building.

Other widgets mark places on the minimap through `widgets/shared/map_marks.gd` (map points of the [point tracker](../point_tracker/README.md)).
