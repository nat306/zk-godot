# Content check before a headless start

`content_check.py` compares the game and map archive with expected checksums. A launcher runs it before it starts `spring-headless` and does not start the engine unless it passes: the engine only warns about a differing game archive and goes on loading, and the server accepts the player (finding of ZKG-156, `tests/README.md`). Standard library only.

```
python3 -I launcher/content_check.py --expected launcher/content.json --engine <engine folder> \
    --data <data folder> [--data <write folder>] --game "Zero-K v1.14.10.3" --map "Red Comet"
```

Name every folder the engine reads (`SPRING_DATADIR` and the write folder). Exit 0 prints `CONTENT OK` lines, exit 1 prints one `CONTENT REFUSED` line per reason, exit 2 is a wrong call. Used by `tests/join_run.py` (Linux). The macOS start file does not use it.

## Expected checksums

`content.json` holds, for `game` and `map`, the name the match uses, the archive path inside a data folder and its SHA-256 (`sha256sum <file>`). The committed values describe the files of the team's Linux test host (Zero-K v1.14.10.3 as a rapid package, `red_comet.sd7`). They are not published by Zero-K: they say "the same files as on that host", not "official files". Another game version or map needs another file.

## What is refused

- A requested game or map name other than the one in the file.
- An expected archive that is missing, exists in two folders, cannot be read or has another SHA-256.
- A game package whose `pool/` content does not match the package index (size and MD5 of every file), or a `pool/` folder anywhere but once next to that package.
- Any other archive (`.sd7`, `.sdz`, `.sdp`, folder `.sdd`) below `base/`, `games/`, `maps/` or `packages/` of a named folder, because it could carry the same game or map name. Only `base/` of the engine folder is exempt. A folder with several maps or game versions is therefore refused.

## Limits

- The game package is bound by the SHA-256 of its index; the index binds the pool files by MD5. This finds damaged and differing files, not a deliberately built MD5 collision.
- Not checked: the engine program and its `base/` archives, widgets and settings in the write folder, and data folders that are not named (the engine's own defaults, for example under `HOME`, depend on the environment the launcher sets).
- Files changed between the check and the moment the engine reads them are not noticed.
- Links are followed. The check reads the whole game package (about 600 MB packed on the test host).
