# Ignore players (`ignore`)

## Purpose

Hide the chat of chosen players.

## Template

`ignore.lua` and the ignore list of `cawidgets.lua`, Zero-K v1.14.10.3. Only the behaviour is rebuilt.

## Function

A tile in the second row at the top right
lists the other players; a click ignores a player or stops ignoring. Setting `names` keeps the list.

| Behaviour | Default | Original | Rebuild |
| --- | --- | --- | --- |
| Ignored names at start | none | `ignore.lua` lines 22-27 `SetConfigData` calls `widgetHandler:Ignore` per saved name; `cawidgets.lua` lines 526-536 add the server's list | `names` empty; the server's list is applied by the engine before the bridge sees chat |
| Add or remove a name | - | no command or menu in this version of the file | tiles of the card |
| Chat of an ignored player | shown | `cawidgets.lua` line 1588 drops it before `AddConsoleLine` | dropped on arrival (`world_state`) |
| Host line `<name> ...` | shown | line 1621: dropped for ignored names | dropped |
| Widget off | - | names stay ignored by the widget handler | all lines show again |

## Deviation

Lines already shown stay. Sent whispers carry no sender name and show. Names of at most 64
characters.
