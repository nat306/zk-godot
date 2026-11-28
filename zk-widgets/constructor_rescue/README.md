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
- If the target of the next order is still threatened when an evasion ends, and there is a safe order, the
  threatened order is moved to the end of the queue and the safe one comes first. The same happens when the
  constructor is threatened again after three evasions during the same order. Orders in front of the safe one move
  to the end with it.
- A safe order is a later order with a position outside every threat, with no wait order of any kind before it. Only
  the target is checked, not the way there.
- One order is postponed at most twice. When it cannot be postponed (any more) after three evasions, it is carried
  out without further evasion, and a short message says so. Postponing is announced by a message, too.
- These counts start again after 60 seconds without a threat, after a manual order and after a click on the button.
- A constructor with an empty queue steps away and stays at the safe place.
- An evasion move which takes longer than 600 frames (20 seconds at normal speed) is taken back, so the queue is
  not held up by a way which cannot be finished.
- A manual order wins: the constructor does not evade for a few seconds afterwards. Every further manual order
  extends this pause. Orders queued with Shift are appended and do not interrupt a running evasion; a Wait order
  does.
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

- Under a lasting threat with no safe order, the constructor ends up working under fire.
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

Tested on one local host with the Recoil engine, the `zk:stable` game and the map Red Comet, against a passive
opponent, with the probes in [`tests/`](tests/README.md):

| Probe | Previous version | This version |
| --- | --- | --- |
| `probe_scenes.lua` (headless engine, 43 checks) | 18 fail | all pass |
| `probe_gui.lua` (graphical engine on a virtual display, 9 checks) | 1 fails | all pass |

Not tested: a real match, a multiplayer game or network delay, an evasion path which is really blocked until the
600 frame limit. The game's double wait order (used to restart a unit) is only simulated by the probe. The scenes
use the Conjurer; the button was also looked at for a second constructor type and a commander. Stun, transport,
morphing, retreat, the end of the game and load were not exercised by these probes.

The older runner `tests/rescue_run.py` with `tests/zkg_rescueprobe.lua` in the repository root was written for the
previous version, which used wait orders. It has not been adapted or run for this version.
