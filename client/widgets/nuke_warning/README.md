# Nuke warning (`nuke_warning`)

## Purpose

Show that a nuclear missile has been launched.

## Template

`gui_chili_nuke_warning.lua`, Zero-K v1.14.10.3. Only the behaviour is rebuilt.

## Function

- Banner "Nuclear Launch Detected" with a radiation sign while the game rules parameter `recentNukeLaunch` is set (`game.nuke_warning`), changing colour every 0.4 s; it leaves at the first change after the parameter is cleared.
- As in the original there is no information about who launched, from where, how many or when it hits; the game keeps the parameter for a random time. Own and allied launches show it too, and spectators see it.
- Settings: opacity, font size, offset from the top, huge (middle of the screen).

## Deviation

- No sound of its own (the original widget has none).
