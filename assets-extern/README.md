# assets-extern

Third-party assets for the **private prototype**; remove or clarify per file before publication (ADR 0004). Origin, hash and licence statement per file: `HERKUNFT.csv`.

- `original/`: unchanged files from Zero-K v1.14.10.3 (rapid) and the map archive Red Comet.
- `original/.../unitpics/` and `luaui/images/commands/`: all build pictures and command icons (PNG only), unchanged; licence according to the package's `legal.txt` GPL-2.0+ or Public Domain unless otherwise specified (the package names no exception and no per-file author for these two folders).
- `abgeleitet/`: output of `tools/zk_assets/convert.py` (glTF 2.0, PNG, DDS, raw heights).
- `manifest.json`: defid -> model, maps with heights, textures, light from the SMD and `spots` ([x, z, radius] in elmos: metal patches painted into the map texture), `icons` with `dir`, `builds` (defid -> build picture per `buildPic`, predefined commanders via chassis and skin) and `commands` (lower-case path below `commands/` without suffix -> file).

Model channels: `color.png` RGB colour, A team colour mask; `other.png` R glow, G metal, B roughness; `normal.png` normal map of the original (tangent space, OpenGL; glTF with tangents), otherwise `detail.png` G relief (high-pass of the brightness). `metal_rough.png` and `emissive.png` are the same data in the glTF standard for other engines. Terrain: `occlusion.png` occlusion from the heights.

Models: S3O and Collada (strike commander, `strikecom.dae` with `.dae.lua`: Z_UP to Recoil axes as Assimp, rotations applied into the vertices, v flipped as with S3O). Axes 1:1 as Recoil (x east, y up, z south, view +z), no mirroring: picture comparison with `unitpics/commrecon.png` (weapon on the right arm, parts `r*` at -x).

Regenerate (inputs are foreign data, therefore `-I` and unpacking into an own empty folder):

```
7zz x -o<empty> <wd>/maps/red_comet.sd7
python3 -I tools/zk_assets/convert.py --install <wd> --sdp <wd>/packages/<hash>.sdp \
  --map-dir <empty>/maps --map-archive <wd>/maps/red_comet.sd7 --out assets-extern [--dry-run]
```

Only re-determine the metal patches of an existing folder (writes the manifest and its hash into `HERKUNFT.csv`): `python3 -I tools/zk_assets/spots.py assets-extern [--dry-run]`.

To add only build pictures and icons to an existing folder: `python3 -I tools/zk_assets/icons.py --install <wd> --sdp <wd>/packages/<hash>.sdp assets-extern [--dry-run]`.

`.gdignore` prevents the import by the Godot editor; the client loads at runtime.
