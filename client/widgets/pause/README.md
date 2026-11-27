# Pause (`pause`)

## Zweck

Die Partie ohne Zero-K-Fenster anhalten und weiterlaufen lassen und die Pause sichtbar machen.

## Vorlage

`LuaUI/Widgets/gui_pausescreen.lua`, Taste aus `LuaUI/Configs/zk_keys.lua`, Zero-K v1.14.10.3.

## Funktion

- Tile left of the game clock (the [menu button](../menu/README.md) is on its right), visible to players in a running game: a click pauses or resumes (`api.intents.set_paused`).
- Taste Pause (Aktion `pause` im Kern, `input/controls.gd`), umbelegbar wie jede Aktion; der Hinweistext der Kachel nennt die Belegung.
- Banner im oberen Drittel, solange die Bridge `game` mit `paused` = true meldet, auch für Zuschauer; Klick darauf lässt weiterlaufen (nicht für Zuschauer).
- Angezeigt wird nur der gemeldete Stand, nie der gesendete Wunsch. Befehle bleiben während der Pause möglich.

## Abweichung

- Ein ruhiges Banner ohne Abdunkeln, Logo und Einblendung des Originals.
- Zusätzlich die Kachel, weil Mac-Tastaturen keine Pause-Taste haben.
