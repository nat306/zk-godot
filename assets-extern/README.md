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
