# game_end

## Zweck

Das Ergebnis der Partie zeigen.

## Vorlage

`LuaUI/Widgets/gui_chili_endgamewindow.lua` (Zero-K v1.14.10.3).

## Funktion

Inventur (in der Ablage des Teams, nicht im Repo): `docs/inventur/gruppe-5-wirtschaft-info-minimap.md`, Abschnitt «Nachtrag ZKG-77 m12», Zeilen «Chili EndGame Window», «EndGame Stats» und «Chili Inactivity Win».

Bei Phase `over` dunkelt das Bild ab und eine Karte nennt Sieg, Niederlage, Unentschieden oder Spielende mit Zeichen; sie blendet in gut einer halben Sekunde ein. Außerhalb des Knopfs geht die Maus durch, die Kamera bleibt bedienbar. Der Knopf mit der Tür (Hinweis «Beenden») beendet den Godot-Client ohne Rückfrage (`api.intents.quit`; Vorlage «Exit to Lobby», Zeilen 498 bis 512). Das Bild liegt mit `z_index` 1 über der übrigen Oberfläche. Rechte: `zustand`, `absichten`. Keine Tasten, keine Einstellungen.

## Abweichung

Es fehlen gegenüber der Vorlage:

- Zurück zur Lobby (hier beendet der Knopf den Client).
- Auszeichnungen, Statistikverlauf (`gui_chili_endgraph.lua`) und APM.
- Sieg durch Untätigkeit (`gui_chili_inactivity_win.lua`).
