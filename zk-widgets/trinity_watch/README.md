# Trinity Watch

A LuaUI widget for the normal Zero-K client. It warns you when the silo of an enemy Trinity (strategic nuke)
**opens**, which happens when a missile is ready. The game's own "Nuke fired" notice only comes with the launch.
Use the time to bring your Athena over the silo. The widget gives no orders to any unit.

## What you get

For every opening of an enemy Trinity in your line of sight:

- a console line: `Trinity Watch: an enemy Trinity is opening! (map x, z)`, or `... is open! ...` if the silo
  already stood open when you saw it;
- a sound (`sounds/reply/alarm.wav` of the game);
- a map mark at the silo with the text `trinity opening`. **Only you see it**: it is created as a local mark and is
  not sent to other players, team mates included.

## Installation

1. Copy `unit_trinity_watch.lua` into `Zero-K/LuaUI/Widgets/` (create the `Widgets` folder if it does not exist).
   Copy only this file: the files in `tests/` are not for a game installation.
2. Allow local widgets: in the settings menu turn on `Misc / Show Advanced Settings`, open
   `Misc / Local Widget Config` and tick "Enable local widgets" (it may already be ticked). Then reload the
   interface (`/luaui reload`) or start a new game.
3. "Trinity Watch" appears in the widget list (F11) and is enabled.

The host of a game can switch local widgets off (mod option `disable_local_widgets`); the widget then does not
run in that game.

## How it detects the opening

The stockpile of an enemy cannot be read. The game script of the silo moves the two doors and raises the missile
tower as soon as a missile is ready. The widget reads the position of these pieces every 5 game frames and warns when they move away from the closed position.

In the headless engine the first movement is in the same frame as the finished missile (measured with an own silo),
the warning follows 6 to 10 frames later (at most a third of a second at normal speed). Even when the enemy's attack
order is already waiting, the launch comes only when the silo is open: **110 to 113 frames (about 3.7 s) after the
warning** (two runs). That is the shortest time you have; it is longer when the enemy waits before firing.

## Only what you can see

The widget looks only at silos in your **line of sight**. A silo which is only on radar, in the fog or remembered
as a building is never examined. This check matters: the engine also answers piece queries for a known silo which
is only on radar, so without the check a widget would see more than the player.

For spectators (also with full view, and in replays) the widget does nothing.

## Limits

- **No sight, no warning.** Keep a unit or scout looking at the silo. Radar is not enough.
- The warning time is short if the enemy fires at once: too short for an Athena which is not already nearby.
- A silo which opens out of sight is announced ("is open") when you see it, however long it has been open.
- A silo you have been warned about stays silent while it remains open, also after leaving your sight for up to
  30 seconds. After a longer absence you are told again, even if it is still the same missile. If it launched and
  opened again within less than 30 unseen seconds, there is no new warning.
- Every new opening is announced: with several stored missiles after each launch, and also when the silo closes and
  reopens without a launch (as after an attack order which was withdrawn).
- If you first see a silo in the half second between a launch and the closing, it is reported as open.
- It depends on the piece names and movements of the current game script (`scripts/staticnuke.lua`). A game update
  which changes the model or the script can silence it.
- Only the Trinity (`staticnuke`). Tactical missile silos are not covered.
- Map marks stay until you erase them.

## Test status

Real engine, headless, original game, map Red Comet, cheats (free and therefore instant stockpile, orders to the
opponent). See `tests/README.md`.

| Run | Checks | Failed |
| --- | ---: | ---: |
| Opening, shortest warning time, already open, closing, second opening, leaving sight, radar only, spectator | 16 | 0 |
| Two engines over localhost: the team mate receives a public control line, but no mark | 2 | 0 |
| Negative control: no line of sight check and no building check (radar only) | 2 | 2 |
| Negative control: spectators not excluded | 1 | 1 |
| Negative control: closing not told apart from open | 2 | 1 |
| Negative control: warning not remembered | 8 | 3 |
| Negative control: wrong sign of the model offset | 10 | 1 |

Removing only the line of sight check leaves the radar test green: the following building check also gets no
answer without sight. Zero-K itself turns every mark of a widget into a local one, so the network test cannot fail
by changing the widget's argument.

Not tested: a real match, a stockpile built with a real economy over its normal time, the graphical client (mark
and sound have not been seen or heard), game lag, a silo hidden by an area cloak.
