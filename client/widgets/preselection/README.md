# Pre-selection (`preselection`)

## Purpose

Show before the click which units it takes.

## Template

`api_preselection.lua`, Zero-K v1.14.10.3. Only the behaviour is rebuilt.

## Function

- The unit under the pointer gets a closed ring (own units light, others reddish).
- While the selection box is drawn, the own units a release would select get the ring: the same box rules, modifier keys and rank filter as the release itself. A short drag from a unit still counts as a click on it and marks only it.
- Nothing is marked during a command target or building placement, a drag gesture, camera panning, over the interface or after the game.

## Deviation

- A ring instead of the engine's unit outline.
- No pre-selection on the minimap.
- A held right button does not suppress the ring.
