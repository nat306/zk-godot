# Attack warning (`attack_warning`)

## Purpose

Tell the player that an own unit is under attack where the camera does not look.

## Template

`unit_attack_warning.lua`, Zero-K v1.14.10.3. Only the behaviour is rebuilt.

## Function

- An own unit takes damage (`events.damaged`) outside the view: a line "<unit> is under attack" below the economy bar, for 6 seconds.
- At most one warning per 150 game frames (5 s of game time), none in the first 150 frames, as in the original.
- F3 or a click on the line moves the camera to the place of the last warning.
- Spectators get no warning.

## Deviation

- An own line instead of a console message; F3 only knows the places of these warnings (no other "last message" places).
- The bridge reports one hit per unit and snapshot, at most 64 units.
