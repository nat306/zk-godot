# ADR 0008: Komponentenschnitt und austauschbare Anzeige

Status: vorgeschlagen (ZKG-27, Entwurf; Basis zk-godot c73f755, ADR 0001 bis 0005, Nutzervorgabe 26.11.2026 in ZKG-3)

## Kontext

Nutzer (26.11.2026, ZKG-3): Komponenten modular und wiederverwendbar bauen, einzeln austauschbar, etwa ein späterer Wechsel von Godot auf Unreal. Ziel bleibt ein Prototyp (eine Karte, eine Einheit, kompatibel mit Lobby und anderen Clients).

Stand c73f755:

- `bridge/recoil/zkg_bridge.lua`: LuaUI-Widget in Recoil, liest Zustand, nimmt `move` an, validiert (ADR 0001). Kennt keine Anzeige-Engine.
- `protocol/PROTOCOL.md` und `protocol/examples/`: Vertrag v0, JSON je Zeile über TCP 127.0.0.1:47800 (ADR 0005). Enthält keine Godot-Begriffe.
- `client/main.gd` (325 Zeilen): ein Skript für Verbindung, Zeilenpuffer, Nachrichtenauswertung, Einheitenzustand, Szene, Auswahl/Klick und Testmodus `--test-move`.
- `tests/`: `mock_bridge.py`, `test_protocol.py`, `e2e_driver.py` in Python, ohne Godot-Abhängigkeit (Godot nur optional über `GODOT=`).

ZKG-24 trennt in `client/` gerade Verbindung, Zustand, Darstellung und Eingabe. Dieses ADR legt fest, wo die Grenzen liegen und was davon bei einem Engine-Wechsel bleibt.

Lobby-Kompatibilität entsteht nicht im Anzeigeclient: Recoil bleibt der Spielclient, der mit Lobby und Mitspielern spricht und synchron simuliert. Die Anzeige ist ein lokaler Zusatzprozess. Ein Engine-Wechsel der Anzeige berührt Lobby und Mehrspieler daher nicht.

## Komponenten

| Komponente | Ort | Verantwortung | Abhängig von |
| --- | --- | --- | --- |
| Bridge | `bridge/recoil/` | Zustand aus Recoil lesen, Befehle validieren und einreichen | Recoil-LuaUI, Vertrag |
| Vertrag | `protocol/` | Nachrichten, Felder, Einheiten, Koordinaten, Fehlercodes, Version | nichts |
| Verbindung | `client/` (Engine-Code) | TCP lauschen, Zeilen rahmen, 4096-Byte-Grenze für ausgehende Zeilen, Trennung erkennen | Vertrag |
| Zustand | `client/` (Engine-Code, ohne Szenenzugriff) | Nachrichten in ein Modell übertragen: Einheiten nach `id`, Frame, Karte, offene Befehle (`id` → Antwort); erzeugt `command` | Vertrag |
| Darstellung | `client/` | Modell zeichnen: Gelände, Einheiten nach `defid`/`visibility`, Kamera, Licht, Interpolation zwischen Snapshots | Zustand (nur lesend) |
| Eingabe | `client/` | Klicks in Auswahl und Zielpunkt umsetzen, Befehl über Zustand anfordern | Zustand, Darstellung (Picking) |
| Testwerkzeuge | `tests/` | Mock-Bridge als Referenzgegenstelle, Vertragsprüfung, E2E gegen echte Bridge | Vertrag |

Regeln für den Schnitt:

- Abhängigkeiten zeigen nur nach oben in der Tabelle; die Darstellung schreibt nie in den Zustand, Verbindung und Zustand kennen keine Szene.
- Der Zustand ist der einzige Ort, der Nachrichten deutet. Darstellung und Eingabe sehen nur das Modell und wenige Signale (`unit_added`, `unit_changed`, `unit_removed`, `command_answered`).
- Koordinaten im Vertrag sind Recoil-Weltkoordinaten (Elmos, y oben, x Ost, z Süd, `dir` = `atan2(x, z)`). Die Umrechnung in Engine-Koordinaten macht nur die Darstellung; Godot übernimmt sie 1:1, Unreal bräuchte Achsentausch (z oben, linkshändig) und Skalierung. Dieser Abschnitt fehlt heute in `PROTOCOL.md`.
- Testmodus `--test-move` gehört zur Eingabe-Seite, nicht zur Darstellung: er nutzt nur Zustand und Verbindung und muss ohne Fenster (`--headless`) laufen.

## Optionen

A. **Ein Skript wie bisher.** Kein Aufwand; ein Engine-Wechsel schreibt alles neu, und Optik-Änderungen (ZKG-24) laufen durch Protokollcode. Erfüllt die Nutzervorgabe nicht.

B. **Logische Schichten im Engine-Client, Vertrag und Tests engine-neutral (Empfehlung).** Die vier Client-Teile sind getrennte Godot-Skripte mit der obigen Abhängigkeitsrichtung. Engine-neutral und wiederverwendbar sind Bridge, Vertrag und Testwerkzeuge; der Client wird bei einem Wechsel neu geschrieben, aber nach demselben Schnitt und gegen dieselbe Mock-Bridge geprüft. Verbindung und Zustand sind zusammen unter 200 Zeilen; sie in C++ oder Blueprint nachzubauen ist billiger als jede gemeinsame Laufzeitschicht.

