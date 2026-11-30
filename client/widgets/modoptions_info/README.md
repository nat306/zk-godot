# Changed game options

Before the match, lists the game options that differ from their defaults, like the Zero-K widget `gui_custommodoptions_info.lua`; a click on a name shows its value. With `option_notes`, a second window shows the notes. No window in missions and campaign battles, with `hidemodoptionswindow`, or if only chat muting and game speed limits differ. The data comes from `hello.modoptions`.

The original has no settings; its fixed rules (lines of `gui_custommodoptions_info.lua`):

| Rule | Original | Effect here |
| --- | --- | --- |
| widget on | by default (l. 12) | on by default |
| mute and game speed limits alone | open no window (l. 20-25, 76-78) | same |
| `hidemodoptionswindow` | no window (l. 27-29, 79-81) | same |
| mission, campaign battle, after frame 1800 | no window (l. 35-50) | same, sent by the bridge in `hello` |
| compared options | bool, number, string, list against `def` (l. 54-75) | same |
| automatic handicap | extra entry from `econ_mult_auto_value` (l. 89-95) | same |
| game start | window closes (`GameStart`, l. 187) | window only before the match |
