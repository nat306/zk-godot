# orders

## Zweck

Unterer Teil des Befehlsmenüs unten links: Befehle der Auswahl und ihre Zustände. Reiter und Bauraster zeigt [build_menu](../build_menu/README.md) im selben Fenster.

## Vorlage

`LuaUI/Widgets/gui_chili_integral_menu.lua`, `LuaUI/Configs/zk_keys.lua` (Zero-K v1.14.10.3).

## Funktion

Inventur (in der Ablage des Teams, nicht im Repo): `docs/inventur/gruppe-3-bau-befehlsmenue.md`, Abschnitt «Chili Integral Menu».

Sichtbar, solange eigene Einheiten gewählt sind und befohlen werden darf. Die Befehle stehen im Reiter «Befehle», die Zustände in jedem Reiter. Beschriftet sind nur die Tasten; Name, Wert und Taste stehen im Hinweis.

With converted foreign assets, commands and state values show the original Zero-K icons (`LuaUI/Images/commands/`, commands in the `bold` style, states per value from `states/`); `widgets/shared/command_pictures.gd` maps actions to pictures (modelled on `LuaUI/Configs/integral_menu_config.lua`). Without the folder, with `--no-assets`, for an unknown action, a rejected file or a different number of values, the drawn symbol or the short name stays.

- Befehle links, Raster 6 x 3: Bewegen, Kampfmarsch, Patrouille, Angriff, Reparieren, Halt (Zielbefehle warten auf einen Klick, der laufende leuchtet) und Sofortbefehle aus dem Befehlskatalog der Bridge (`command_descs`, mit Kurznamen). Plätze wie Zero-K: Gruppen ab Platz 1, 7 und 13. Klick mit Shift hängt an, Alt, Ctrl und die rechte Taste gehen an den Befehl. Gehaltene Leertaste oder Meta reiht vorn ein wie in der Welt (Zero-K „CommandInsert“): Sofortbefehle gehen mit `meta` raus, Halt wird vorn eingereiht statt die Warteschlange zu leeren, bei Zielbefehlen zählt die Taste beim Klick aufs Ziel. Zustandsknöpfe setzen immer sofort; die Zustandstasten reagieren mit Leertaste ebenso, mit Meta nicht. Gesperrte Befehle sind grau.
- States on the right, 4 x 3 from top to bottom and right to left, at most 12: symbol or original picture, one dot per value (the current one lit), key (`^` means Ctrl). With a mixed selection symbol and dots are yellow (with an original picture border and dots), and the value reported by the bridge is shown. Left click: next value, right click: previous one. The absolute value is sent; until the bridge reports it (at most one second, or until the selection changes), the next press counts on from the sent value. If a further press leads back to the initial value, that one only counts as reported after the bridge reported something else in between. The display always shows the reported value.
- Tasten: K Tarnen, H Bewegungsverhalten, Ctrl+R Wiederholen, Ctrl+Q Priorität, O Ein/Aus. Sie gelten nur, solange die Auswahl den Zustand hat. Die Tasten der Grundbefehle gehören dem Kern.

Rights: `zustand` (selection, command catalog), `absichten` (`start_order`, `cmd`, `set_state`), `bilder` (command icons). No settings.

## Abweichung

- Without foreign assets: own drawn symbols instead of one picture per state value.
- Zustände in der Reihenfolge der Bridge (Zero-K hat feste Plätze).
- Ab Werk ausgeblendet wie in Zero-K: die Befehle Area Attack, Area Terra Mex, Cancel Target, Disembark, Exclude Pad, Guard, Set Target, Wait und die Zustände Auswahlrang, Transporter rufen, Formationsrang, Unit AI, Overkill-Vermeidung, Feuern auf Schilde (`integral_menu_culling.lua`). Allow Attack Commands, Global Build und Kill Captured blendet Zero-K ebenfalls aus, sie werden noch gezeigt.
- The formation rank button (Lowest to High; left click next value, right click previous) appears with the setting `formation_rank=true` under `[orders]` in `user://widgets.cfg` (default off, as in Zero-K).
- Aktionsnamen, die in `zk_keys.lua` nicht vorkommen (Plätze und Symbole in `layout.gd`), sind ungeprüft: Unbekanntes steht hinten und bekommt ein allgemeines Symbol.

Es fehlen gegenüber der Vorlage:

- Befehle mit Ziel aus dem Katalog (Spezialwaffe, Springen, Mex-Gebiet, Zurückholen, Beladen und weitere): die api kann nur die sechs Grundbefehle mit Zielwahl beginnen.
- Taste N für das Feuerverhalten (N ist der Einheiten-Reiter), die übrigen Zustandstasten und Tasten für Sofortbefehle.
- Widget-Befehle, die die Bridge nicht meldet; Einstellungen zur Sichtbarkeit je Befehl und Zustand, vereinfachte oder volle Zustandsgröße, Meta+Klick zur Tastenbelegung.
