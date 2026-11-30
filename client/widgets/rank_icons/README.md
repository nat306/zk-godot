# Rank icons (G6-005)

## Purpose
Shows how experienced a unit is.

## Template
ZK v1.14.10.3 `LuaUI/Widgets/unit_rank_icons.lua`.

## Function
- Rank = whole experience, at most 10 (computed by the bridge, unit field `rank`). Ranks 1 to 3 `rank1` to `rank3`, 4 to 6 `star`, 7 to 9 `goldstar`, 10 `goldeverything`; first in the row. No icon below rank 1.
- Pictures from the foreign assets (`icons.ranks`), else own drawings (`shared/badge_pictures.gd`).

## Deviation
- Own and allied units only (spectators: the units the client shows as own or allied). The template asks for every unit in view, but the engine gives experience only for allied units.
