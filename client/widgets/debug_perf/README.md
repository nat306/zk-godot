# debug_perf

## Zweck

Die Leistung des Clients messen.

## Vorlage

`LuaUI/Widgets/dbg_widget_profiler_new.lua` (Zero-K v1.14.10.3, dort standardmäßig aus) als nächstes Gegenstück.

## Funktion

Inventur (in der Ablage des Teams, nicht im Repo): `docs/inventur/abdeckung.tsv`, Zeile `dbg_widget_profiler_new.lua`. Die Vorlage ist dort nicht gelesen (Standard aus); einen Abschnitt in den Gruppendateien hat sie nicht.

Je Sekunde eine Log-Zeile `perf: fps=… worst_ms=… units=… snapshot_age_ms=…`, auch bei verborgener Anzeige. Die Aktion `debug_perf.toggle` (Standard Ctrl+Shift+B; B gehoert in Zero-K dem Fabrikreiter) blendet oben rechts unter der Statusanzeige Bildrate und längstes Bild ein und aus; anfangs aus. Rechte: `zustand`. Ist das Widget abgeschaltet, entfällt auch die Log-Zeile.

## Abweichung

Die Vorlage misst Zeit und Speicher je Lua-Widget; das fehlt hier ganz. Gemessen wird nur der Client als Ganzes.
