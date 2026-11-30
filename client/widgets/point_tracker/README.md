# Point Tracker (`point_tracker`)

## Purpose

Find the map points which allies placed.

## Template

`LuaUI/Widgets/gui_point_tracker.lua`, Zero-K v1.14.10.3.

## Function

Marks map points placed by allies (spectators with full view: by anyone): on screen a box with a cross, off screen an arrow with the label (16 bytes) at the screen edge, on the minimap a small box. Marks fade out within 15 s, at most 50 at a time. The bridge filters the points (`events.points`); points labelled `Start <team>` are ignored.

The original has no options; its fixed values (lines of `gui_point_tracker.lua`):

| Value | Original | Effect here |
| --- | --- | --- |
| widget on | by default (l. 12) | on by default |
| lifetime | 15 s, fading (l. 23) | same |
| box and cross on screen | half side 32, lines 24 to 40 (l. 24-26) | same |
| arrow and label off screen | 16, font 16, label 16 bytes (l. 27, 30, 31) | same |
| minimap | half side 8, lines 6 to 10 (l. 33-35) | same |
| limit | 50 points (l. 67, 266) | same, in bridge and widget |
| filter | only `point`, allied sender or spectator with full view, not `Start <team>` (l. 270-276) | filtered by the bridge |

## Deviation

- A place behind the camera gets its arrow in the true direction.
