# Chat (`chat`)

## Purpose

Read chat and game messages and write to all or to the allies.

## Template

`LuaUI/Widgets/gui_chili_proconsole_test.lua`, keys from `LuaUI/Configs/zk_keys.lua`, Zero-K v1.14.10.3.

## Function

- The latest 8 lines of `state.chat` above the command menu; each fades out after 30 seconds and returns while the input is open. Colours tell the channel apart; `<name>` is a player, `[name]` a spectator.
- Enter opens the input (allies for spectators and for players with allies, otherwise all), Alt+Enter for the allies, Ctrl+Enter (or Shift+Enter) for all. In the open input Alt+Enter and Ctrl+Enter change the channel, Enter sends (`api.intents.say`), Escape closes, as does a mouse button pressed anywhere outside the input line (world, minimap, panels); that click acts as usual. While it has the focus no game key acts.
- Console lines of the engine are hidden unless the setting `console` is on.
- Foreign text is data: plain labels (no BBCode), one line each, control and direction override characters replaced. The [bridge](../../../bridge/recoil/README.md) cleans sent text again, so that it cannot become an engine command.
- The engine drops text from `//` on, so the bridge sends a zero width space (U+200B, no width in the font of Zero-K) between two adjacent slashes. This client shows received lines without it; other clients show the same text, but a URL copied there contains the invisible character. Each one takes 3 of the 127 bytes; a line with `//` that does not fit stays in the input.

## Deviation

- One small panel instead of the Chili chat and console windows: no scrollback, search, tabs, whisper input, name completion, player colours, sounds or message highlighting.
- Map markers and labels are not listed.
