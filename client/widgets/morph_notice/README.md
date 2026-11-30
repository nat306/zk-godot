# Morph notice (`morph_notice`)

## Purpose

Tell the player that an own unit finished morphing.

## Template

`unit_morph_finished.lua`, Zero-K v1.14.10.3. Only the behaviour is rebuilt.

## Function

The comparison of option and effect:

| Behaviour | Default | Original | Rebuild |
| --- | --- | --- | --- |
| Message after an own unit morphed | on | lines 10-19 `widget:UnitDestroyed`: own team and rules param `wasMorphedTo`, echoes `game_message: Morph complete: <old> -> <new>` (`common.en.json` `morph_complete`) | bridge `Chat.morphed` reports it in `snapshot.morphs`; the widget adds the same text as a game line of the chat |
| Widget off | - | no message | no message |

## Deviation

The bridge drops the line of the engine's ZK widget so it shows once (also while this widget is
off). An older client with this bridge therefore loses the morph message: it ignores the field `morphs`, and
the bridge cannot tell, as the client reports no capabilities (bridge and client are shipped together). The
rebuild writes the English text only. Spectators get no message (own view only).
