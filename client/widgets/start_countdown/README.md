# Start countdown (`start_countdown`)

## Purpose

Show clearly how long it takes until the match starts and what it is waiting for, without a Zero-K window.

## Template

Start text of `LuaRules/Gadgets/init_auto_ready.lua`, Zero-K v1.14.10.3.

## Function

- Visible before the match starts while the bridge reports `game.start` (`api.state.start_phase`); gone with `phase` = `running`.
- Countdown: "Game starts in" with the reported seconds, large; the last three seconds in the warning colour.
- Otherwise one line: "Pick a start position", "Waiting for players" or "Starting".
- Below it the players the game waits for; players who are not connected are marked in words and colour. Names that do not fit are counted ("+2").
- Only the reported value is shown, nothing is counted down in the client. The panel takes no clicks.

## Deviation

- Own panel in the "Glas" style instead of the outlined text of the original.
- "Pick a start position" is left out while the player's own choice is open and nobody else is listed: the hint of `start_position` already asks.
- No hint "!force": the client has no chat.
- All waiting players share one line.
