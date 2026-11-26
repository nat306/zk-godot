# game_end

## Zweck

Das Ergebnis der Partie zeigen.

## Vorlage

`LuaUI/Widgets/gui_chili_endgamewindow.lua` (Zero-K v1.14.10.3).

## Funktion

Bei Phase `over` dunkelt das Bild ab und eine Karte nennt Sieg, Niederlage, Unentschieden oder Spielende mit Zeichen; sie blendet in gut einer halben Sekunde ein. Die Maus geht durch, die Kamera bleibt bedienbar. Das Bild liegt mit `z_index` 1 über der übrigen Oberfläche. Rechte: `zustand`. Keine Tasten, keine Einstellungen.

## Abweichung

Es fehlen gegenüber der Vorlage:

- Knopf zum Verlassen (Beenden, zurück zur Lobby).
- Auszeichnungen, Statistikverlauf (`gui_chili_endgraph.lua`) und APM.
- Sieg durch Untätigkeit (`gui_chili_inactivity_win.lua`).
