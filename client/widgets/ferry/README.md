# Ferry routes (`ferry`)

## Purpose

Place ferry routes for air transports and see them on the ground.

## Template

`LuaUI/Widgets/cmd_ferry_points.lua` (Zero-K v1.14.10.3). The widget in the engine keeps the routes and runs the transports; only its operation and drawing are rebuilt.

## Function

- Tile at the top right, shown while the selection offers `setferry` (players only): left click starts placing. A click sets the start, further clicks with Shift add waypoints, a click without Shift ends the route. While a route or a moved point waits for the next click, placing stays armed.
- Click on a start (without a route being placed) removes the route; Shift + click on a point picks it up, the next click puts it down.
- Right click while placing, Escape or a second click on the tile ends placing and discards the unfinished route.
- Routes come from `game.ferry`: a red circle of 120 elmos at the start and a line through the points.
- Move, raw move and fight orders onto a start circle assign transports or queue units; the Zero-K widget handles them.

## Deviation

- No dashed preview line to the mouse pointer.
- Placing needs a selection whose catalog offers the command; for a widget command the bridge uses the selected units.
- No hotkey (Zero-K binds none by default).
- Routes are visible to the player of the bridge only, as in Zero-K.
