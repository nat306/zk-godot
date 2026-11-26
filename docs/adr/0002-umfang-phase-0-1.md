# ADR 0002: Umfang Phase 0/1

Status: angenommen

## Entscheidung

Phase 0 und 1 umfassen Bridge-Vertrag, Zustandsübertragung (hello, snapshot, unit_created/removed), Darstellung der Einheiten in Godot und genau einen Befehl: `move` für eigene Einheiten. Weitere Befehle, Bauen, Kampfsteuerung und Mehrspieler-Komfort sind nicht Teil dieser Phasen.

## Folgen

Der Vertrag bleibt klein und prüfbar; Erweiterungen brauchen eine neue Protokollversion.
