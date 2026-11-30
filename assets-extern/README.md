# assets-extern

Third-party assets for the **private prototype**; remove or clarify per file before publication (ADR 0004). Origin, hash and licence statement per file: `HERKUNFT.csv`.

- `original/`: unchanged files from Zero-K v1.14.10.3 (rapid) and the map archive Red Comet.
- `original/.../unitpics/` and `luaui/images/commands/`: all build pictures and command icons (PNG only), unchanged; licence according to the package's `legal.txt` GPL-2.0+ or Public Domain unless otherwise specified (the package names no exception and no per-file author for these two folders).
- `original/.../luaui/images/ranks/`: the six rank icons, unchanged; licence as above.
- `original/ambientcg/`: photo-scanned ground layers from [ambientCG](https://ambientcg.com) (CC0 1.0), unchanged colour, normal (OpenGL) and height files of the 1K JPG sets Ground054 (dust), Gravel022 (gravel), Rock023 (bedrock) and Rock029 (cliffs); used by `client/view/ground_layers.gd`. `convert.py` does not produce them; when regenerating into this folder it keeps their rows in `HERKUNFT.csv`. Into a new folder, copy `original/ambientcg/` and its rows by hand.
- `abgeleitet/`: output of `tools/zk_assets/convert.py` (glTF 2.0, PNG, DDS, raw heights).
- `manifest.json`: defid -> model, maps with heights, textures, light from the SMD and `spots` ([x, z, radius] in elmos: metal patches painted into the map texture), `icons` with `dir`, `builds` (defid -> build picture per `buildPic`, predefined commanders via chassis and skin) and `commands` (lower-case path below `commands/` without suffix -> file), `ranks` (the same below `ranks/`) and `wrecks` (lower-case model name of a `DEAD` or `HEAP` feature -> glTF and textures below `abgeleitet/wrecks/`, shared textures in `tex/`; used by `client/view/wrecks.gd`).

Model channels: `color.png` RGB colour, A team colour mask; `other.png` R glow, G metal, B roughness; `normal.png` normal map of the original (tangent space, OpenGL; glTF with tangents), otherwise `detail.png` G relief (high-pass of the brightness). `metal_rough.png` and `emissive.png` are the same data in the glTF standard for other engines. Terrain: `occlusion.png` occlusion from the heights.

Models: S3O and Collada (strike commander, `strikecom.dae` with `.dae.lua`: Z_UP to Recoil axes as Assimp, rotations applied into the vertices, v flipped as with S3O). Axes 1:1 as Recoil (x east, y up, z south, view +z), no mirroring: picture comparison with `unitpics/commrecon.png` (weapon on the right arm, parts `r*` at -x).

Regenerate (inputs are foreign data, therefore `-I` and unpacking into an own empty folder):

```
7zz x -o<empty> <wd>/maps/red_comet.sd7
python3 -I tools/zk_assets/convert.py --install <wd> --sdp <wd>/packages/<hash>.sdp \
  --map-dir <empty>/maps --map-archive <wd>/maps/red_comet.sd7 --out assets-extern [--dry-run]
```

Only re-determine the metal patches of an existing folder (writes the manifest and its hash into `HERKUNFT.csv`): `python3 -I tools/zk_assets/spots.py assets-extern [--dry-run]`.

To add only build pictures, command and rank icons to an existing folder: `python3 -I tools/zk_assets/icons.py --install <wd> --sdp <wd>/packages/<hash>.sdp assets-extern [--dry-run]`.

To add only the reply sounds: `python3 -I tools/zk_assets/sounds.py --install <wd> --sdp <wd>/packages/<hash>.sdp assets-extern [--dry-run]`.

To add only the wreck and debris models: `python3 -I tools/zk_assets/wrecks.py --install <wd> --sdp <wd>/packages/<hash>.sdp assets-extern [--dry-run]`.

`.gdignore` prevents the import by the Godot editor; the client loads at runtime.

## All matchmaker maps

One command fetches the current matchmaker list from zero-k.info, downloads the archives and prepares every map into one asset folder outside Git:

```
python3 -I tools/zk_assets/maps.py --dir <data folder> --sevenzip <7zz> \
    [--install <wd> --sdp <wd>/packages/<hash>.sdp] [--out <asset folder>] [--only <map>] [--max-new <n>] \
    [--offline] [--dry-run]
```

`<data folder>/assets` holds maps only: with `--assets=<data folder>/assets` the client shows these maps without Zero-K models and build pictures. For both in one folder, copy a folder made by `convert.py` (such as this one) to a place outside Git, add the maps there with `--out <copy>` (its other entries are kept) and start the client with `--assets=<copy>`.

- Output in `<data folder>`: `archives/` (reused), `assets/` (`manifest.json`, `HERKUNFT.csv`, one folder per map; pass it to the client with `--assets=`) and `report.json` (per map: status or reason, size, SHA-256 of the archive, settings file, metal source, author, licence, what is not shown). A second call keeps finished maps; exit 1 if a map failed or is open, 3 if less than 10 GB of disk space would stay free (`--reserve-gb`).
- Archives are untrusted: only zero-k.info and the mirrors named there, no accounts, generic user agent; members are read into memory (nothing is unpacked), paths and links are rejected; Lua is parsed as data and never run.
- Limits: a map fails on its own, with the reason in the report, if it takes longer than `--map-seconds` (900; needs SIGALRM) or 4 GiB of memory, has heights or metal values that are not finite or far out of range, would need more than 64 KiB of the manifest or push it over the 1 MiB the client reads, or has a side longer than 32x32 map squares (colour texture over 16384 pixels or 178,957,112 bytes; the client checks both limits too). Long lists (start positions: 256) are cut and unusable light values left out.
- Metal spots: spot list of the game (needs `--install` and `--sdp`), else of the map, else clustered from the metal map. Lists that need Lua to be computed are not used.
- Author as stated by the archive or the site (mail addresses removed). The licence is only stated if `mapinfo.lua` has a licence field or the archive root has a licence file, else `unresolved`; other mentions are listed as hints. Nothing here clears a map for publication.
- Not shown by the client: water, void holes, map objects, ground that gadgets create at game start; the report names these per map.
