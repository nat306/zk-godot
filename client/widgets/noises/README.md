# Noises (`noises`)

## Purpose

Reply sounds of the units: selection, orders and "commander under attack".

## Template

`snd_noises.lua` and `Configs/sounds_noises.lua`, Zero-K v1.14.10.3. Only the behaviour is rebuilt; the sounds are the unchanged files of the installed game (`tools/zk_assets/sounds.py`). Without them the widget is silent.

## Function

- A changed selection plays the selection sound of its first unit.
- An order of this client plays the reply of the first selected unit; construction and factory orders play its build sound at the order volume.
- An own commander taking at least 1 damage sounds the alarm, in view or not, again after 20 x health fraction + 2 s.
- Each sound plays at most once per cooldown: selection by the engine's double click time (unless changed in the settings), orders 0.05 s.
- Settings: three volumes and two cooldowns.

## Deviation

- "First selected unit" is the one with the lowest ID.
- Every commander uses the short alarm cooldown; the original does so for starting commanders and waits 40 s for others.
- Orders that widgets give themselves in the engine do not sound; the group speed set after a formation is silent as well.
- If the engine of the player plays sound, its own widget "Noises" may sound in addition.
