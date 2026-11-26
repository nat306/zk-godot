# ZKG-28: Red Comet, Commander, Shieldbot-Fabrik und Shieldbots in Godot

Stand 2026-11-26, Basis zk-godot c73f755 (ZKG-24 liegt als 819db02 auf `task/ZKG-24-m1`, hier nicht geprüft). Nur gelesen: keine Engine gestartet, nichts auf dem Mac, nichts ins Repo geschrieben, nichts konvertiert oder hochskaliert.

Marken: **[Datei]** an den Dateien des Testaufbaus gelesen · **[Quelle]** steht im Code/Dokument, nicht ausgeführt · **[Auszug]** nur aus Suchtreffern, Original nicht gelesen · **[Schluss]** meine Folgerung · **[Schätzung]** nicht gemessen · **[offen]**.
**Nutzerentscheid (während der Recherche):** Für den Prototyp wird angenommen, dass die Nutzung lizenzrechtlich in Ordnung ist; Prüfung folgt später. Originale und Ableitungen dürfen ins **private** Git-Repo (ersetzt die frühere Vorgabe). Lizenz steht daher nur knapp in Abschnitt 8 (keine Rechtsberatung).

## 0. Empfehlung

1. **Eigener Konverter** (eigene Komponente, eigener Code) liest eine Zero-K-Installation und schreibt ein engine-neutrales Format: glTF 2.0, Texturen, Gelände als Höhendaten plus Farbtextur, JSON-Manifest (`defid` -> Dateien, Maßstab, Texturkanäle). Er läuft einmal auf dem Entwicklungsrechner.
2. **Ablage im privaten Repo unter `assets-extern/`** mit Herkunftsliste je Datei (Abschnitt 7). Godot lädt von dort, der Mac braucht dann weder Python noch 7z. Unreal kann dieselben Dateien lesen [Schluss]. **Git LFS ist nicht nötig.**
3. **Platzhalter bleiben** als Rückfall, damit der Client ohne `assets-extern/` läuft.
4. **Höhendaten aus der SMF**; das Widget liefert später nur Verformungen und Stückposen.
5. **Erst S3O**: Recon-Commander, Fabrik und alle Shieldbots der Fabrik sind S3O; DAE (Strike) später.
6. **Aufwerten/Neubau: Probelauf an genau einem Modell, Bandit (`shieldraid`, `mbot.s3o`)** (Abschnitt 9).

## 1. Vorliegende Dateien

