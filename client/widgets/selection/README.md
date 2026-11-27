# selection

## Zweck

Auswahlfenster unten: was gewählt ist, und bei einer Einheit ihre Werte und Warteschlange.

## Vorlage

`LuaUI/Widgets/gui_chili_selections_and_cursortip.lua` (Zero-K v1.14.10.3).

## Funktion

Inventur (in der Ablage des Teams, nicht im Repo): `docs/inventur/gruppe-5-wirtschaft-info-minimap.md`, Abschnitt «Chili Selections & CursorTip v2».

Sichtbar, solange etwas gewählt ist; rechts neben dem Befehlsmenü, ohne Befehlsmenü (Zuschauer, Spielende) am linken Rand. Die Fläche fängt die Maus ab. Belegt die Minimap die Ecke unten rechts, wird das Fenster so weit verkleinert, dass es links davon bleibt.

- Mehrere Einheiten: je Typ eine Kachel mit Bild (ohne Grafik Kürzel), Anzahl, mittlerem Leben (unbekannt zählt als voll) und Namen als Hinweis, höchstens 10 Typen. Linksklick wählt nur diesen Typ, Shift+Linksklick wählt ihn ab.
- Eine Einheit: Bild, Name, Lebensbalken mit Punkten, Bauzustand und bis zu 7 Einträge der Warteschlange mit Anzahl; der erste zeigt den Baufortschritt.

Rechte: `zustand` (Auswahl, Einheiten, Katalog), `absichten` (`select` beim Klick), `bilder` (Einheitenbilder). Keine Tasten, keine Einstellungen.

## Abweichung

Es fehlen gegenüber der Vorlage:

- Gruppierung erst bei Platzmangel (`groupbehaviour`; hier immer nach Typ), Bilder je Einheit, Gruppeninfo, Sortieren nach Gesundheit, Symbolgröße.
- Balken für Spezialwaffe, Sprung und Munition (Bridge und Protokoll liefern sie nicht).
- Klickregeln: Shift+Links (ganze Gruppe; Shift wählt hier den Typ ab), Alt und Shift+Alt (halbe bzw. gesunde Einheiten), Ctrl sammeln, Rechtsklick abwählen, Mitte Kamera hin, Leertaste Werteblatt.
- Werte der Einzelauswahl: Kosten, Regeneration, Schild, Ressourcen, Bautempo, Nachladen, Sprungladungen, Munition, Erfahrung.
- Tooltip am Mauszeiger über Einheiten, Wracks und Knöpfen, Bauvorschau mit Kosten, Terraform- und Zeichen-Tooltips samt Zeichenwerkzeugen.
- Einstellungen.
- Mehr als 10 Typen oder 7 Warteschlangeneinträge werden nicht angezeigt.
