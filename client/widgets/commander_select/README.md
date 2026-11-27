# Commanderwahl (`commander_select`)

## Zweck

Vor Spielbeginn den eigenen Commander wählen. Ohne Wahl stellt Zero-K den Strike-Trainer auf.

## Vorlage

`LuaUI/Widgets/init_startup_info_selector.lua` mit `LuaUI/Configs/startup_info_selector.lua`, Zero-K v1.14.10.3.

## Funktion

- Sichtbar, solange die Bridge `commanders` mit `open` = true meldet (Spieler, vor Spielbeginn, kein fester Commander, keine Mission); mit Spielbeginn verschwindet es.
- Eine Kachel je Möglichkeit: Modellbild, Rollenzeichen, Name. Der blasse Haken zeigt die Vorgabe, der grüne die von den Spielregeln bestätigte Wahl.
- Klick auf eine Kachel wählt (`api.intents.choose_commander`) und klappt das Fenster ein. Das Kreuz klappt ohne Wahl ein. Die Kachel am rechten Rand öffnet es wieder; neu wählen ist bis Spielbeginn möglich.
- Ohne Grafik (headless) zeigt die Kachel das Rollenzeichen statt des Modellbilds.

## Abweichung

- Modellbilder des Clients statt der Chassis-Bilder von Zero-K (W9).
- Keine Modul-Tooltips (`showModules`, im Original aus) und kein Ausblenden der Trainer ab fünf Möglichkeiten (`hideTrainers`, im Original aus).
- Keine Kamerafahrt zum Startplatz beim Schließen, keine Aktionstaste.
- Das Zeitfenster vor Spielbeginn bestimmt das Startskript (`GameStartDelay`), nicht das Widget.
