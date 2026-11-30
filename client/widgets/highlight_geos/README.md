# highlight_geos

Purpose: show where geothermal plants can stand, and build one with a right click.

Template: Zero-K v1.14.10.3 `gui_highlight_geos.lua`; the overlay switch from `gui_showeco_action.lua`, the
constructor rule from `api_shared_functions.lua`.

Function: yellow pillars (20 px, 1000 elmos, fading upwards, hidden by terrain) and yellow minimap crosses while a
geothermal plant is placed, while the economy overlay is on or before the first frame. F4 toggles the overlay. With
the overlay on, constructors only selected and at least one of them able to build the plant, a right click within
24 elmos of a free spot builds it.

| Option | Default | Original (line) | Here |
| --- | --- | --- | --- |
| `start_with_showeco` | off | `gui_showeco_action.lua` options: off | on: the overlay starts on |

Deviation: the overlay only switches this widget (Godot has no grid or metal overlay), and the engine's metal map
view does not exist. Spot positions come from the bridge (`mex_spots.geos`). Whether a spot is free follows from the
known buildings, not from the engine's build test. The original returns the build command for every selection of
constructors only, also one without a builder of the plant (for example only jumpscouts, which count as
constructors); what the engine then does is unverified. Here such a right click moves.
