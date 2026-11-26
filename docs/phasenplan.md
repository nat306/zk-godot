# Phasenplan: brauchbarer Godot-Client für Zero-K

Stand 2026-11-26. Status: angenommen (Nutzer, 2026-11-26, ZKG-3; Meilensteine ZKG-36 bis ZKG-43, erste Plattform Mac). Grundlage: Projektbrief Abschnitt 7 und Stand der Tickets bis ZKG-35.

## Definition „fertig“ (Vorschlag)

Ein normales Zero-K-Match (1v1 und Teamspiel) ist über die bestehende Lobby vollständig im Godot-Fenster spielbar, gegen und mit Standard-Clients, ohne Desync, auf macOS und Windows, mit allen Einheiten, Effekten und Ton, installierbar ohne Handarbeit. Recoil bleibt für Simulation und Netzwerk zuständig. Volle Parität mit allen Zero-K-Widgets gehört nicht dazu.

## Etappen

| Nr. | Etappe | Inhalt | Abnahme (Gate) | Größe | Nutzer-Anteil |
| --- | --- | --- | --- | --- | --- |
| 0 | Machbarkeit (erledigt auf Linux) | Bridge, Move-Befehl, echte Engine 2026.07.04 | Einheit sichtbar und steuerbar; Windows offen | – | Windows-Test |
| 1 | Grafikprobe (läuft) | Red Comet, 26 Modelle; Feinschliff, Prüfung, Push, Installer, Mac | Auf dem Mac sichtbar besser als Zero-K bei brauchbarer Bildrate (A/B-Bilder, FPS, RAM) | S–M | Installer ausführen, Testläufe freigeben, urteilen |
| 2 | Lobby-Nachweis (größtes Risiko) | Start über Chobby, Godot-Fenster öffnet, Recoil ohne eigene Grafik (Headless) auf dem Mac prüfen, Match gegen Standard-Client | Zwei Clients spielen ein Match ohne Desync, einer davon mit Godot | M–L | zweiter Rechner/Mitspieler, Klärung mit Community (Raumoption gegen lokale Widgets) |
| 3 | Spielbar (Alpha) | Alle Befehle, Baumenü, Warteschlangen, Auswahl, Gruppen, Tasten, Minimap, Ressourcen, Sicht/Radar, Lebensbalken, einfache Schüsse/Explosionen, Chat | Ein 1v1 mit Shieldbots und Cloakbots komplett in Godot gespielt | XL | Spieltests |
| 4 | Vollständiger Inhalt | Alle Einheiten und Fabriken, Bewegungen aus dem Spiel, Waffen-Effekte, Wracks, Geländeverformung, Wasser, Ton, beliebige Karten automatisch | Jede Einheit und gängige Karten korrekt dargestellt (Prüfliste) | XL | Stichproben, Stilentscheide |
| 5 | Leistung | Große Matches messen, Datenübertragung verdichten, Detailstufen, Grafikeinstellungen | Großes Teamspiel flüssig auf festgelegter Zielhardware | L | Zielhardware festlegen, Replays liefern |
| 6 | Komfort | Zuschauen, Replays, Einstellungen, Teamfunktionen (Markierungen), wichtigste Komfort-Funktionen aus Zero-K-Widgets | Tester aus der Community kommen ohne Zero-K-Fenster aus | L–XL | Beta-Tester gewinnen |
| 7 | Windows und Pakete | Windows-Abnahme, Pakete für beide Systeme, Updates, Fehlerberichte | Fremde Person installiert und spielt ohne Hilfe | M–L | Windows-Rechner |
| 8 | Veröffentlichung | Lizenzprüfung, Git-Historie bereinigen oder neues Repo, Doku | Zusage des Nutzers zur Veröffentlichung | M | Entscheidung |

Etappe 7 läuft in Teilen früher: Windows-Smoke-Test spätestens in Etappe 2.

## Reihenfolge und Abbruchpunkte

- Etappe 2 kommt vor weiterem großen Grafikausbau: Scheitert der Lobby-Weg (Headless, Desync, Serverregeln), ändern sich Architektur und Plan.
- Weitere Modelle (Etappe 4) können nebenher laufen.

## Aufwand

Der Projektbrief schätzt für eine erfahrene Person: Beta auf einer Plattform 53–101 Arbeitstage, mit zweiter Plattform 63–120; vollständiger Widget- und Effektersatz 6–12 Monate oder mehr. Das Tempo des KI-Teams ist für Etappe 2 und später nicht gemessen; nach jeder Etappe wird neu geschätzt. Engpässe: echte Hardware (Mac 8 GiB, Linux-Host ohne Grafikkarte), Spieltests mit Menschen, ungeklärte Engine- und Serverfragen.

## Offene Entscheidungen

1. Definition „fertig“ passt?
2. Zielhardware und erste Plattform (Vorschlag: Mac zuerst).
3. Rechner für Zwei-Client-Test und Windows.
