## Zweck

Uebersicht ueber die ganze Karte oben links im Stil «Glas» (wahlweise unten rechts): sehen, wo etwas steht, die Kamera dorthin bringen und von dort befehlen.

## ZK-Vorlage

`LuaUI/Widgets/gui_chili_minimap.lua`, Zero-K v1.14.10.3 (Chili Minimap), Lage unten rechts aus `LuaUI/Widgets/gui_hud_presets.lua` (`SetupMinimapRightPreset`, Zeilen 924 bis 1023); Zeichnen und Mausbefehle liefert in Zero-K die Engine.

## Funktionen

- Karte mit Norden oben im Seitenverhaeltnis der Karte (hoechstens 223 x 180); Kartenbild aus `assets-extern`, ohne Assets eine ruhige Flaeche.
- Einheiten als Punkte in der Teamfarbe der Welt, Commander groesser, ausgewaehlte weiss umrandet; Radarkontakte als hohler Kreis.
- Kamerarahmen: die vier Bildecken auf Hoehe des Blickpunkts, am Kartenrand abgeschnitten.
- Linksklick oder mittlere Taste, auch gezogen: Kamera dorthin (bei weitem Zoom wie in der Welt zur Mitte hin begrenzt).
- Rechtsklick (rechte Taste oder zwei Finger) mit Auswahl: dieselben Regeln wie in der Welt ([Rechtsklick](../../README.md#rechtsklick): angreifen, bewachen, reparieren, zurueckgewinnen, Metallextraktor, sonst fahren); Shift haengt an. Laeuft eine Zielwahl oder Platzierung, bricht er sie ab.
- Bei Zielwahl gilt der Linksklick dem Befehl (Boden oder Einheit), bei Platzierung setzt er das Gebaeude; Shift haelt den Modus.
- Neu gezeichnet wird hoechstens zehnmal je Sekunde und nur nach Aenderungen, der Rahmen nur bei bewegter Kamera. Ab 2000 Einheiten wird der Abstand groesser (50 us je Einheit: 5000 alle 0,25 s, ab 20000 jede Sekunde); eine geaenderte Auswahl erscheint sofort.
- Nebel, sobald die Bridge ein Sichtraster liefert (Entwurf Fog of War, ZKG-105): in Sicht unveraendert, erkundet ohne Sicht etwa 45 % dunkler und entsaettigt, unbekannt etwa 65 % dunkler und leicht blaugrau, Radar ohne Sicht blass gruen, eigener Stoersender blass rot; helle Linie an der Sichtgrenze, blaue an der Radargrenze. Verdunkelt wird nur die Karte, Einheiten, Radarkontakte und Kamerarahmen liegen darueber. Ohne Raster (alte Bridge, noch kein volles Raster, getrennt) bleibt die Karte unveraendert.
- Knopf mit Auge rechts neben der Minimap, nur mit Raster: Nebel der Minimap aus und an. Gespeichert als Einstellung `minimap.nebel`, ab Werk an. Ist der Nebel global aus (Ctrl+L), zeigt auch die Minimap keinen und das Auge ist durchgestrichen; ein Klick schaltet dann beide wieder an.
- Knopf mit zwei Pfeilen daneben unten: Minimap unten rechts oder oben links. Gespeichert als Einstellung `minimap.rechts` (ab Werk aus). Rechts stehen beide Knöpfe links neben der Karte, und das Auswahlfenster wird kleiner, wenn es sonst darunter läge (`api.menu.corner`).
- Helligkeit des Nebels und „erkundet“ (`fog.helligkeit`, `fog.erkundet`, siehe [client](../../README.md)) gelten auch hier.
- Rechte `zustand`, `absichten`, `bilder` (Kartenbild aus dem lokalen Spiel).

## Abweichungen

- Ab Werk oben links wie im bestaetigten HUD-Entwurf; Zero-K legt die Minimap in der Voreinstellung unten rechts ab (`gui_hud_presets.lua:1489-1555`). Rechts ordnet nur die Minimap um, nicht die uebrigen Fenster; die Groesse ist nicht einstellbar.
- Statt einer Knopfleiste nur Nebel- und Lageknopf: Ansichten (Hoehe, Begehbarkeit, Wirtschaft), Rueckzugsorte, Faehre, Marken und letzte Meldung fehlen, weil die Funktionen dahinter noch fehlen.
- Sicht und Radar kommen aus dem Raster der Engine (Zellen von mindestens 64 Elmos), keine Reichweitenkreise; der neue Stand springt, ohne Ueberblendung.
- Keine Befehlslinien durch Ziehen auf der Minimap (in Zero-K nur mit `MiniMapFullProxy`), keine Wegpunkte, Pings oder Zeichnungen.
- Punkte statt Einheitensymbolen; Metallpunkte nur, soweit sie im Kartenbild gemalt sind.
- Bei Platzierung zeigt die Welt die Vorschau nicht am Punkt der Minimap, und der Klick setzt immer ein einzelnes Gebaeude.
