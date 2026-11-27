# build_menu

## Zweck

Oberer Teil des Befehlsmenüs unten links: Reiterleiste, Bauraster mit Bautasten, Fabrikaufträge und Bauschlange. Befehle und Zustände zeigt [orders](../orders/README.md) im selben Fenster.

## Vorlage

`LuaUI/Widgets/gui_chili_integral_menu.lua`, `LuaUI/Configs/zk_keys.lua` (Zero-K v1.14.10.3).

## Funktion

Inventur (in der Ablage des Teams, nicht im Repo): `docs/inventur/gruppe-3-bau-befehlsmenue.md`, Abschnitt «Chili Integral Menu».

- Reiter als Symbole in fester Reihenfolge: Befehle, Wirtschaft, Verteidigung, Spezial, Fabriken, Mobile Bauten, Einheiten. Nur Reiter mit Inhalt; die Leiste erst ab zwei Reitern. Name und Taste stehen im Hinweis.
- Enthält die Auswahl neu eine Fabrik (vorher war keine dabei), öffnet sich «Einheiten», sonst bleibt der offene Reiter, solange es ihn gibt.
- Reitertasten X, C, V, B, N (N: mobile Bauten, ohne solche die Einheiten der Fabrik; nochmals N zurück zu den Befehlen).
- Raster 6 x 3 mit den Plätzen der Bridge, Bild, Metallkosten und Taste. Rastertasten QWERTY / ASDFGH / ZXCVBN nach der Lage der Taste, die Beschriftung folgt dem Tastaturlayout.
- Build tab: the grid keys take precedence over all others (including X, C, V, B, N: there the bottom row). A grid key without a button and Escape lead back to the commands; Escape also discards a running command line, target selection or placement (Shift+Escape and Ctrl+Shift+Escape belong to the [menu](../menu/README.md); Shift+Escape cancels as well but does not close the tab by itself). After building or cancelling the menu shows the commands again; during placement the grid keys are inactive. Switching tabs does not cancel the placement. Right-clicking a button cancels it.
- Fabrik: zwei Reihen Einheiten. Klick bzw. Taste +1, Shift +5, Ctrl/Cmd +20 und Shift+Ctrl +100 (nur Maus), Alt direkt hinter den laufenden Bau (`behind`; nur die erste gewählte Fabrik, mit Dauerauftrag vorn in alle), Rechtsklick entfernt und beachtet Alt nicht. Die Plätze ohne Knopf lassen ihre Taste in Ruhe, A bleibt Kampfmarsch. Escape gehört im Fabrikreiter dem Kern (Zielwahl abbrechen, sonst Auswahl aufheben).
- Fabrik, dritte Reihe: Bauschlange aller gewählten Fabriken je Typ mit Anzahl, der laufende Bau zuerst mit Fortschritt; ab sieben Typen nennt «...» im Hinweis den Rest.

Rights: `zustand` (selection, catalog, queue), `absichten` (build, factory order, cancel), `bilder` (unit pictures: the Zero-K build picture if the foreign assets provide one, else the picture from the model, headless the short name). Keys see `widget.json`; the grid keys live in context `menue` and take precedence over all others while a build tab is open. No settings.

## Abweichung

- Tabs and buttons without labels (own tab symbols, own style).
- Alt in der Fabrik folgt Zero-K in der Werkseinstellung ("Alt Inserts Behind"); die Option zum Abschalten gibt es nicht. Welche Fabrik die erste ist, bestimmt die Auswahlreihenfolge des Clients, und anders als Zero-K gibt die Bridge das Einfügen zuerst an `CommandNotify` (ADR 0011 W12).
- Raster höchstens drei Zeilen (Fabrik zwei): Einträge darunter rücken in freie Plätze, was nicht passt, wird nicht angezeigt.

Es fehlen gegenüber der Vorlage:

- Klicks auf die Bauschlange (in Block einfügen, entfernen, nach vorn ziehen, verschieben; braucht `queue_edit` im Protokoll).
- Einzige freie Bauoption eines Bauers im Befehlsreiter.
- Terraform-Knöpfe und Build Plate (die Bridge liefert sie nicht), Alt beim Gebäude (Rechteck ebnen).
- Gesperrte Reiter durch Modoptionen, gesperrte Bauknöpfe, Radar-Icons, Spezialwaffen-Fortschritt.
- Weitere Tastaturlayouts des Rasters zur Wahl, eigene Rasterbelegung je Reiter (jede Rastertaste ist einzeln umlegbar, aber noch ohne Menü).
- Meta+Klick zu Einstellungen, Tasten oder Werteblatt; alle Optionen des Menüs.
