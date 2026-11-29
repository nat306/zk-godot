# M1 A/B measurement: memory savings of the 3D window (ZKG-172)

Two memory savings of the 3D window are off by default. This is the procedure to measure on the M1 Mac (8 GB) what each one saves and what it costs in frame time. Nothing here has been run on a Mac yet.

## What is compared

| Run | Files in `~/ZKG-Spiel/daten` | Option lines expected in the Terminal |
| --- | --- | --- |
| A | neither | none |
| B | `texture-compression` | `--texture-compression=on` |
| C | `shadow-16bit` | `--shadow-16bit=on` |
| D | both | both |
| A2 | neither (repeat of A) | none |

The graphics tier is `high` in every run: the start file passes no `--graphics=`, and `high` is the default of the client (`client/view/graphics.gd`). Nothing has to be set for it. A2 shows how much two equal runs differ; a difference between A and B, C or D that is not clearly larger than the one between A and A2 means nothing.

## Prepare (once)

- Package with start file and 3D window of ZKG-172 or newer, set up as in `ANLEITUNG.md`.
- Quit other programs, above all browsers. Connect the power supply, switch off Low Power Mode.
- Keep for all runs: the same display, the same window size (do not resize or maximise differently), the same map (number 1, Red Comet), the same opponent.
- The files stay in `daten` across new packages. Remove both before run A:

  ```bash
  rm -f ~/ZKG-Spiel/daten/texture-compression ~/ZKG-Spiel/daten/shadow-16bit
  ```

## Switch between runs

Quit the game first; a file counts from the next start.

```bash
# B
touch ~/ZKG-Spiel/daten/texture-compression
# C
rm ~/ZKG-Spiel/daten/texture-compression; touch ~/ZKG-Spiel/daten/shadow-16bit
# D
touch ~/ZKG-Spiel/daten/texture-compression
# A2
rm ~/ZKG-Spiel/daten/texture-compression ~/ZKG-Spiel/daten/shadow-16bit
```

## One run

1. Double-click `zkg-spiel.command`. Check the `3D window option:` lines in the Terminal against the table.
2. Choose the same start position in every run. As soon as the game runs, pause it (tile left of the game clock).
3. Show the frame rate with Control+Shift+B.
4. **Scene 1, start view:** press Control+C (commander), do not move or zoom the camera, wait at least 70 seconds.
5. While the game still shows this view, run the command under "Frame time" in a second Terminal window and keep its output. Read the memory (see "Memory") and take a screenshot (Shift+Command+3).
6. **Scene 2, whole map:** Control+Tab, wait at least 70 seconds, run the command again, read the memory again, take a screenshot.
7. Resume and play for five minutes in a similar way each time (for example: factory first, then the same units). At minute five, run the command and read the memory once more. This scene is only roughly comparable.
8. Quit through the menu.

## Memory

The M1 has one memory for processor and graphics, so the figure that counts is that of the whole Godot process.

- Activity Monitor, tab "Memory", column "Memory" of the process `Godot`; also note "Memory Pressure" (colour) and "Swap Used" at the bottom.
- If you prefer the Terminal (second window, while the game runs):

  ```bash
  footprint $(pgrep -n Godot) | head -n 20
  ```

  The team has not tried this command on a Mac. If it fails or asks for rights, use Activity Monitor; do not use `sudo`.

Do not compare the engine process `spring-headless`: the options do not change it.

## Frame time

The 3D window writes one line per second into the log of the run, whether the display is shown or not:

```
perf: fps=<frames per second> worst_ms=<longest frame of that second> units=<number> snapshot_age_ms=<age>
```

The logs are in `~/ZKG-Spiel/daten/logs/<date-time-number>/godot.log`. The lines carry no time, so the averages are taken at the end of each scene. This prints those of the last 60 lines (about 60 seconds) of the newest run:

```bash
L=$(ls -td ~/ZKG-Spiel/daten/logs/*/ | head -n 1)
grep '^perf:' "$L/godot.log" | tail -n 60 | awk -F'[= ]' '{f+=$3; w+=$5; if ($5>m) m=$5; n++} END {if (n) printf "lines %d, fps %.1f, mean worst_ms %.1f, max worst_ms %.1f\n", n, f/n, w/n, m}'
```

The frame rate is probably capped at the refresh rate of the display (vertical sync is not switched off). If every run shows the cap, the options cost nothing visible in that scene, which does not say how much headroom is left; compare `worst_ms` then.

## What to send the team

For each run: memory and frame time output of both scenes and of minute five, memory pressure and swap, the two screenshots, the log folder (it can contain your user name and paths), and anything that looks different (blocky or wrong colours on units, wrecks or ground: texture compression; jagged, striped or flickering shadows: 16-bit shadows). The first lines of `godot.log` name the renderer; keep them.

## What is known, and what is not

- Measured only on Linux with a software renderer (see [measurements.md](measurements.md), ZKG-172): texture memory at 2560x1440 went from 1150.1 to 749.3 MB with both savings on, and frames were about 15 % slower there. The shadow atlas accounts for 128 MB of the saving. These numbers are no forecast for the M1.
- Texture compression acts only if the renderer reports S3TC or RGTC support (`client/view/texture_pack.gd`). Whether Godot reports it on this Mac is not known, and the client does not log it: if B shows no difference in memory, that is one possible reason.
- Neither option has been seen on a Mac.
