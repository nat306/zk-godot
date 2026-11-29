# Build ETA (`build_eta`)

## Purpose

Show how long a construction or the next stockpiled missile still takes.

## Template

`gui_build_eta.lua`, Zero-K v1.14.10.3. Only the behaviour is rebuilt.

## Function

- A chip over every unit under construction of the own alliance (spectators: of everyone): clock and `m:ss`. Green while it grows, red while it is reclaimed (time until it is gone), yellow `?` while unknown.
- Stockpiling units (missile silo of the nuke, tactical missile submarine, carrier) show the same with a missile symbol while a missile is wanted.
- The time follows from the progress seen, sampled every 6 game frames and smoothed as in the original; standing still for more than 2 seconds starts over. Nothing is sampled while paused.
- Hidden when the camera is 1500 elmos or more above the ground.

## Deviation

- A symbol instead of the word "ETA".
- No options (show only with Shift, show for icons, font size, height limit).
- The game's rules parameter `no_eta_display` is not honoured.
