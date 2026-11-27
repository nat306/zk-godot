# Pause (`pause`)

## Zweck

Die Partie ohne Zero-K-Fenster anhalten und weiterlaufen lassen und die Pause sichtbar machen.

## Vorlage

`LuaUI/Widgets/gui_pausescreen.lua`, Taste aus `LuaUI/Configs/zk_keys.lua`, Zero-K v1.14.10.3.

## Funktion

- Kachel links neben der Spieluhr (rechts davon der [Menüknopf](../menu/README.md)), sichtbar in der laufenden Partie für Spieler: Klick hält an oder lässt weiterlaufen (`api.intents.set_paused`).
- Taste Pause (Aktion `pause` im Kern, `input/controls.gd`), umbelegbar wie jede Aktion; der Hinweistext der Kachel nennt die Belegung.
- Banner im oberen Drittel, solange die Bridge `game` mit `paused` = true meldet, auch für Zuschauer; Klick darauf lässt weiterlaufen (nicht für Zuschauer).
- Angezeigt wird nur der gemeldete Stand, nie der gesendete Wunsch. Befehle bleiben während der Pause möglich.

## Abweichung

- Ein ruhiges Banner ohne Abdunkeln, Logo und Einblendung des Originals.
- Zusätzlich die Kachel, weil Mac-Tastaturen keine Pause-Taste haben.
