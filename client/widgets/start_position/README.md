# Startposition (`start_position`)

## Zweck

Vor Spielbeginn die Startposition ohne Zero-K-Fenster wählen, wenn die Partie sie verlangt.

## Vorlage

`LuaUI/Widgets/minimap_startbox_new.lua`, Zero-K v1.14.10.3.

## Funktion

- Sichtbar, solange die Bridge `startbox` mit `open` = true meldet; mit Spielbeginn verschwindet alles.
- In der Welt: Rand der erlaubten Fläche, Ringe an den empfohlenen Punkten, grüner Ring mit Mast an der von den Spielregeln bestätigten Stelle (`api.world`).
- Linksklick auf den Boden (Kern, `input/controls.gd`) sendet die Stelle; erneuter Klick wählt neu. Außerhalb der Fläche ändert das Spiel nichts.
- Der Hinweis am oberen Rand fordert zur Wahl auf und zeigt nach der Bestätigung den Haken. Zuschauer sehen nur die Fläche.

## Abweichung

- Keine Markierungen auf der Minimap und keine Wahl über die Minimap; Linien in einer Farbe statt gefüllter Flächen je Seite.
- Eigene Gestaltung des Hinweises; ein Klick außerhalb der Fläche bekommt keine eigene Meldung.
