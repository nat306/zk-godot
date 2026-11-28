# Constructor Rescue

A LuaUI widget for the normal Zero-K client. Your constructors work through their command queue; when an armed
enemy gets close to one of them, it steps aside and then carries on with its queue. The widget never gives a wait
order, and none of your orders is dropped.

## Installation

1. Copy `unit_constructor_rescue.lua` into `Zero-K/LuaUI/Widgets/` (create the `Widgets` folder if it does not
   exist). Copy only this file: the files in `tests/` are not for a game installation.
2. Allow local widgets: in the settings menu turn on `Misc / Show Advanced Settings`, open
   `Misc / Local Widget Config` and tick "Enable local widgets" (it may already be ticked). Then reload the
   interface (`/luaui reload`) or start a new game.
3. "Constructor Rescue" appears in the widget list (F11) and is enabled.

The host of a game can switch local widgets off (mod option `disable_local_widgets`); the widget then does not
run in that game.

If you have the game's "Dynamic Avoidance" widget enabled, switch it off. Both widgets would move constructors.

## Use

Every mobile constructor has a button **EVADE ON** / **EVADE OFF** among its orders. It is on by default;
commanders are off until you switch them on. With several constructors selected, one click switches them all (all
on, unless all are already on). If the game cannot draw the labelled picture, plain icons are shown instead and the
tooltip names the state.

What happens when an enemy approaches:

- Only while the constructor itself is threatened, the widget puts a move order (the evasion) in front of the
  queue. Afterwards the queue carries on by itself.
- If the target of the next order is still threatened when an evasion ends, and there is a safe order, the safe one
  is brought in front of it: the widget first inserts a copy of the safe order before the threatened one and, once
  the copy is in the queue, removes the original. The same happens when the constructor is threatened again after
  three evasions during the same order. The other orders keep their places.
- A safe order is a later order with a position outside every threat, before the first wait order of any kind and
  before the first order which never ends (Guard, Area Guard, Orbit, Patrol, attack on the ground, area attack).
  Nothing is ever moved behind such an order, and such an order is never postponed itself. Only the target is
  checked, not the way there.
- One order is postponed at most twice. When it cannot be postponed (any more) after three evasions, it is carried
  out without further evasion, and a short message says so. Postponing is announced by a message, too.
- These counts start again after 60 seconds without a threat, after a manual order and after a click on the button.
- Each constructor makes at most three evasion moves within 60 seconds, counting every new escape spot, also when an
  enemy follows it. When a fourth one would be needed, it keeps working without evading for at least 30 seconds
  (until the first of the three is 60 seconds old), and a short message says so. A click on the button clears this
  limit; a manual order does not.
- A constructor with an empty queue steps away and stays at the safe place.
- An evasion which takes longer than 600 frames (20 seconds at normal speed), including new escape spots, is taken
  back, so the queue is not held up by a way which cannot be finished.
- A manual order wins: the constructor does not evade for a few seconds afterwards. Every further manual order
  extends this pause, and an evasion which ends during the pause does not reorder the queue. Orders queued with
  Shift are appended and do not interrupt a running evasion; a Wait order does.
- A Stop or a new order which is still on its way when the widget reorders the queue is not undone: the copy is
  addressed to the command it should precede, and the game drops it when that command is gone.
- A Wait order of your own stays in the queue. The constructor still evades.
- Internal wait orders left behind by the previous version of this widget (marked with parameter 39871) are removed.
- Stunned, transported and morphing constructors are not ordered around. Your manual order makes the widget take
  back its move orders at once.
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
| No evasion after a manual order (seconds) | 5 |
| Also evade stationary defences | off |
| Evade unidentified moving radar dots | on |
| Radar dot danger distance (elmos) | 400 |

## Limits

- Under a lasting threat with no safe order, the constructor ends up working under fire. The same holds during the
  rest after three evasions within a minute.
- While an order is brought forward it is in the queue twice for a short moment. If the constructor finishes the
  copy before the widget has removed the original, or the widget is switched off or the constructor morphs exactly
  then, the original stays and is carried out a second time.
- Behind a Guard, Patrol or another order which never ends, nothing is reordered: a threatened order in front of it
  can only be carried out after the evasions.
- A normal Wait order which is already in a queue (for example one pressed while a constructor was stuck) is kept.
  Press Wait once to remove it.
- It reacts to what you can see. Enemies that are cloaked, out of sight and off radar, long range fire from
  outside the checked distance (weapon ranges are capped at 1500) and shots already in the air are not noticed.
  The widget does not look at projectiles.
- It checks about three times per second. A fast or surprising attacker can still hit a constructor. With many
  threatened constructors at once, at most two escape routes are computed per game frame; the others follow in the
  next frames.
- If there is no better place to go (cornered), the constructor keeps working.
- Escape spots are checked for passability, not for a complete path to them.
- This also holds for attack or fight orders aimed at armed enemies: switch evasion off for a constructor that is
  meant to fight.
- The move state (hold position and so on) is ignored.
- Enemy commanders whose weapons are unknown are assumed to reach 300.
- Zero-K's retreat order has priority.
- Several players sharing one team: let at most one of them use the widget. It only knows its own evasions. This has
  not been tried in a game.
- The button setting of a single constructor is forgotten when the widget or the interface is reloaded.
- With a high network delay a manual order can cross an order of the widget; a leftover move order may remain in the
  queue.
- Orders which other widgets give without announcing them are only noticed when they change the front of the queue.

## Test status

Real engine, headless unless noted, cloaked constructor (Conjurer), single local player with cheats. See
`tests/README.md` for how to run the probes.

| Run | Checks | Failed |
| --- | ---: | ---: |
| Scenes for orders which never end, postponing, patrol points, delayed orders, pause, wait and manual orders, chase | 60 | 0 |
| The same scenes with the previous version of the widget | 60 | 22 |
| Earlier behaviour scenes (evasion, goal, postponing, leftover waits, manual orders, button) | 49 | 0 |
| Button in the real command panel (graphical engine, Xvfb) | 9 | 0 |
| Negative control: orders which never end are not respected (3 scenes) | 15 | 3 |
| Negative control: no limit of evasion moves (chase) | 4 | 3 |
| Negative control: the copy is not addressed to a command tag (delayed orders) | 4 | 2 |
| Negative control: reordering during the manual pause (pause) | 2 | 1 |

Not covered by any probe:

- Stunned, transported and morphing constructors, the retreat order of Zero-K, the end of a game and the load with
  many constructors. An earlier runner in the repository root exercised some of these against a previous design; it
  was removed together with that design.
- A real match and multiplayer. A delayed order is only simulated: the probe sends the order of the player just
  before the first reordering order of the widget.
- The case in which a postponing is blocked while an order is already twice in the queue.
- Other constructor types, including commanders and flying constructors in the behaviour scenes.
