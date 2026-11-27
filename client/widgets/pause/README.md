# Pause (`pause`)

## Purpose

Pause the match without a Zero-K window and let it run on, and make the pause visible.

## Template

`LuaUI/Widgets/gui_pausescreen.lua`, key from `LuaUI/Configs/zk_keys.lua`, Zero-K v1.14.10.3.

## Function

- Tile left of the game clock (the [menu button](../menu/README.md) is on its right), visible to players in a running game: a click pauses or resumes (`api.intents.set_paused`).
- Key Pause (action `pause` in the core, `input/controls.gd`), reassignable like every action; the hint text of the tile names the binding.
- Banner in the upper third as long as the bridge reports `game` with `paused` = true, also for spectators; a click on it resumes (not for spectators).
- Only the reported state is shown, never the sent request. Commands remain possible during the pause.

## Deviation

- A calm banner without dimming, logo and fade-in of the original.
- Additionally the tile, because Mac keyboards have no Pause key.
