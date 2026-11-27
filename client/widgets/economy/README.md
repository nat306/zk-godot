# economy

## Zweck

Metall und Energie auf einen Blick, oben Mitte.

## Vorlage

`LuaUI/Widgets/gui_chili_economy_panel2.lua` (Zero-K v1.14.10.3).

## Funktion

Inventur (in der Ablage des Teams, nicht im Repo): `docs/inventur/gruppe-5-wirtschaft-info-minimap.md`, Abschnitt «Chili Economy Panel Default».

Je Rohstoff Symbol, Vorrat, Balken, Speicher, Einnahmen, Ausgaben und Saldo (rot ab -0,05 je Sekunde). Sichtbar, sobald das Protokoll beide Werte meldet. Die Fläche fängt die Maus ab. Rechte: `zustand`. Keine Tasten, keine Einstellungen.

## Abweichung

Es fehlen gegenüber der Vorlage:

- Abzug des versteckten Speichers.
- Warnungen mit Blinken: Metall fast voll (0,9), Energie knapp (0,1), kein Speicher, wahlweise Energieüberschuss; Flusspfeile.
- Tooltip mit Aufschlüsselung eigen/Team (Grundeinkommen, Overdrive, Wiederverwertung, Bautrupps, Bau, Teilen, Reserve, Verschwendung, Einheitenwert, Overdrive-Wirkungsgrad mit Rat).
- Reserve per Ziehen am Balken (braucht eine Bridge-Absicht `set_reserve`).
- Felder Wirkungsgrad, Verbrauch, Overdrive und Wind sowie Werte der Verbündeten: Bridge und Protokoll liefern sie nicht.
- Einstellungen (Shift/Leertaste-Klick, Ausblenden als Zuschauer, Deckkraft, Farbenblind-Farben, Schriftgrößen).
