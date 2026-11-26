# ADR 0005: Transport TCP auf 127.0.0.1

Status: angenommen (26.11.2026, ZKG-5)

## Entscheidung

Das Widget verbindet sich per TCP mit dem Godot-Prozess, der auf 127.0.0.1 lauscht (Godot `TCPServer`). Das Widget übergibt `"127.0.0.1"` als Literal. Nachrichten sind JSON, eine pro Zeile, in beide Richtungen (Zustand hin, `command` zurück).

## Gründe

- `TCPAllowConnect` steht im Recoil-Fork per Default auf `*`; keine Änderung der springsettings.cfg nötig.
- `UDPAllowConnect` ist per Default leer und nur über die Config freischaltbar.
- Befehle brauchen verlässliche Reihenfolge; TCP liefert sie.

Quelle: docs/research/ZKG-5-socket-widget.md, Fork-Branch macos/2026.07.04. Ein echter Connect auf dem Mac ist noch ungetestet.

## Folgen

- Protokoll bleibt transportneutral. Fällt TCP im Test durch, gilt als Rückfall die Dateiübergabe (Widget schreibt Snapshot-Datei).
- Eigene Widgets lädt Zero-K nur mit Eintrag "Local Widgets Config" in `LuaUI/Config/ZK_data.lua`; `disable_local_widgets` kann sie sperren (Format: docs/m1-smoke-test.md, auf Linux headless belegt).
