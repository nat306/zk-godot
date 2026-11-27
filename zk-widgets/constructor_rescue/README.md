# Constructor Rescue

A LuaUI widget for the normal Zero-K client. Your constructors work through their command queue; when an armed
enemy gets close they step aside, wait at a safe distance and then carry on exactly where they were.

## Installation

1. Copy `unit_constructor_rescue.lua` into `Zero-K/LuaUI/Widgets/` (create the `Widgets` folder if it does not
   exist).
2. Allow local widgets: in the settings menu turn on `Misc / Show Advanced Settings`, open
   `Misc / Local Widget Config` and tick "Enable local widgets" (it may already be ticked). Then reload the
   interface (`/luaui reload`) or start a new game.
3. "Constructor Rescue" appears in the widget list (F11) and is enabled.

The host of a game can switch local widgets off (mod option `disable_local_widgets`); the widget then does not
run in that game.

If you have the game's "Dynamic Avoidance" widget enabled, switch it off. Both widgets would move constructors.

## Use

Every mobile constructor has a button **Evade enemies: on/off**. It is on by default; commanders are off until you
switch them on. With several constructors selected, one click switches them all (all on, unless all are already on).

What happens when an enemy approaches:

- The widget puts a move order and a wait order in front of the queue. Your own orders are not removed, skipped
  or reordered. A started construction is continued afterwards.
- The constructor keeps waiting while the enemy threatens its current position, the place it left or the target of
  its next order, so it does not walk back and forth.
- A constructor that was idle returns to where it stood.
- A manual order wins at once, and the constructor does not evade for a few seconds afterwards. Orders queued with
  Shift are appended and do not interrupt an evasion.

What counts as a threat: visible, finished, armed enemies whose weapons can hit the constructor, within weapon
range plus a reserve (larger for faster enemies). Unidentified radar dots count only while they move and are close.
Turrets and other stationary defences do not trigger an evasion by default, but the escape route avoids them.

## Options

Settings menu, `Unit Behaviour / Constructor Rescue`:

| Option | Default |
| --- | --- |
| Constructors evade by default | on |
| Commanders evade by default | off |
| Safety reserve beyond weapon range (elmos) | 100 |
| Extra reserve: seconds of enemy movement | 2 |
| Extra distance before work resumes (elmos) | 150 |
| Quiet time before work resumes (seconds) | 3 |
| No evasion after a manual order (seconds) | 5 |
| Also evade stationary defences | off |
| Evade unidentified moving radar dots | on |
| Radar dot danger distance (elmos) | 400 |

## Limits

- It reacts to what you can see. Enemies that are cloaked, out of sight and off radar, long range fire from
  outside the checked distance (weapon ranges are capped at 1500) and shots already in the air are not noticed.
  The widget does not look at projectiles.
- It checks about three times per second. A fast or surprising attacker can still hit a constructor.
- If there is no better place to go (cornered), the constructor keeps working.
- Escape spots are checked for passability, not for a complete path to them.
- While a threat covers the next target, the constructor waits. This also holds for attack or fight orders aimed
  at armed enemies: switch evasion off for a constructor that is meant to fight.
- The move state (hold position and so on) is ignored.
- Enemy commanders whose weapons are unknown are assumed to reach 300.
- Zero-K's retreat order has priority; stunned, transported and morphing units are not ordered around.
- The button setting of a single constructor is forgotten when the widget or the interface is reloaded.
- With a high network delay (several seconds) a manual order can cross an order of the widget; in the worst case a
  leftover wait or move order remains in the queue and has to be removed by hand.

## Test status

Tested with the headless engine and game data on one local host (no network delay, no graphical interface), by
`tests/rescue_run.py` with `tests/zkg_rescueprobe.lua`. Not tested: the look of the button in the real command
panel, a multiplayer game, ships and amphibious constructors, submerged units, retreat, stun, transport and morph.
