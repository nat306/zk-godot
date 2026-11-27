# Commanderwahl (`commander_select`)

## Zweck

Vor Spielbeginn den eigenen Commander wählen. Ohne Wahl stellt Zero-K den Strike-Trainer auf.

## Vorlage

`LuaUI/Widgets/init_startup_info_selector.lua` mit `LuaUI/Configs/startup_info_selector.lua`, Zero-K v1.14.10.3.

## Funktion

- Sichtbar, solange die Bridge `commanders` mit `open` = true meldet (Spieler, vor Spielbeginn, kein fester Commander, keine Mission); mit Spielbeginn verschwindet es.
- One tile per option: picture, role sign, name. The faint tick shows the default, the green one the choice confirmed by the game rules.
- Klick auf eine Kachel wählt (`api.intents.choose_commander`) und klappt das Fenster ein. Das Kreuz klappt ohne Wahl ein. Die Kachel am rechten Rand öffnet es wieder; neu wählen ist bis Spielbeginn möglich.
- Without graphics (headless) the tile shows the role sign instead of the picture, unless the foreign assets provide a build picture.

## Abweichung

- Zero-K chassis pictures only from the converted foreign assets (the widget in the repository holds no picture, W9), else model pictures of the client.
- Keine Modul-Tooltips (`showModules`, im Original aus) und kein Ausblenden der Trainer ab fünf Möglichkeiten (`hideTrainers`, im Original aus).
- Keine Kamerafahrt zum Startplatz beim Schließen, keine Aktionstaste.
- Das Zeitfenster vor Spielbeginn bestimmt das Startskript (`GameStartDelay`), nicht das Widget.
