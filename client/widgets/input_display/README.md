# Input display

Shows the pressed key combination and mouse button, like the Zero-K widget `gui_chili_display_keys.lua` ("Display Keys 2"). Off by default: settings `Settings/HUD Panels/Extras/Display Keys` (`enable`, `keyReleaseTimeout` 0.6 s, `mouseReleaseTimeout` 0.3 s). Space counts as the Zero-K "meta" modifier. Input arrives through `api.input_seen`.

Difference to the original: the displays are kept inside small windows, and the mouse display never covers the key display.

| Option | Default | Effect in the original (line) | Effect here |
| --- | --- | --- | --- |
| `enable` | off | turns the call-ins and windows on or off (l. 34-39, 411-417) | windows visible only when on |
| `keyReleaseTimeout` | 0.6 s (0 to 2) | time the combination stays after a key release (l. 40-44, 367) | same |
| `mouseReleaseTimeout` | 0.3 s (0 to 2) | time the button stays after a release (l. 45-49, 292) | same |
