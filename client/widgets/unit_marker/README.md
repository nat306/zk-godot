# Unit marker (`unit_marker`)

## Purpose

Mark chosen enemy unit types on the map when they are spotted.

## Template

`unit_marker.lua` and `configs/unit_marker.lua`, Zero-K v1.14.10.3. Only the behaviour is rebuilt.

## Function

A map marker, for this player only, when a selected enemy unit type comes into line of sight. A tile in the second row at the top right opens the options. Setting `marked` holds the selected unit types.

| Option | Default | Original (line of `unit_marker.lua`) | Rebuild |
| --- | --- | --- | --- |
| `<unit>_mark` per listed unit | off | line 211 `value = false`; 213 `OnChange` sets `activeDefID` | tile of the unit toggles it in `marked` |
| Enable All / Disable All | - | lines 90, 115: all listed units on / off | buttons "All on" / "All off" |
| Enable / Disable <category> | - | lines 144, 171: categories of `GetUnitCategory` (53) on / off | "on" / "off" beside the category |
| Marker text | - | lines 258, 271: human name; factories and Athena add ` (owner)` (`unnamed` AI, `nobody`); unfinished adds ` (NN% at m:ss)` | same |
| First sighting / seen again | - | lines 242, 279-298: point; replaced only if text or place changed (after 15 frames, line 26) | same, replaced at once |
| Unit destroyed | - | lines 305-309 `UnitDestroyed` erases the marker | message `unit_removed` with reason `destroyed` erases it |
| Spectator, allied unit | - | line 243: ignored | ignored |
| `mark_each_appearance` | - | set in the config, never read | not present |

## Deviation

In the original "Disable All" and "Disable <category>" remove the call-in, so no unit is marked any
more until something is enabled again; here only the named units stop. The marker is a label in the 3D view only:
no minimap point, no sound, and the engine's "clear map marks" key does not remove it. Line of sight is read from
the snapshots, so a sighting shorter than one snapshot can be missed. Units already in sight when an option is
switched on are marked when they are seen again, as in the original. Categories are a table computed from the ZK
unit definitions; generated PlanetWars structures (`pw_*`, `generic_*`) belong to Planetwars.