| Was | Ort | Stand [Datei] |
| --- | --- | --- |
| Karte | `zk-godot-test/wd/maps/red_comet.sd7` (7z, 2 656 510 Byte) | md5 `2be4f8b3709359902c056fdb2e67af44`, gleich dem Eintrag bei [springfiles](https://springfiles.springrts.com/json.php?springname=Red%20Comet&category=map) |
| Spiel | `wd/packages/ea34cf….sdp` + `wd/pool/xx/*.gz` | Zero-K v1.14.10.3, 8851 Einträge, ca. 1,0 GB laut Index (lokal liegen ca. 600 MB in `wd`) |

Das rapid-Format liess sich mit Python-Standardbibliothek lesen: SDP ist gzip; je Eintrag Namenslänge (1 Byte), Name, MD5 (16), CRC (4), Größe (4); Inhalt in `pool/<2 Hex>/<30 Hex>.gz`. Einzeldateien wurden direkt gelesen.

## 2. Red Comet

Archivinhalt: `maps/Red Comet.smd` (Text), `.smf`, `.smt`. Keine Lizenz- oder Readme-Datei [Datei].

| Element | Befund [Datei] |
| --- | --- |
| SMF-Kopf | `spring map file`, Version 1, 768 x 512 Felder, Feldweite 8 -> **6144 x 4096 Elmos** |
| Höhen | uint16, 769 x 513 Werte ab Offset 92; Bereich -20 bis 500; belegt 2680 bis 28085, also ca. **1,3 bis 203** |
| Umrechnung | `h = min + raw * (max - min) / 65535` ([SMFFormat.h](https://github.com/beyond-all-reason/RecoilEngine/blob/a397adc5ea6a931f861e2b36f6b243df37b5e9be/rts/Map/SMF/SMFFormat.h): 0 = min, 0xffff = max) [Quelle] |
| Textur | SMT `spring tilefile`, 6296 Kacheln, 32 px, DXT1 mit 4 Mipstufen = 680 Byte; Index 192 x 128 -> Gesamtbild **6144 x 4096** |
| Minimap / Metall | 1024er DXT1 im SMF; Metallkarte 384 x 256, 1382 Zellen belegt; keine Metalspot-Konfiguration im Spiel gefunden, nur `startboxes/red comet.lua` |
| Features | 17 Typnamen (u. a. TreeType*), **0 platziert** |
| Wasser | Gelände liegt über 0, also keines sichtbar [Schluss] |
| SMD | Licht (`SunDir=1 0.7 2`, Ambient/Sun), Nebel, Himmelfarbe, Startpositionen |

Godot: Gelände als Mesh in Blöcken (z. B. 64 x 64 Felder) aus den Höhenwerten. Die Farbtextur lässt sich ohne Dekodieren zusammensetzen (DXT1-Blöcke umkopieren), Stufe 0 ca. 12,6 MB. Godot verlangt bei Daten mit Mipmaps die volle Kette; entweder ohne Mips laden oder Kette im Konverter ergänzen [Schluss, ungetestet]. Detailtextur und Skybox sind nicht im Archiv; eigene verwenden.

## 3. Einheiten

`defid` im Vertrag ist `UnitDefs[...].name` (`bridge/recoil/zkg_bridge.lua`). Startcommander heißen `dyntrainer_<chassis>_base` (erzeugt in `gamedata/modularcomms`; die KI wählte im Lauf `dyntrainer_support_base`). Aufgewertete Commander bekommen andere Namen und Modelle: Zuordnung besser über ein zusätzliches Feld (Modellname aus der UnitDef) als über feste Namen [Schluss].

| Einheit | defid / Basis | Modell | Teile / Dreiecke | Texturen (tex1, tex2) | Skript (Zeilen) |
| --- | --- | --- | --- | --- | --- |
| Strike-Commander | `dynstrike1` | `strikecom.dae` (+ `.dae.lua`) | 19 Geometrien / 7777 | `strikecom.dds`, `_2` 1024 DXT5 | `dynstrike.lua` (690) |
| Recon-Commander | `dynrecon1` (Werte von `commrecon1`) | `commrecon.s3o` | 31 / 1876 | `commrecon.dds` 512, `commrecon2` 256 | `dynrecon.lua` (nicht ausgewertet; `commrecon.lua` 517) |
| Shieldbot-Fabrik | `factoryshield` | `factory.s3o` | 17 / 661 | `corvrad_1` 512, `_2` 256; Normalmap `corvrad_normals.dds` | `factoryshield.lua` (88) |
| Bandit | `shieldraid` | `mbot.s3o` | 12 / 1014 | `m-bot1` 512, `m-bot2` 128 | 196 |
| Thug | `shieldassault` | `thud.s3o` | 21 / 2315 | `Thug_1` 512 (unkomprimiert), `_2` 512 | 222 |
| Rogue | `shieldskirm` | `storm.s3o` | 29 / 1752 (inkl. Quads) | `storm` 512, `storm2` 256 | 335 |
| Constructor | `shieldcon` | `conbot.s3o` | 15 / 1184 | `bcore_def_1` 1024, `_2` 512 | 167 |

`factoryshield.dae` und `factoryshield_dae.lua` liegen im Paket, die UnitDef nutzt aber `factory.s3o`; keine Referenz in `units/`, `gamedata/`, `luarules/configs/` gefunden [Datei].

### Formate

- **S3O** ([s3o.h](https://github.com/beyond-all-reason/RecoilEngine/blob/master/rts/Rendering/Models/s3o.h)): Kopf `Spring unit`, Radius, Höhe, Mitte, zwei Texturnamen; Baum aus Teilen mit Name, Versatz zum Elternteil, Vertices (Position, Normale, UV; 32 Byte), Indizes; Primitive Dreiecke (0), Strips (1), Quads (2). In den Stichproben kommen 0 und 2 vor [Datei].
- **DAE** (Blender 2.82, Z_UP, Meter, keine Animation/Skin): Hierarchie über Knotenmatrizen; Texturen und Versätze stehen in `strikecom.dae.lua` (`tex1`, `tex2`, `invertteamcolor=false`) [Datei]. Godots Collada-Import liegt im Editor-Teil (`editor/import/3d/`), das [Runtime-Laden](https://docs.godotengine.org/en/stable/tutorials/io/runtime_file_loading_and_saving.html) nennt glTF und FBX, nicht DAE.
- **Texturkanäle** [Quelle: `ModelFragProg.glsl` in `springcontent.sdz`, `cus_gl4.frag.glsl` im Spiel]: tex1 RGB = Farbe, **tex1 A = Teamfarbmaske** (`mix(rgb, team, a)`); tex2 R = Selbstleuchten, G = Reflexion/Metall, B = Rauheit (GL4-Shader), A = 1-Bit-Ausschnitt. Der GL4-Shader übersteuert G/B in Sonderfällen; vor der PBR-Abbildung am Bild prüfen.
- **UV/Flip**: Die Engine dreht DDS beim Laden (`Bitmap.cpp`); Assimp-Modelle haben `fliptextures`/`invertteamcolor` mit Standard `true` (`AssParser.cpp`). V-Richtung, Teammaske und Dreieckswindung je Format mit einem Testbild belegen [offen].
- **Godot**: DDS zur Laufzeit über [`Image.load_dds_from_buffer`](https://github.com/godotengine/godot/blob/4.7-stable/doc/classes/Image.xml) [Quelle].
- **Animation**: Die Unit-Skripte sind Lua (`Turn`, `Move`, `Spin`, `Sleep`, Threads, `include`), Zustände hängen an Spielereignissen; keine Animationsdaten in den Modellen. Das Paket hat auch 23 BOS/COB, nicht für diese Einheiten.

### Wege für Animation

| Weg | Bewertung |
| --- | --- |
| Stückposen live über das Widget: [`Spring.GetUnitPieceList/…PieceMatrix`](https://github.com/beyond-all-reason/RecoilEngine/blob/master/rts/Lua/LuaSyncedRead.cpp) | Empfehlung für später: originalgetreu, kein Skript-Nachbau. Neue Nachricht (v1). Die Funktion prüft nur "Typ bekannt" (`IsUnitTyped`), auch ausserhalb aktueller Sicht: Widget muss auf Sicht beschränken. Datenmenge messen |
| Eigene einfache Animationen im Client (Gehen, Zielen) | Prototyp: wenig Aufwand, nicht originalgetreu |
| Aufgezeichnete Posen als glTF-Clips backen | möglich, braucht laufende Engine |
| LUS nach GDScript übersetzen | nicht empfohlen: großer Aufwand, übersetzter GPL-Code (GPL §0 zählt Übersetzung als Bearbeitung) |

## 4. Vier Wege zum Laden

| Weg | Plus | Minus | Aufwand [Schätzung] |
| --- | --- | --- | --- |
| A. Godot liest die Installation zur Laufzeit | keine Kopien | 7z kann Godot nicht (nur ZIP); S3O/SMF/DAE/SDP-Parser in GDScript, bei Unreal neu | 5-8 Tage |
| **B. Konverter, Ergebnis nach `assets-extern/`** | engine-neutral, ohne Godot testbar, Mac braucht keine Zusatzwerkzeuge | Neu erzeugen bei neuer Spielversion; Repo wächst | Gelände 1-2, S3O->glTF 2-3, Godot-Lader und Teamshader 1-2 Tage; DAE +2 |
| C. Daten über das Widget | Engine hat Archive schon geöffnet (`VFS.LoadFile`, Modus ZIP angeben, Standard ist RAW zuerst); `GetGroundHeight` kennt Krater | nur im laufenden Spiel; Schreiben per `io` auf relative Pfade begrenzt (`LuaIO::IsSafePath`), in LuaUI am Lauf ungeprüft; 394 000 Höhenwerte sind viel für den Zeilenvertrag | Höhen 1-2, Dateiexport 2 Tage |
| D. Eigene Platzhalter | im Repo, ohne Fremdbezug | sieht nicht wie Zero-K aus | 0,5-1 Tag je Einheit |

C ergänzt B (Verformungen, Posen). Code aus Engine oder Spiel nicht in den Konverter kopieren; nur Formatfakten nutzen [Schluss].

## 5. Alte Modelle exportieren, optimieren, aufhübschen

### Pfad S3O/DAE -> glTF

- S3O: eigener Parser (Python, Standardbibliothek reicht; Hierarchie an sechs Modellen gelesen [Datei]); je Teil ein Knoten mit Name und Versatz, Strips/Quads triangulieren, UV und Windung nach Testbild. Hierarchie und Namen bleiben, damit Posen zuordenbar sind. 2-3 Tage [Schätzung].
- Alternative Blender mit Importer ([blender_s3o_import](https://github.com/sanguinariojoe/blender_s3o_import), [s3o-Blender-plugins-2022](https://github.com/FluidPlay/s3o-Blender-plugins-2022), [Skeletor_S3O](https://github.com/Beherith/Skeletor_S3O); Werkzeuge GPL-3.0, Lauffähigkeit und Headless-Betrieb ungeprüft). Blender ist auf dem Host nicht installiert.
- DAE: Blender bis 4.5 LTS hat den Collada-Import, 5.0 nicht mehr [Auszug, [devtalk](https://devtalk.blender.org/t/moving-collada-i-o-to-legacy-status/34621)]. `.dae.lua`-Versätze und Z_UP zusätzlich anwenden. 1-2 Tage [Schätzung].
- Skripte: nicht konvertierbar, Wege in Abschnitt 3. [blender2lus](https://github.com/Anarchid/blender2lus) geht die Gegenrichtung (Blender -> LUS).
- Teamfarbe/Kanäle: tex1.rgb -> baseColor; tex1.a -> eigene Maske (glTF kennt keine Teamfarbe: Shader je Engine, Maske im Manifest; baseColor-Alpha nicht als Transparenz deuten); tex2.r -> emissive (mit Farbe multipliziert), tex2.g -> metallic, tex2.b -> roughness (glTF: G = roughness, B = metallic, also umsortieren), tex2.a -> alphaMode MASK. Normalmaps, wo die UnitDef `normaltex` setzt; Kanalrichtung am Bild prüfen. Abweichende Namen (`_color`/`_refl` bei `shieldarty`) aus dem S3O-Kopf übernehmen.

### Aufwerten ohne GPU (Host: 4 Kerne EPYC, 7,7 GB RAM, virtuelle Grafik; Blender und torch fehlen)

| Maßnahme | Weg | Aufwand je Modell [Schätzung] | Grenze |
| --- | --- | --- | --- |
| Fasen, gewichtete Normalen, Glättungskanten | Blender-Skript je Teil | Skript 1 Tag, dann Minuten + 1-2 h Nacharbeit | Low-Poly mit überlappenden Flächen: Fasen können Fehler und UV-Verzerrung erzeugen; Silhouette bleibt |
| Normal-/AO-Map backen | Highpoly aus Skript, Cycles auf CPU | 0,5-1 Tag | ein Modell machbar, speicherschonend einstellen |
| PBR-Material | Kanäle wie oben, Werte abstimmen | 0,5 Tag | Originaltexturen enthalten vermutlich gemaltes Licht [Schluss] |
| KI-Hochskalierung 512->2048 | [Real-ESRGAN](https://github.com/xinntao/Real-ESRGAN) (Code BSD-3, gekachelt) mit PyTorch auf CPU | Einrichtung 0,5 Tag, Minuten je Bild | CPU-Betrieb nicht in der README belegt, ungemessen; die ncnn-Binärdatei ist für GPUs beschrieben |

Hochskalieren: Farbkanäle und Masken getrennt behandeln (Teammaske und tex2 klassisch filtern, nicht per KI), vorher DDS dekodieren; DXT-Artefakte können verstärkt werden und Details erfunden.

## 6. Dritte Option: Original nur als Vorlage, neues eigenes Modell

| Weg auf diesem Host | Aufwand je Einheit [Schätzung] | Erreichbare Qualität | Anmerkung |
| --- | --- | --- | --- |
| Blender-Skript / prozedural (agentenfähig) | erstes 2-3 Tage, weitere 0,5-1; Fabrik/Commander eher 1-2 | saubere Hard-Surface-Formen mit Fasen, stimmige Familie, wenig Charakter | CPU reicht; Sichtprüfung über Renderbilder; reproduzierbar, Skript liegt im Repo |
| Von Hand (Mensch in Blender) | 2-5 Tage Bot, 4-8 Fabrik/Commander | am höchsten, abhängig vom Können | nicht von Agenten leistbar; an Rechner mit GPU angenehmer |
| KI lokal ([TripoSR](https://github.com/VAST-AI-Research/TripoSR), MIT, README nennt ca. 6 GB VRAM) | Versuch 0,5-1 Tag | nach meiner Erwartung Mesh ohne Teile, große Nacharbeit [Schluss] | ohne GPU unbelegt und speicherkritisch: nicht empfohlen |
| KI als Dienst | Stunden + 0,5-1 Tag Nacharbeit | wechselnd | Konto, Kosten, Upload, Bedingungen; nur nach Nutzerentscheid |

Neue Modelle behalten sinnvollerweise Teilenamen, Maße und Grundfläche, damit Animation und Zuordnung weiter passen.

Lizenzseitig (kurz): abgeleitet ist ein Werk "based upon one or more preexisting works" ([17 USC 101](https://www.law.cornell.edu/uscode/text/17/101)); in Deutschland ist es keine Bearbeitung, wenn das neue Werk "einen hinreichenden Abstand" wahrt ([§ 23 UrhG](https://www.gesetze-im-internet.de/urhg/__23.html)). Eine feste Schwelle nennen beide nicht. [Schluss] Übernommenes Mesh/UV/Textur, Abpausen, gleiche Silhouette und Bemalung oder KI aus Original-Renderbildern: als abgeleitet behandeln (Pflichten wie Original). Eher eigenständig: Neugestaltung aus einer Funktionsbeschreibung ohne die Originale als Bildvorlage, Entstehung dokumentiert. Rein KI-erzeugte Teile sind laut [US Copyright Office](https://www.copyright.gov/newsnet/2025/1060.html) [Auszug] ohne ausreichenden menschlichen Beitrag nicht schutzfähig.

### Vergleich

| | Originale 1:1 (konvertiert) | Aufgewertete Originale | Neue eigene Modelle |
| --- | --- | --- | --- |
| Optik | alt, wiedererkennbar | etwas besser, Silhouette gleich | frei, abhängig vom Aufwand |
| Vor Veröffentlichung | entfernen oder klären | je Modell klären | bei echtem Abstand behaltbar |
| Aufwand 7 Modelle (Commander, Fabrik, 5 Bots) | einmal ca. 4-7 Tage Werkzeug | + ca. 1-3 Tage je Modell | ca. 6-15 Tage skriptbasiert |

## 7. Ablage im privaten Repo

### Größen [Datei: Größen aus dem SDP-Index, unkomprimiert]

| Umfang | Dateien | Größe |
| --- | --- | --- |
| Karte: `red_comet.sd7` / entpackt (smd, smf, smt) | 1 / 3 | 2,7 MB / 6,1 MB |
| Kern: Recon-Commander, Fabrik, Constructor, Bandit, Rogue, Thug (Modell, Texturen, Normalmaps, Skript) | 26 | 7,0 MB |
| Alle 5 Start-Chassis (Stufe 1), Fabrik, alle 11 Einheiten der Fabrik | 73 | 39,3 MB |
| Dazu Commander-Modelle aller Stufen (ohne Wracks) samt Texturen und Skripten | 98 | 46,5 MB |

Größte Einzeldatei darin: `benzcom_1.dds` mit 5,6 MB.

Konvertiert [Schätzung, Gelände berechnet]: Höhendaten 0,8 MB; Geländetextur BC1 12,6 MB, mit Mipmaps ca. 16,8 MB; glTF je Modell meist unter 1 MB; Texturen als PNG grob in der Größenordnung der DDS. Kern konvertiert zusammen etwa 30 MB oder weniger. 2048er Hochskalierungen etwa 2-10 MB je PNG.

### Git LFS

**Nein.** GitHub warnt ab 50 MiB je Datei, blockiert ab 100 MiB und empfiehlt Repos idealerweise unter 1 GB ([GitHub Docs](https://docs.github.com/en/repositories/working-with-files/managing-large-files/about-large-files-on-github)). Alles hier liegt weit darunter. Das lokale Repo hat keinen Remote eingetragen, `git-lfs` ist auf dem Host nicht installiert, `.git` hat 1,0 MB [Datei]. LFS erst prüfen, wenn viele große Binärdateien wiederholt neu erzeugt werden (Hochskalierung, `.blend`), denn jede Fassung bleibt in der Historie.

### Struktur

```
assets-extern/
  README.md           Herkunft, Hinweis "vor Veroeffentlichung entfernen oder klaeren"
  HERKUNFT.csv        eine Zeile je Datei
  .gdignore           kein Godot-Editorimport; Laden zur Laufzeit
  manifest.json       defid -> Modell, Texturen, Massstab, Kanaele
  original/zero-k-1.14.10.3/{objects3d,unittextures,scripts}/
  original/maps/red_comet/
  abgeleitet/{terrain,models}/
```

- `HERKUNFT.csv`: `pfad, sha256, quelle (Paket/Archiv, Version, Originalpfad), autor, lizenz (soweit bekannt, sonst "ungeklaert"), art (original|abgeleitet), abgeleitet_von, werkzeug/aenderung, datum`. Ein Test schlägt fehl, wenn eine Datei in `assets-extern/` keine Zeile hat.
- Ort: Repo-Wurzel, ausserhalb von `client/` (Godots `res://`), Pfad im Client konfigurierbar (ADR 0003). Für einen exportierten Client muss der Ordner beigelegt werden [offen].
- Eigene Neubauten und Platzhalter gehören **nicht** hierher (bleiben bei den eigenen Assets); aufgewertete oder nachgebaute Ableitungen schon.
- Nur benötigte Dateien aufnehmen, nicht das ganze Spielpaket.
- Entfernbarkeit: Löschen des Ordners entfernt die Dateien nicht aus der **Git-Historie**. Vor einer Veröffentlichung Historie bereinigen (z. B. `git filter-repo --path assets-extern --invert-paths`) oder neu mit sauberer Historie veröffentlichen. Deshalb Asset-Commits getrennt halten und keine Fremdinhalte ausserhalb des Ordners ablegen.
- `.gitignore` schließt `*.log` und `*.import` aus; für `assets-extern/` ohne Folgen. `assets/README.md` ("keine fremden Assets im Repo") und ADR 0004 müssen angepasst werden.

## 8. Lizenzstand (knapp, Prüfung später)

| Quelle | Belegte Angabe |
| --- | --- |
| Zero-K gesamt | [legal.txt](https://github.com/ZeroK-RTS/Zero-K/blob/7465c1286010c25bf19910fd62adde453d6f854b/legal.txt): "Unless otherwise specified" GPL (v2 oder später) oder Public Domain |
| Modelle | [Objects3d/origin.txt](https://github.com/ZeroK-RTS/Zero-K/blob/7465c1286010c25bf19910fd62adde453d6f854b/Objects3d/origin.txt) (**INCOMPLETE**): Standard Artistic 2.0 / GPL v2+, Ausnahmen je Autor |
| Bandit, Thug, Rogue | dort: maackey (Chris Mackey), CC-BY, ohne Version |
| Constructor | dort nicht eindeutig zugeordnet |
| Fabrik | dort: "Mr. D - ?" |
| Strike-Commander | dort: "TA Evolva - ?" (DAE 2016 neu eingecheckt) |
| Recon-/Support-Commander | "Engines of War by bobthedinosaur - Public Domain?"; `EoWcredits.txt`: "flex rights" mit Namensnennung |
| Übrige Shieldbots, Assault-/Knight-Commander | nicht ausgewertet |
| Texturen | keine eigene Liste gefunden |
| Karte Red Comet | keine Lizenz im Archiv oder springfiles-Eintrag; "By NOiZE"; [Auszug] Bezug zu Comet Catcher (Total Annihilation), [Forum](https://springrts.com/phpbb/viewtopic.php?p=565209) nicht abrufbar |

Pflichten bei späterer Weitergabe, soweit gelesen: [CC BY 3.0](https://creativecommons.org/licenses/by/3.0/legalcode) Namensnennung und Änderungshinweis; [GPL v2](https://github.com/ZeroK-RTS/Zero-K/blob/7465c1286010c25bf19910fd62adde453d6f854b/LICENSE) Änderungsvermerk, gleiche Lizenz, bearbeitbare Quellform; [Artistic 2.0](https://github.com/ZeroK-RTS/Zero-K/blob/7465c1286010c25bf19910fd62adde453d6f854b/al2.0.txt) §4 Änderungen dokumentieren und eine Weitergabebedingung erfüllen. Unreal [Auszug, [EULA](https://www.unrealengine.com/en-US/eula/unreal) nicht abrufbar]: GPL, LGPL, CC BY-SA als Beispiele unverträglicher Lizenzen.

Offene Punkte für die spätere Prüfung:

- Fabrik (Mr. D) und Strike-Commander (TA Evolva): Lizenz unbekannt.
- Recon/Support: Fragezeichen "Public Domain?".
- CC-Version für maackey; Zuordnung Constructor und nicht ausgewertete Modelle.
- Lizenz je Textur, Normalmap und Skript.
- Karte: Autorzusage und Herkunft.
- Unreal-EULA im Wortlaut; Lizenz der Real-ESRGAN-Modellgewichte.
- Marken/Namen; `ai_policy.md` im Zero-K-Repo (nicht gelesen).

## 9. Probelauf (genau ein Modell)

**Bandit** (`shieldraid`, `mbot.s3o`, `m-bot1.dds`, `m-bot2.dds`): kleiner Fall mit Beinanimation (12 Teile, 1014 Dreiecke, 512er Textur, ca. 0,4 MB samt Skript) und von den Kandidaten die klarste Lizenzangabe.

1. Nach glTF konvertieren; Renderbild auf Teamfarbe, UV und Teile prüfen.
2. Variante "aufgewertet": Fasen/Normalen, PBR, Farbtextur 2048; Vorher/Nachher aus gleicher Kamera.
3. Variante "neu": prozedural nach Vorlage (gleiche Teilenamen und Maße), zum direkten Vergleich. Soll sie später frei sein, stattdessen aus Funktionsbriefing ohne Sicht auf das Original.
4. Messen: Zeit, Spitzen-RAM, Dateigrößen; Nutzer entscheidet am Bildvergleich.

Rahmen: ca. 2-3 Tage für 1-2, +2 für 3 [Schätzung]. Blender-/PyTorch-Installation vorab freigeben und RAM begrenzen.

## 10. Offene technische Punkte

- V-Flip, Windung, Teammaske, GL4-Kanäle am Bild; Laden der 6144er Textur auf dem Mac.
- `dynrecon.lua` und weitere Skripte, Waffen-/Schildeffekte, Wracks, Baufortschritt, Icons nicht untersucht.
- Welches Chassis der Nutzer wählt: andere als die konvertierten erhalten Platzhalter.

## 11. Folgetasks (Reihenfolge)

1. ADR: ADR 0004 und `assets/README.md` anpassen; Struktur `assets-extern/`, Manifest und `HERKUNFT.csv`; optionales Modellfeld je Einheit im Vertrag.
2. Konverter Gelände (SMF/SMT -> Höhen, Farbtextur, Metallkarte) mit Tests an eigenen Minidaten.
3. Godot: Gelände aus `assets-extern/`, Kamera/Licht nach SMD, Rückfall auf Fläche.
4. Konverter S3O -> glTF, zuerst Bandit; Godot-Lader mit Teamfarbshader; Bildprüfung.
5. Weitere: Recon-Commander, Fabrik, Constructor, Rogue, Thug; `defid`-Tabelle; danach übrige Shieldbots.
6. Probelauf Aufwertung/Neubau am Bandit (Abschnitt 9).
7. Stückposen über das Widget (v1), bis dahin einfache eigene Animation; später Geländeverformung.
8. Optional DAE (Strike) und weitere Chassis.
9. Vor Veröffentlichung oder Unreal: Lizenzprüfung (Abschnitt 8), Historie bereinigen.
