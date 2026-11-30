# missile_impacts

Purpose: show where allied missiles will hit and how far the blast reaches.

Template: Zero-K v1.14.10.3 `gui_missile_impacts.lua` with `tracked_missiles.lua`.

Function: per tracked missile a circle with the effect radius and a second circle shrinking towards the impact; both
fade in over 8 frames, the outer one fades out over the last 12. Homing missiles follow their target while the engine
reports it. Hidden with the interface.

| Option | Default | Original (line) | Here |
| --- | --- | --- | --- |
| `alpha` | 0.6, 0 to 1 | `gui_missile_impacts.lua:17-50` "Line opacity" | opacity of both circles |
| `thickness` | 3, 1 to 10 | same block; thinner above 1000 elmos camera height (104-110) | width in pixels, same factor |
| `color_nuke` | `#ff2626e6` | "Allied Nuclear Missile target color"; only red, green, blue are used (112-149) | same |
| `color_tacnuke` | `#ff2626e6` | "Allied Tactical Nuke (Silo) target color"; only red, green, blue are used (112-149) | same |
| `color_emp` | `#2659ffe6` | "Allied EMP Missile target color"; only red, green, blue are used (112-149) | same |
| `color_napalm` | `#e6801acc` | "Allied Inferno Missile target color"; only red, green, blue are used (112-149) | same |
| `color_seismic` | `#1ae633cc` | "Allied Seismic Missile target color"; only red, green, blue are used (112-149) | same |
| `color_slow` | `#e61ae6cc` | "Allied Zeno Missile target color"; only red, green, blue are used (112-149) | same |
| `color_disarm` | `#e6e6e6cc` | "Allied Disarm Missile (Reef) target color"; only red, green, blue are used (112-149) | same |
| `color_scylla` | `#ff2626e6` | "Allied Tactical Nuke (Scylla) target color"; only red, green, blue are used (112-149) | same |

Deviation: positions and frames arrive with the snapshots (about 10 per second), so fades step with them. Circles have
at most 256 segments. The weapon radius and the missiles come from the bridge (`snapshot.missiles`).
