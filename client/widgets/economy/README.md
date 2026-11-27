# Wirtschaftsleiste (`economy`)

## Zweck

Metall und Energie des eigenen Teams oben in der Mitte, mit Warnung bei Metallüberschuss und Energiemangel.

## Vorlage

`LuaUI/Widgets/gui_chili_economy_panel2.lua`, Zero-K v1.14.10.3.

## Funktion

Inventur (in der Ablage des Teams, nicht im Repo): `docs/inventur/gruppe-5-wirtschaft-info-minimap.md`, Abschnitt «Chili Economy Panel Default».

Rechte: `zustand`. Keine Tasten, keine Einstellungen.

- Sichtbar, sobald Metall und Energie gemeldet sind.
- Je Zeile: Symbol, Vorrat (ganzzahlig), Balken Vorrat/Speicher, Speichergröße, Einnahmen, Ausgaben, Saldo (Einnahmen minus Ausgaben, rot ab -0,05).
- Blinken des Balkens und Warnschild nach den Schwellen unten (`rules.gd`); Test: `tests/test_economy.py`.
- Warnschild unter der Leiste, Metall links, Energie rechts, nie beide; die Mitte bleibt für die Hinweiszeile frei. Es zeigt ein Dreieck und ein Wort und lässt die Maus durch. Die Leiste selbst fängt die Maus ab.
- Ohne Lager ersetzt eine Linie mit "Kein Lager" den Balken. Sie wird rot und pulsiert: ohne Metalllager bei Metallwarnung, ohne Energielager nach der Deckung des Bedarfs (siehe Schwellen), unabhängig vom Warnschild.
- Tooltip je Zeile: Einkommen, Nötig (Bedarf), Bauarbeiten (Metall) bzw. Ausgaben (Energie), Gelagert/Speicher; steht ein Warnschild, endet der Tooltip der betroffenen Zeile mit dem Rat. Kurzschreibweise ab 1000 mit "k".

## Schwellen

Werkseinstellungen von Zero-K; Zeilen der Vorlage (SHA-256 `df2f978b…2d5d`). Saldo der Regeln: Einnahmen minus Bedarf (`pull`; fehlt er, Ausgaben). Das verborgene Lager (`HIDDEN_STORAGE` = 10000, `LuaRules/Configs/constants.lua:1`) zieht die Bridge ab.

| Regel | Bedingung | Vorlage |
| --- | --- | --- |
| Metall blinkt schnell | Saldo > 0 und Vorrat >= Speicher | `:860-861` |
| Metall blinkt langsam | Saldo > 0 und Vorrat >= 90 % (`metalFlash` 0.9) | `:375-380`, `:862-864` |
| Energie blinkt | Vorrat <= 10 % (`energyFlash` 0.1) und < 1000; schnell bei Saldo < 0 | `:388-393`, `:885-890` |
| Warnung Metall | Saldo > 0 und Vorrat > 90 % (`metalWarning` 0.9) oder kein Lager; nur ohne Energiewarnung | `:381-386`, `:903`, `:905` |
| Warnung Energie | Vorrat < 10 % (`energyWarning` 0.1); ohne Lager: Einnahmen Energie < Einnahmen Metall und keine Metallwarnung | `:394-399`, `:904`, `:906` |
| Kein Lager | Speicher <= 1 (mindestens `MIN_STORAGE` 0.5) | `:21`, `:844-845`, `:908-926` |
| Linie ohne Metalllager pulsiert | Metallwarnung | `:914` |
| Linie ohne Energielager pulsiert | Energiebedarf nicht gedeckt, und Metall gedeckt oder zu kleinerem Anteil gedeckt als Energie (Anteil = Einnahmen / Bedarf, ohne Bedarf gedeckt) | `:736-750`, `:922` |
| Blinktakt | Schritt 0,06 s, Index 0 bis 23; Stärke langsam Periode 12, schnell Periode 8, Linie Periode 12 | `:98`, `:671-709`, `:1223-1232` |
| Kurzschreibweise | `Format` | `:187-211` |

Wörter nach `LuaUI/Configs/lang/resbars.de.json` (`resbar_no_storage`, `resbar_income`, `resbar_pull`, `resbar_construction`, `resbar_expenses`, `resbar_stored`). Schild und Rat kürzen `metal_excess_warning` ("Metallüberschuss! …") und `energy_stall_warning` ("Energiemangel! …").

## Abweichung

- Eigene Gestaltung nach dem Theme; Balken blinken in dessen Warnfarbe.
- Saldo-Feld und Ausgabenspalte zeigen den Verbrauch; Zero-K zeigt dort den Bedarf (`:1046-1047`). Warnung und Blinken rechnen schon mit dem Bedarf, deshalb kann das Saldo-Feld bei blinkendem Balken 0 oder grün sein.
- Es fehlen, weil Bridge oder Protokoll die Daten nicht liefern: geteilte Ressourcen (`mReci`, `mSent`), `extraMetalPull`/`extraEnergyPull`, Overdrive-Werte (`OD_*`: Anteil an Energieeinnahmen und -bedarf, Grundförderung, Verschwendung, Effizienz, Rat), Reserve (Anzeige und Setzen, `set_reserve`), Einheitenwert, Baustellen und Reclaim-Summen (`stats_history_*`), Team- und Allianzwerte, Wind. Ohne Overdrive-Werte können Energiewarnungen von Zero-K abweichen, und Verschwendung löst kein Pulsieren aus (`:922`).
- Noch nicht nachgebaut: Flusspfeile am Balken, Einstellungen (Schwellen sind fest), Zusatzfenster.
