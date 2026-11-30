# sudden_death

Purpose: show the shrinking sudden death area.

Template: Zero-K v1.14.10.3 `gui_sudden_death.lua` (rules params of `game_sudden_death.lua`).

Function: from 1800 frames before the start a ring of radius 120 around the centre and a second one that grows with
the lead-in and in its last 3 % moves out to the start distance; from the start the border of the safe area. The
minimap shows the border whenever the game reports a radius, also after the game. After the game the world rings fade
over 0.75 seconds and disappear. Without sudden death nothing is drawn.

| Option | Default | Original (line) | Here |
| --- | --- | --- | --- |
| `color` | `#ff3333cc` | `gui_sudden_death.lua:15-34` "Sudden death color" {1, 0.2, 0.2, 0.8} | border, minimap (opaque, 78-105), share of the inner rings |
| `mid_color` | `#33ff3399` | same, "Middle ring color" {0.2, 1, 0.2, 0.6} | inner rings, mixed towards `color` with the progress (107-180) |
| `thickness` | 7, 1 to 10 | same, "Line thickness"; thinner above 200 elmos camera height (62-68) | border full width, inner rings 0.6 times |

Deviation: values arrive with the snapshots (`snapshot.sudden_death`); circles have at most 256 segments.