C. **Gemeinsamer Client-Kern als eigener Prozess oder Bibliothek** (etwa Python- oder Rust-Prozess, der Zustand hält und der Anzeige nur fertige Zeichenlisten schickt; oder eine C-Bibliothek für GDExtension und Unreal). Maximale Wiederverwendung des Zustands, aber ein dritter Prozess oder eine native Bibliothek je Plattform (ADR 0003: Mac und Windows), zusätzlicher Starter, zweite Schnittstelle. Für einen Prototyp mit einem Befehl überbaut; erst sinnvoll, wenn der Zustand eigene Logik bekommt (Vorhersage, Pfadanzeige, viele Befehle), was ADR 0001 gerade ausschließt.

## Entscheidung (Vorschlag)

Option B.

- Bleibt unverändert: Bridge, Transport (ADR 0005), Vertrag v0, Mock-Bridge, `test_protocol.py`, `e2e_driver.py`.
- Neu: `PROTOCOL.md` bekommt einen Abschnitt Koordinaten und einen Abschnitt Versionierung; `client/` wird nach dem obigen Schnitt geteilt (läuft in ZKG-24); die Mock-Bridge wird zur Referenzgegenstelle für jede Anzeige: ein Anzeigeclient gilt als vertragskonform, wenn er mit `--test-move` gegen die Mock-Bridge mit Exit 0 endet.
- Versionierung: `protocol_version` bleibt eine ganze Zahl. Neue optionale Felder sind ohne Versionssprung erlaubt (Empfänger ignorieren unbekannte Felder schon heute); neue Nachrichtenarten, neue Befehlstypen, geänderte oder neue Pflichtfelder und geänderte Bedeutung erhöhen die Version (präzisiert ADR 0002). Das Feld `protocol` in `hello` ist doppelt zu `protocol_version`; es bleibt in v0 und entfällt in v1.
- Kein gemeinsamer Laufzeitkern, keine Plug-in-Schnittstelle, keine Unreal-Vorbereitung im Code. Der Wechsel wird erst konkret geplant, wenn er ansteht.

## Assets, Koordinaten, Lizenz

- Darstellung wählt das Aussehen über `defid` aus einer Zuordnungstabelle in `client/` (Godot-Ressource), mit Rückfallkörper für unbekannte `defid` und `radar`. Die Tabelle ist engine-spezifisch und wird bei einem Wechsel neu angelegt; die Schlüssel (`defid`) sind engine-neutral.
- Nur eigene Assets im Repo (ADR 0004). Zero-K-Modelle, Texturen, Karten bleiben außerhalb; ob und wie sie zur Laufzeit lokal geladen werden dürfen, hängt von deren Lizenzen ab und ist offen (eigene Task, wenn Bedarf).
- Kartengröße kommt aus `hello.map_size`; Geländehöhe liefert der Vertrag heute nicht (nur `pos.y` der Einheiten). Eine Höhenkarte wäre eine neue Nachricht, also v1.

## Risiken

- ZKG-24 legt den Schnitt parallel fest; weicht er ab (etwa Darstellung deutet Nachrichten), wird es nachträglich teurer. Abgleich beim Review von ZKG-24 gegen die Regeln oben.
- Die Mock-Bridge prüft nur, was sie nachbildet; Abweichungen der echten Bridge fängt nur `e2e_driver.py` im laufenden Match.
- Unreal-Wechsel bleibt trotz Schnitt ein Neubau des Clients (Schätzung: Verbindung, Zustand, Eingabe klein; Darstellung und Assets der Hauptaufwand). Der Schnitt senkt das Risiko, nicht den Darstellungsaufwand.
- Pre-Mortem (Niveau leicht, kurz): In einem Monat gescheitert, weil eine Abstraktionsschicht für mehrere Engines gebaut wurde, die nie gebraucht wurde; oder weil der Vertrag Godot-Annahmen (Achsen, Einheiten) stillschweigend übernommen hat. Gegenmittel: Option B und der Koordinatenabschnitt.

## Folgetasks

1. Vertrag ergänzen: Abschnitte Koordinaten und Versionierung in `protocol/PROTOCOL.md`, Hinweis auf entfallendes `hello.protocol` in v1 (Backend oder Architekt, klein, ohne Codeänderung).
2. Review von ZKG-24 gegen den Schnitt dieses ADR (Abhängigkeitsrichtung, Zustand ohne Szene, `--test-move` headless).
3. Konformitätsprüfung festschreiben: `tests/README.md` und `test_protocol.py` nennen `--test-move` gegen die Mock-Bridge als Abnahme für jeden Anzeigeclient; Client-Pfad und Binary über Umgebung, nicht Godot-fest (Backend, klein).

Nicht als Task: Unreal-Client, gemeinsamer Kern, Asset-Import aus Zero-K.
