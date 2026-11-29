# Content check before a headless start

`content_check.py` compares the game and map archive with expected checksums. A launcher runs it before it starts `spring-headless` and does not start the engine unless it passes: the engine only warns about a differing game archive and goes on loading, and the server accepts the player (finding of ZKG-156, `tests/README.md`). Standard library only.

```
python3 -I launcher/content_check.py --expected launcher/content.json --engine <engine folder> \
    --data <data folder> [--data <write folder>] --game "Zero-K v1.14.10.3" --map "Red Comet"
```

Name the write folder of the engine and every folder of its `SPRING_DATADIR`, and run the check with the environment the engine will get (`content_check.check(..., env=...)` from Python). Exit 0 prints `CONTENT OK` lines, exit 1 prints one `CONTENT REFUSED` line per reason, exit 2 is a wrong call. Used by `tests/join_run.py` (Linux). The macOS start file cannot rely on Python; it carries the expected values of `content.json` (bound at package build time by `macos/paket.py`) and a narrower port of these rules (`macos/README.md`, "Zero-K content check").

## Folders the engine adds itself

The check also reads these folders where they exist, as the engine does on Linux: `$XDG_CONFIG_HOME/spring` (`~/.config/spring` if the variable is unset), `~/.spring` and every folder listed in `/etc/spring/datadir`; if `SPRING_ISOLATED` is set, only the folder it names. A launcher that wants none of the user's folders gives the engine an own `HOME` and `XDG_CONFIG_HOME` and removes `SPRING_ISOLATED`, as `tests/join_run.py` does (`/etc/spring/datadir` stays in effect). Such a folder is refused if its name is relative or has one of `` $ ` " ' \ * ? [ : ``, a `~` after a space or irregular white space, because the engine would read another folder.

## Expected checksums

`content.json` holds, for `game` and `map`, the name the match uses, the archive path inside a data folder (the game package directly in `packages/`, because the engine takes `pool/` from beside that folder) and its SHA-256 (`sha256sum <file>`). The committed values describe the files of the team's Linux test host (Zero-K v1.14.10.3 as a rapid package, `red_comet.sd7`). They are not published by Zero-K: they say "the same files as on that host", not "official files". Another game version or map needs another file.

## What is refused

- A requested game or map name other than the one in the file.
- An expected archive that is missing, exists in two folders, cannot be read or has another SHA-256.
- A game package whose `pool/` content does not match the package index (size and MD5 of every file), or a `pool/` folder anywhere but once next to that package.
- Any other archive (`.sd7`, `.sdz`, `.sdp`, folder `.sdd`) below `base/`, `games/`, `maps/` or `packages/` of a named folder, because it could carry the same game or map name. Only `base/` of the engine folder is exempt. A folder with several maps or game versions is therefore refused.

## Limits

- The game package is bound by the SHA-256 of its index; the index binds the pool files by MD5. This finds damaged and differing files, not a deliberately built MD5 collision.
- Not checked: the engine program and its `base/` archives, widgets and settings in the write folder, and data folders that are neither named nor listed above.
- `SpringData` in the engine's settings file (`springsettings.cfg`) adds data folders and `SpringDataRoot` adds archive folders beside `base`, `maps`, `games` and `packages`. The check reads neither: a launcher must write that file itself without these two settings.
- The engine splits `SPRING_DATADIR` and `SpringData` at `:` and expands `$` variables, `~` and other shell syntax in folder names. Named folders are checked as written, so they must not contain such characters.
- Not covered: further folders of other setups (a `springsettings.cfg` or `isolated.txt` beside the engine program makes the engine also read the parent folder if that has `engines/`, `games/` and `maps/`; a data folder compiled into the engine; macOS and Windows defaults).
- Files changed between the check and the moment the engine reads them are not noticed.
- Links are followed. The check reads the whole game package (about 600 MB packed on the test host).
