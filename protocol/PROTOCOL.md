# Bridge-Vertrag v0

Status: Entwurf. `protocol_version` ist 0.

## Transport

Offen (TCP oder UDP); die Entscheidung fällt nach ZKG-5. Der Vertrag beschreibt nur die Nachrichten.
Nur Loopback: Bridge und Client binden und verbinden ausschließlich 127.0.0.1. Keine Credentials, keine Authentifizierung im Protokoll.

## Format

Eine Nachricht ist ein JSON-Objekt je Zeile (UTF-8, Zeilenende `\n`). Jede Nachricht hat `protocol_version` (Zahl) und `msg` (Nachrichtenart).

## Nachrichten Bridge an Client

- `hello`: `protocol` (Zahl), `engine` (String), `game` (String), `map` (String). Erste Nachricht.
- `snapshot`: `frame` (Ganzzahl), `units` (Liste). Einheit: `id`, `defid`, `team`, `pos` ([x,y,z]), `dir` (Zahl, Blickrichtung), `visibility` (`own`, `ally`, `enemy`, `radar`).
- `unit_created`: `frame`, `unit` (wie Einheit im Snapshot).
- `unit_removed`: `frame`, `id`.
- `status`: `text`.
- `error`: `code`, `text`; optional `command_id`, wenn er sich auf einen Befehl bezieht.

## Nachrichten Client an Bridge

- `command`: `id` (eindeutig je Client), `seq` (aufsteigend), `type` (nur `move`), `unit` (Einheiten-ID), `target` ([x,y,z]).

## Regeln

- Erlaubt ist nur `move` für eigene Einheiten (`visibility` = `own`). Alles andere beantwortet die Bridge mit `error`.
- Die Bridge validiert jeden Befehl; der Client gilt als nicht vertrauenswürdig.
- Unbekannte Felder werden ignoriert; eine andere `protocol_version` führt zu `error`.

## Beispiele

Siehe `examples/`.
