# Phase plan: usable Godot client for Zero-K

Status 2026-11-26. Status: accepted (user, 2026-11-26, ZKG-3; milestones ZKG-36 to ZKG-43, first platform Mac). Basis: project brief section 7 and the state of the tickets up to ZKG-35.

## Definition of "done" (proposal)

A normal Zero-K match (1v1 and team game) can be played completely in the Godot window via the existing lobby, against and with standard clients, without desync, on macOS and Windows, with all units, effects and sound, installable without manual work. Recoil remains responsible for simulation and network. Full parity with all Zero-K widgets is not part of it.

## Stages

| No. | Stage | Content | Acceptance (gate) | Size | User share |
| --- | --- | --- | --- | --- | --- |
| 0 | Feasibility (done on Linux) | Bridge, move command, real engine 2026.07.04 | Unit visible and controllable; Windows open | – | Windows test |
| 1 | Graphics sample (running) | Red Comet, 26 models; fine-tuning, check, push, installer, Mac | Visibly better than Zero-K on the Mac at a usable frame rate (A/B images, FPS, RAM) | S–M | Run the installer, approve test runs, judge |
| 2 | Lobby proof (biggest risk) | Start via Chobby, Godot window opens, Recoil without its own graphics (headless), check on the Mac, match against a standard client | Two clients play a match without desync, one of them with Godot | M–L | Second computer/fellow player, clarification with the community (room option against local widgets) |
| 3 | Playable (alpha) | All commands, build menu, queues, selection, groups, keys, minimap, resources, sight/radar, health bars, simple shots/explosions, chat | One 1v1 with shield bots and cloak bots played completely in Godot | XL | Play tests |
| 4 | Full content | All units and factories, movements from the game, weapon effects, wrecks, terrain deformation, water, sound, any maps automatically | Every unit and common maps displayed correctly (checklist) | XL | Samples, style decisions |
| 5 | Performance | Measure large matches, compress data transfer, detail levels, graphics settings | Large team game smooth on fixed target hardware | L | Define target hardware, deliver replays |
| 6 | Comfort | Spectating, replays, settings, team functions (markers), most important comfort functions from Zero-K widgets | Testers from the community get along without the Zero-K window | L–XL | Win beta testers |
| 7 | Windows and packages | Windows acceptance, packages for both systems, updates, error reports | A stranger installs and plays without help | M–L | Windows computer |
| 8 | Publication | License check, clean up the Git history or new repo, docs | User's consent to publication | M | Decision |

Stage 7 runs partly earlier: Windows smoke test at the latest in stage 2.

## Order and abort points

- Stage 2 comes before further large graphics work: if the lobby route fails (headless, desync, server rules), architecture and plan change.
- Further models (stage 4) can run in parallel.

## Effort

The project brief estimates for an experienced person: beta on one platform 53–101 working days, with a second platform 63–120; complete widget and effect replacement 6–12 months or more. The pace of the AI team has not been measured for stage 2 and later; after each stage the estimate is redone. Bottlenecks: real hardware (Mac 8 GiB, Linux host without graphics card), play tests with people, unresolved engine and server questions.

## Open decisions

1. Does the definition of "done" fit?
2. Target hardware and first platform (proposal: Mac first).
3. Computer for the two-client test and Windows.
