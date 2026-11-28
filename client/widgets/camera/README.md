# Camera (`camera`)

## Purpose

Show the battle with the own team at the bottom of the screen and the front pointing up, at any angle.

## Template

`gui_team_south.lua`, a community widget supplied by the user (not part of Zero-K, its licence is open), used with Zero-K v1.14.10.3. Only the behaviour is rebuilt; no code or comments are taken over and the file is not in this repository.

## Function

- Once per match the camera turns before the start, as soon as the bridge reports start data (`hello.ally_starts`). If that never worked, it tries once more when the match starts, then also with the engine start boxes. A match first seen running, spectators and replays are never turned.
- Axis (`axis.gd`): from the recommended start point of the own alliance to that of the only opponent, otherwise to the map centre. In Zero-K a player normally cannot read the start of an opponent (team-private rules param), so the target is then the map centre, as in the template. Facing start strips on opposite halves of the map: both ends on the middle of the own strip. Within 10 degrees of a map axis the heading snaps to it.
- The camera (`api.intents.align_camera`) looks ahead, so the own start appears about half way between the centre and the lower edge, never farther ahead than 66 % of the front. It keeps the distance; zoomed far out, where the camera limits keep the view near the map centre, it zooms out as far as needed to keep the own start on the screen.
- After a turn the camera does not jump to the first own unit when the match starts.
- Tile left of the pause tile (players only): left click turns again (also with engine start boxes), right click switches the automatic turn (setting `flip_on_start`, default on; a dot on the tile shows it is on).
- The minimap stays north up.

## Deviation

- A tile instead of the entries of the Zero-K options menu; no key (the template has none).
- No waiting time before the turn: nothing else moves the camera before the start in this client.
- A new connection counts as a new session; connected to a running match the camera is not turned.
