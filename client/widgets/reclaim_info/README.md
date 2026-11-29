# reclaim_info

## Purpose

While an area reclaim circle is dragged, shows how much metal and energy lies inside it.

## Template

`LuaUI/Widgets/gui_reclaiminfo.lua` (enabled by default, no options).

## Function

| Item | Original | Here |
| --- | --- | --- |
| shown | command Reclaim active and left button held, after a drag threshold (`WG.CircleDragThreshold`, 25 px by default) | the circle of the running `reclaim` gesture (`input/controls.gd`, same 25 px) |
| circle | centre: ground at the press, radius: ground distance to the pointer | the same circle that is drawn and sent as command |
| sum | features strictly closer than the radius, metal and energy of `GetFeatureResources`, each total rounded down | same, from `snapshot.features.res` (visible features only) |
| text | `    M:<n>` white, ` E:<n>` yellow (255,255,128), font size view width / 87 | same |
| place | at the pointer; left of it at the right edge, lower at the top edge | same |

The totals are added up only when the circle or the features change.

## Deviation

- No right button area reclaim: the client has no such gesture.
- The circle cannot be dragged on the minimap.
- The extra line over a single unit (metal gained by reclaiming it) is missing: the client does not know the reclaim efficiency of the game.
