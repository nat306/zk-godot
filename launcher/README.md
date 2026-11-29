# Content check before a headless start

The match file (`content.json`, below) names game, map and engine version of a match. `content_check.py` compares the game and map archive with expected checksums. A launcher runs it before it starts `spring-headless` and does not start the engine unless it passes: the engine only warns about a differing game archive and goes on loading, and the server accepts the player (finding of ZKG-156, `tests/README.md`). Standard library only.

```
python3 -I launcher/content_check.py --expected launcher/content.json --engine <engine folder> \
    --data <data folder> [--data <write folder>] --game "Zero-K v1.14.10.3" --map "Red Comet"
```

Name the write folder of the engine and every folder of its `SPRING_DATADIR`, and run the check with the environment the engine will get (`content_check.check(..., env=...)` from Python). Exit 0 prints `CONTENT OK` lines, exit 1 prints one `CONTENT REFUSED` line per reason, exit 2 is a wrong call. Used by `tests/join_run.py` (Linux). The macOS start file cannot rely on Python; it reads the `content.json` of its package at every start (bound by a checksum in the start file) and applies a port of its rules and a narrower port of the content check (`macos/README.md`, "Match file" and "Zero-K content check").

## Folders the engine adds itself

The check also reads these folders where they exist, as the engine does on Linux: `$XDG_CONFIG_HOME/spring` (`~/.config/spring` if the variable is unset), `~/.spring` and every folder listed in `/etc/spring/datadir`; if `SPRING_ISOLATED` is set, only the folder it names. A launcher that wants none of the user's folders gives the engine an own `HOME` and `XDG_CONFIG_HOME` and removes `SPRING_ISOLATED`, as `tests/join_run.py` does (`/etc/spring/datadir` stays in effect). Such a folder is refused if its name is relative or has one of `` $ ` " ' \ * ? [ : ``, a `~` after a space or irregular white space, because the engine would read another folder.

## Match file

Game, map and engine version of a match come from one JSON file. `content.json` is the committed default; another project (another game on Recoil) writes one such file per match.

```json
{
  "game": {"name": "<name in the start script>", "archive": "packages/<index>.sdp", "sha256": "<64 hex digits>"},
  "map": {"name": "<name in the start script>", "archive": "maps/<file>.sd7", "sha256": "<64 hex digits>"},
  "engine": {"version": "2026.07.04"}
}
```

### Further maps to choose from

A file may list further maps in `other_maps`; a launcher may then offer them instead of `map`, which stays the default:

```json
  "other_maps": [{"name": "<name>", "archive": "maps/<file>.sd7", "sha256": "<64 hex digits>"}]
```

1 to 63 entries with the rules of `map`; without the entry the file means what it meant before. Names must differ, and so must file names (compared without case), `map` included. `content_check.py --map <name>` checks that entry instead of `map`. The file with all its entries stays at most 64 KiB, and only its entries can be chosen.

`map_list.py` writes `other_maps` from a map list and the archives that exist:

```sh
python3 -I launcher/map_list.py --content launcher/content.json --list launcher/matchmaker_maps.json \
  --maps <folder with map archives> [--maps <folder> ...] [--out launcher/content.json]
```

It computes checksums from files in those folders only, prints `ADDED:` and `MISSING:` for each map and, with `--out`, the new checksum of the file (`CONTENT_SUM` of the macOS start file). A map without a file gets no entry. It does not check that an archive holds the map of that name. `matchmaker_maps.json` holds names and archive file names (no checksums) of the 26 Zero-K matchmaker maps as the map download of ZKG-127 reported them; another project passes its own list and ships its own match file.

The committed `content.json` keeps Red Comet as `map` and lists those 26 maps as `other_maps`; their checksums were computed from the archives of that download in the team's test folder (`zk-godot-test/maps-mm/archives`, outside Git). No map file is part of the repository or of the macOS package.

`name` is the name the match uses (`GameType`, `MapName`), `archive` the path inside a data folder and `sha256` its checksum (`sha256sum <file>`). The game package lies directly in `packages/`, because the engine takes `pool/` from beside that folder; the map lies directly in `maps/`. `content_check.py` compares the archives; it does not compare `engine.version` with an engine program (the macOS start file does).

The values reach file paths and start scripts, so the file is checked strictly, by `content_check.load_expected` and in the same way by the start file:

| Value | Allowed |
| --- | --- |
| file | at most 64 KiB, printable ASCII, tabs and line ends; exactly the keys shown (`other_maps` optional), none twice, every value of an entry a text |
| `name` | 1 to 80 of `A-Z a-z 0-9`, space and `. _ + ( ) -`; begins with a letter or digit, no space at the end |
| `archive` | `packages/` with `.sdp`, or `maps/` with `.sd7` or `.sdz`; file name of at most 100 characters, ending included, of `A-Z a-z 0-9 . _ -`, beginning with a letter or digit |
| `sha256` | 64 lower case hex digits |
| `engine.version` | `NNNN.NN.NN` (digits) |

`name` is not checked against the archive: `CONTENT OK` proves only that the archive has the expected checksum, not that the engine loads this archive under that name. Whoever writes the file has to make sure that both belong together.

A game or map whose name or file name needs other characters cannot be used without widening these rules in both places.

The committed values describe the files of the team's Linux test host (Zero-K v1.14.10.3 as a rapid package, `red_comet.sd7`). They are not published by Zero-K: they say "the same files as on that host", not "official files".

Other readers of the file: `macos/paket.py` (packs it and takes the engine version from it), `tests/join_run.py` and `tests/couple_run.py` (`--content`), `tools/zk_assets/convert.py` (default of `--map-name`: the map of `content.json`). The test scenes of the client and their coordinates belong to Red Comet and do not follow the file.

## What is refused

- A match file that breaks one of the rules above.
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
