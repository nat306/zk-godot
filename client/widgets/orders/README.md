# orders

## Zweck

Unterer Teil des Befehlsmenüs unten links: Befehle der Auswahl und ihre Zustände. Reiter und Bauraster zeigt [build_menu](../build_menu/README.md) im selben Fenster.

## Vorlage

`LuaUI/Widgets/gui_chili_integral_menu.lua`, `LuaUI/Configs/zk_keys.lua` (Zero-K v1.14.10.3).

## Funktion

Inventur (in der Ablage des Teams, nicht im Repo): `docs/inventur/gruppe-3-bau-befehlsmenue.md`, Abschnitt «Chili Integral Menu».

Sichtbar, solange eigene Einheiten gewählt sind und befohlen werden darf. Die Befehle stehen im Reiter «Befehle», die Zustände in jedem Reiter. Beschriftet sind nur die Tasten; Name, Wert und Taste stehen im Hinweis.

- Befehle links, Raster 6 x 3: Bewegen, Kampfmarsch, Patrouille, Angriff, Reparieren, Halt (Zielbefehle warten auf einen Klick, der laufende leuchtet) und Sofortbefehle aus dem Befehlskatalog der Bridge (`command_descs`, mit Kurznamen). Plätze wie Zero-K: Gruppen ab Platz 1, 7 und 13. Klick mit Shift hängt an, Alt, Ctrl und die rechte Taste gehen an den Befehl. Gehaltene Leertaste oder Meta reiht vorn ein wie in der Welt (Zero-K „CommandInsert“): Sofortbefehle gehen mit `meta` raus, Halt wird vorn eingereiht statt die Warteschlange zu leeren, bei Zielbefehlen zählt die Taste beim Klick aufs Ziel. Zustandsknöpfe setzen immer sofort; die Zustandstasten reagieren mit Leertaste ebenso, mit Meta nicht. Gesperrte Befehle sind grau.
- Zustände rechts, 4 x 3 von oben nach unten und von rechts nach links, höchstens 12: Symbol, ein Punkt je Wert (der geltende leuchtet), Taste (`^` heißt Ctrl). Bei gemischter Auswahl sind Symbol und Punkte gelb, gezeigt wird der Wert, den die Bridge meldet. Linksklick: nächster Wert, Rechtsklick: voriger. Gesendet wird der absolute Wert; bis die Bridge ihn meldet (längstens eine Sekunde, bis zum Wechsel der Auswahl), zählt der nächste Druck vom gesendeten Wert weiter. Führt ein weiterer Druck zum Ausgangswert zurück, gilt dieser erst als gemeldet, nachdem die Bridge zwischendurch etwas anderes gemeldet hat. Angezeigt wird immer der gemeldete.
- Tasten: K Tarnen, H Bewegungsverhalten, Ctrl+R Wiederholen, Ctrl+Q Priorität, O Ein/Aus. Sie gelten nur, solange die Auswahl den Zustand hat. Die Tasten der Grundbefehle gehören dem Kern.

Rechte: `zustand` (Auswahl, Befehlskatalog), `absichten` (`start_order`, `cmd`, `set_state`). Keine Einstellungen.

## Abweichung

- Eigene gezeichnete Symbole statt der Bilder je Zustandswert.
- Zustände in der Reihenfolge der Bridge (Zero-K hat feste Plätze).
- Ab Werk ausgeblendet wie in Zero-K: die Befehle Area Attack, Area Terra Mex, Cancel Target, Disembark, Exclude Pad, Guard, Set Target, Wait und die Zustände Auswahlrang, Transporter rufen, Formationsrang, Unit AI, Overkill-Vermeidung, Feuern auf Schilde (`integral_menu_culling.lua`). Allow Attack Commands, Global Build und Kill Captured blendet Zero-K ebenfalls aus, sie werden noch gezeigt.
- The formation rank button (Lowest to High; left click next value, right click previous) appears with the setting `formation_rank=true` under `[orders]` in `user://widgets.cfg` (default off, as in Zero-K).
- Aktionsnamen, die in `zk_keys.lua` nicht vorkommen (Plätze und Symbole in `layout.gd`), sind ungeprüft: Unbekanntes steht hinten und bekommt ein allgemeines Symbol.

Es fehlen gegenüber der Vorlage:

- Befehle mit Ziel aus dem Katalog (Spezialwaffe, Springen, Mex-Gebiet, Zurückholen, Beladen und weitere): die api kann nur die sechs Grundbefehle mit Zielwahl beginnen.
- Taste N für das Feuerverhalten (N ist der Einheiten-Reiter), die übrigen Zustandstasten und Tasten für Sofortbefehle.
- Widget-Befehle, die die Bridge nicht meldet; Einstellungen zur Sichtbarkeit je Befehl und Zustand, vereinfachte oder volle Zustandsgröße, Meta+Klick zur Tastenbelegung.
