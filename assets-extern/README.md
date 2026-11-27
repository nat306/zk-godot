# assets-extern

Fremde Assets für den **privaten Prototyp**; vor einer Veröffentlichung entfernen oder je Datei klären (ADR 0004). Herkunft, Hash und Lizenzangabe je Datei: `HERKUNFT.csv`.

- `original/`: unveränderte Dateien aus Zero-K v1.14.10.3 (rapid) und das Kartenarchiv Red Comet.
- `abgeleitet/`: Ausgabe von `tools/zk_assets/convert.py` (glTF 2.0, PNG, DDS, Rohhöhen).
- `manifest.json`: defid -> Modell, Karten mit Höhen, Texturen, Licht aus der SMD und `spots` ([x, z, Radius] in Elmos: in die Kartentextur gemalte Metallflecken).

Kanäle der Modelle: `color.png` RGB Farbe, A Teamfarbmaske; `other.png` R Leuchten, G Metall, B Rauheit; `normal.png` Normalkarte des Originals (Tangentenraum, OpenGL; glTF mit Tangenten), sonst `detail.png` G Relief (Hochpass der Helligkeit). `metal_rough.png` und `emissive.png` sind dieselben Daten im glTF-Standard für andere Engines. Gelände: `occlusion.png` Verdeckung aus den Höhen.

Modelle: S3O und Collada (Strike-Commander, `strikecom.dae` mit `.dae.lua`: Z_UP nach Recoil-Achsen wie Assimp, Drehungen in die Vertices eingerechnet, v wie bei S3O gedreht). Achsen 1:1 wie Recoil (x Ost, y oben, z Süd, Blick +z), keine Spiegelung: Bildvergleich mit `unitpics/commrecon.png` (Waffe am rechten Arm, Teile `r*` bei -x).

Neu erzeugen (Eingaben sind fremde Daten, daher `-I` und Entpacken in einen eigenen leeren Ordner):

```
7zz x -o<leer> <wd>/maps/red_comet.sd7
python3 -I tools/zk_assets/convert.py --install <wd> --sdp <wd>/packages/<hash>.sdp \
  --map-dir <leer>/maps --map-archive <wd>/maps/red_comet.sd7 --out assets-extern [--dry-run]
```

Nur die Metallflecken einer vorhandenen Ablage neu bestimmen (schreibt Manifest und dessen Hash in `HERKUNFT.csv`): `python3 -I tools/zk_assets/spots.py assets-extern [--dry-run]`.

`.gdignore` verhindert den Import durch den Godot-Editor; der Client lädt zur Laufzeit.

## All matchmaker maps

One command fetches the current matchmaker list from zero-k.info, downloads the archives and prepares every map into one asset folder outside Git:

```
python3 -I tools/zk_assets/maps.py --dir <data folder> --sevenzip <7zz> \
    [--install <wd> --sdp <wd>/packages/<hash>.sdp] [--only <map>] [--max-new <n>] [--offline] [--dry-run]
```

- Output in `<data folder>`: `archives/` (reused), `assets/` (`manifest.json`, `HERKUNFT.csv`, one folder per map; pass it to the client with `--assets=`) and `report.json` (per map: status or reason, size, SHA-256 of the archive, settings file, metal source, author, licence, what is not shown). A second call keeps finished maps; exit 1 if a map failed or is open, 3 if less than 10 GB of disk space would stay free (`--reserve-gb`).
- Archives are untrusted: only zero-k.info and the mirrors named there, no accounts, generic user agent; members are read into memory (nothing is unpacked), paths and links are rejected; Lua is parsed as data and never run.
- Metal spots: spot list of the game (needs `--install` and `--sdp`), else of the map, else clustered from the metal map. Lists that need Lua to be computed are not used.
- Author as stated by the archive or the site (mail addresses removed). The licence is only stated if `mapinfo.lua` has a licence field or the archive root has a licence file, else `unresolved`; other mentions are listed as hints. Nothing here clears a map for publication.
- Not shown by the client: water, void holes, map objects, ground that gadgets create at game start; the report names these per map.
