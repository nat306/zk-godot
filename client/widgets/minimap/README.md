## Zweck

Overview of the whole map at the top left in the "glass" style (optionally at the bottom right): see where things are, move the camera there and give commands from there.

## ZK-Vorlage

`LuaUI/Widgets/gui_chili_minimap.lua`, Zero-K v1.14.10.3 (Chili Minimap), bottom right position from `LuaUI/Widgets/gui_hud_presets.lua` (`SetupMinimapRightPreset`, lines 924 to 1023); in Zero-K the engine provides drawing and mouse commands.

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
- Button with two arrows beside the map at the bottom: minimap at the bottom right or top left. Stored as setting `minimap.on_right` (off by default). On the right both buttons sit left of the map, and the selection panel shrinks if it would otherwise lie below it (`api.menu.corner`).
- Helligkeit des Nebels und „erkundet“ (`fog.helligkeit`, `fog.erkundet`, siehe [client](../../README.md)) gelten auch hier.
- Rechte `zustand`, `absichten`, `bilder` (Kartenbild aus dem lokalen Spiel).

## Abweichungen

- At the top left by default as in the confirmed HUD design; Zero-K puts the minimap at the bottom right in its preset (`gui_hud_presets.lua:1489-1555`). The right position moves only the minimap, not the other panels; the size cannot be changed.
- Instead of a button bar only the fog and position buttons: views (height, passability, economy), retreat zones, ferry, markers and last message are missing because the functions behind them are still missing.
- Sicht und Radar kommen aus dem Raster der Engine (Zellen von mindestens 64 Elmos), keine Reichweitenkreise; der neue Stand springt, ohne Ueberblendung.
- Keine Befehlslinien durch Ziehen auf der Minimap (in Zero-K nur mit `MiniMapFullProxy`), keine Wegpunkte, Pings oder Zeichnungen.
- Punkte statt Einheitensymbolen; Metallpunkte nur, soweit sie im Kartenbild gemalt sind.
- Bei Platzierung zeigt die Welt die Vorschau nicht am Punkt der Minimap, und der Klick setzt immer ein einzelnes Gebaeude.
