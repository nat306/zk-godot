# Bridge-Vertrag v0

Status: Entwurf. `protocol_version` ist 0.

## Transport

TCP (ADR 0005): der Client lauscht auf Port 47800, die Bridge verbindet.
Nur Loopback: Bridge und Client binden und verbinden ausschließlich 127.0.0.1. Keine Credentials, keine Authentifizierung im Protokoll.

## Format

Eine Nachricht ist ein JSON-Objekt je Zeile (UTF-8, Zeilenende `\n`). Jede Nachricht hat `protocol_version` (Zahl) und `msg` (Nachrichtenart).

## Nachrichten Bridge an Client

- `hello`: `protocol` (Zahl), `engine` (String), `game` (String), `map` (String); optional `map_size` ([x,z]). Erste Nachricht.
- `snapshot`: `frame` (Ganzzahl), `units` (Liste, vollständiger Sichtstand, etwa 10 je Sekunde). Einheit: `id`, `defid`, `team`, `pos` ([x,y,z]), `dir` (Zahl, Blickrichtung), `visibility` (`own`, `ally`, `enemy`, `radar`).
  - `dir` ist in Radiant, `atan2(x, z)` der Blickrichtung. `visibility` = `radar` ist anonym: `defid` "", `team` -1, `dir` 0, `pos` mit dem Radarfehler der Engine.
- `unit_created`: `frame`, `unit` (wie Einheit im Snapshot). Die Einheit kommt in die Sicht des Clients (gebaut oder aufgedeckt).
- `unit_removed`: `frame`, `id`. Die Einheit verlässt die Sicht (zerstört oder verdeckt; der Grund wird nicht genannt).
- `status`: `text`; optional `frame`, `command_id`. Angenommener Befehl: `text` = `accepted` mit `command_id`.
- `error`: `code`, `text`; optional `command_id`, wenn er sich auf einen Befehl bezieht.

## Nachrichten Client an Bridge

- `command`: `id` (eindeutig je Client), `seq` (aufsteigend), `type` (nur `move`), `unit` (Einheiten-ID), `target` ([x,y,z]).

## Regeln

- Erlaubt ist nur `move` für eigene Einheiten (`visibility` = `own`). Alles andere beantwortet die Bridge mit `error`.
- Die Bridge validiert jeden Befehl; der Client gilt als nicht vertrauenswürdig. Jede Zeile erhält genau eine Antwort (`status` oder `error`).
- Unbekannte Felder werden ignoriert; eine andere `protocol_version` führt zu `error`.
- `id`: 1 bis 64 Zeichen aus `A-Z a-z 0-9 _ . : -`. `seq`: Ganzzahl ab 1, streng aufsteigend je Verbindung. Die Bridge merkt sich die letzten 4096 `id`. Ein Befehl mit gültiger `id` und `seq` verbraucht beide, auch wenn er danach abgelehnt wird.
- `target`: drei endliche Zahlen, x und z innerhalb der Karte; die Bridge ersetzt y durch die Geländehöhe.
- `accepted` heißt: an die Engine übergeben, nicht ausgeführt. Den Erfolg zeigen die Snapshots.
- Eine Client-Zeile ist höchstens 4096 Bytes lang, sonst `error` und Trennung.
- Hängt der Client, lässt die Bridge Snapshots aus; der nächste enthält wieder den vollen Stand.

## Fehlercodes

Prüfreihenfolge: `bad_json`, `bad_version`, `bad_message`, `bad_id`, `duplicate_id`, `bad_seq`, `bad_type`, `bad_unit`, `bad_target`, `not_own_unit` (fremd, unsichtbar und nicht vorhanden sind nicht unterscheidbar), `order_rejected`. Dazu `line_too_long` und `internal`.

## Beispiele

Siehe `examples/`.
