# ADR 0002: Umfang Phase 0/1

Status: angenommen, Umfang erweitert für das erste Bot-Spiel (Protokoll v1, ZKG-59). Präzisiert durch ADR 0008 (Versionierung).

## Kontext

Phase 0 und 1 umfassten zunächst genau einen Befehl (`move`, Vertrag v0). Der Nutzer will ein erstes Spiel gegen Bots auf Red Comet im Godot-Fenster, ohne Lobby.

## Entscheidung

Der Umfang ist ein spielbares 1v1 gegen eine Bot-KI mit Vertrag **v1** ([protocol/PROTOCOL.md](../../protocol/PROTOCOL.md)):

- Befehle für eine Auswahl mehrerer eigener Einheiten: `move`, `fight`, `patrol`, `attack` (Einheit oder Boden), `stop`, `repair`, `build` (Bauplatz, Ausrichtung, Metallpunkte), `factory` (Warteschlange: hinzufügen, entfernen, vorn einreihen, Mengen).
- Zustand: Katalog der Einheiten- und Waffentypen samt Menüplätzen, Metallpunkte, eigene Ressourcen, sichtgefilterte Einheiten (eigen, verbündet, Gegner in Sicht, Radar) mit Leben und Baufortschritt, eigene Fabrik-Warteschlangen, Spielphase und Spielende.
- Effekte nur als Ereignisse Mündungsfeuer und Einschlag; keine Geschossbahnen. Einschläge eigener Waffen bleiben auch im Nebel sichtbar.
- Der Rechtsklick wird Befehl. Die Kameraführung per Ziehen zieht auf mittlere Taste bzw. Trackpad um (Umsetzung im Client).
- Der Gegner darf alle Fabriken nutzen; Godot stellt Einheiten ohne Modell mit Ersatzkörpern dar.

Weiter nicht Teil: Lobby und Mehrspieler-Komfort, Minimap, Gruppen, Tastenbelegungen über die Menüs hinaus, Einheitenzustände (Feuer- und Bewegungsmodus, Tarnung, An/Aus), Wracks und Reclaim, Commanderwahl, Chat, Geschossbahnen.

## Grenzen

- ADR 0001: Recoil simuliert allein; die Bridge bleibt unsynced LuaUI, kein synced Zero-K-Code wird geändert oder ergänzt.
- Sicht: Die Bridge sendet nichts, was der Spieler im Zero-K-Fenster nicht sähe (Sichtregeln in `protocol/PROTOCOL.md`). Für Widgets gesperrte Projektil-Abfragen und ihre ungesperrten Umgehungen werden nicht genutzt.
- Die Bridge validiert jeden Befehl; der Client bleibt nicht vertrauenswürdig.

## Folgen

- `protocol_version` ist 1; v1 ist zu v0 nicht kompatibel, Bridge und Client werden gemeinsam ausgeliefert. Der Konformitätstest `--test-move` wird durch einen Spieltest gegen die Mock-Bridge ersetzt ([tests/README.md](../../tests/README.md)).
- Mehr Daten je Takt erhöhen Lua-Zeit und Datenmenge; die Bridge darf die Snapshot-Rate bei vielen Einheiten senken.
- Der Umfang zieht einen Teil von Etappe 3 vor Etappe 2; `docs/phasenplan.md` wird nachgezogen.
- Weitere Befehle oder Nachrichten brauchen eine neue Protokollversion.
