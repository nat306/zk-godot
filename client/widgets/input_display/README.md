# Input display (`input_display`)

## Purpose

Show the pressed key combination and mouse button.

## Template

`LuaUI/Widgets/gui_chili_display_keys.lua` ("Display Keys 2"), Zero-K v1.14.10.3.

## Function

Off by default: settings `Settings/HUD Panels/Extras/Display Keys` (`enable`, `keyReleaseTimeout` 0.6 s, `mouseReleaseTimeout` 0.3 s). Space counts as the Zero-K "meta" modifier. Input arrives through `api.input_seen` (right `eingabe`). While a text field such as the chat input has the focus, nothing arrives, and both displays are cleared at once when it gets the focus or the window loses it.

| Option | Default | Effect in the original (line) | Effect here |
| --- | --- | --- | --- |
| `enable` | off | turns the call-ins and windows on or off (l. 34-39, 411-417) | windows visible only when on |
| `keyReleaseTimeout` | 0.6 s (0 to 2) | time the combination stays after a key release (l. 40-44, 367) | same |
| `mouseReleaseTimeout` | 0.3 s (0 to 2) | time the button stays after a release (l. 45-49, 292) | same |

## Deviation

- The displays are kept inside small windows, and the mouse display never covers the key display.
- Typed text is never shown: the client passes nothing on while a text field has the focus, and clears the displays immediately instead of after the release timeout. While the engine chat is open, key presses do not reach Lua widgets either (Recoil source, not run).
