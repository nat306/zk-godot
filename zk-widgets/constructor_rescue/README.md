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
- A manual order wins at once, and the constructor does not evade for a few seconds afterwards. Every further
  manual order extends this pause, also one given by a formation drag. Orders queued with Shift are appended and do
  not interrupt an evasion; a Wait order does, so that it applies to your own queue.
- The widget's wait orders are marked. One that belongs to no evasion any more is removed. If the game restarts a
  waiting constructor (after a hard landing, for example), the widget's wait is restored and your own Wait stays.
- Stunned, transported and morphing constructors are not ordered around. Only your own manual order makes the widget
  take back its orders at once, so that your order (a Wait, too) applies to your own queue. A constructor which you
  carry away while it is waiting stays where you put it down.
- When the game ends, the widget takes back its orders and gives no more.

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
- It checks about three times per second. A fast or surprising attacker can still hit a constructor. With many
  threatened constructors at once, at most two escape routes are computed per game frame; the others follow in the
  next frames.
- If there is no better place to go (cornered), the constructor keeps working.
- Escape spots are checked for passability, not for a complete path to them.
- While a threat covers the next target, the constructor waits. This also holds for attack or fight orders aimed
  at armed enemies: switch evasion off for a constructor that is meant to fight.
- The move state (hold position and so on) is ignored.
- Enemy commanders whose weapons are unknown are assumed to reach 300.
- Zero-K's retreat order has priority.
- Several players sharing one team: let at most one of them use the widget. It only knows its own evasions, so two
  copies probably remove each other's wait orders as leftovers and disturb each other. This follows from the code and
  has not been tried in a game.
- Morphing (a commander upgrade) during an evasion while you have a Wait order of your own in the queue can lose that
  Wait: the game copies the queue to the new unit by repeating the orders. The widget then leaves the Wait orders of
  that unit alone until the evasion ends, also after a restart by the game.
- The button setting of a single constructor is forgotten when the widget or the interface is reloaded.
- With a high network delay (several seconds) a manual order can cross an order of the widget; in the worst case a
  leftover move order remains in the queue (a leftover wait of the widget is removed).
- Orders which other widgets give without announcing them are only noticed when they change the front of the queue.

## Test status

Tested with the headless engine and game data on one local host (no network delay, no graphical interface), by
`tests/rescue_run.py` with `tests/zkg_rescueprobe.lua`, including stun, transport, a hard landing, commander
upgrades, manual orders to stunned, carried and upgrading constructors, the end of the game and a load run with 40
constructors and 400 enemies. A wait order arriving late is only
simulated (there is no network delay on one host). Not tested: the look of the button in the real command panel, a
multiplayer game, ships and amphibious constructors, submerged units, retreat.
