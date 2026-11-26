Godot-Client (Projekt 4.7.2), der den Zustand nur darstellt. Linksklick wählt eine eigene Einheit, Linksklick auf den Boden sendet `move`, Esc hebt die Auswahl auf. Kamera: WASD/Pfeile oder Ziehen mit rechter/mittlerer Taste (Trackpad: zwei Finger), Q/E drehen, Zoom mit Mausrad oder Pinch, Leertaste fährt die Auswahl an.

Mit `../assets-extern/` (oder `--assets=<Ordner>`, `ZKG_ASSETS`) zeigt er die Karte als Höhenfeld mit Originaltextur und eigenen Details, Verdeckung aus den Höhen, Licht und Himmel nach der SMD, einem kantigen Felsrand statt Kartenkante, Geröll und Brocken im All (`view/decor.gd`, eigene Formen) und konvertierte Modelle (alle Shieldbots, Commander aller Chassis, Gebäude, Cloakbots) mit Teamfarbe, PBR, Normalkarte des Originals, Schatten, Gangbild und drehenden Teilen (Windrad, Radar). Ohne den Ordner oder mit `--no-assets` gelten die eigenen Platzhalter (flacher Boden, Läufer, Gebäude). Einheiten stehen auf der Geländehöhe des Clients; `pos.y` aus dem Vertrag wird für die Anzeige nicht genutzt.

Fenster: Grundgröße 1280 x 720 mit Streckung `canvas_items`/`expand`, HUD und Pick-Radius skalieren mit dem Fenster. Auf HiDPI-Bildschirmen wächst das Startfenster um den Bildschirmfaktor (`view/window_fit.gd`; auf dem Mac ungetestet).

Darstellung:

- Boden (`view/terrain.gdshader`): Staub- und Basaltfelder, rissige Platten, Kies, Felshänge; die Detailtexturen erzeugt `view/ground_detail.gd` beim Start (keine Bilddateien im Repo). Die in die Kartentextur gemalten Metallflecken (`spots` im Manifest) werden übermalt und als Erzvorkommen neu gezeichnet.
- Einheiten: Teamfarbe, Abrieb und Staub (`view/team_unit.gdshader`), eigenes Zusatzlicht nur für Einheiten (Renderebene 2).
- Übersicht: ab Kameraabstand 1900 blenden Bildschirmsymbole in Teamfarbe ein und die Teamringe aus (`view/unit_icons.gd`; Raute beweglich, Quadrat Gebäude, Stern Commander).
- `--shots` rendert unabhängig von Fenster und Bildschirm in 1920 x 1080.

Renderer: Forward+ (Vulkan/Metal), Rückfall auf OpenGL 3 (`rendering_device/fallback_to_opengl3`); SSAO und Bildschirm-AA nur unter Forward+.

## Aufbau

`main.gd` verdrahtet die Teile; jeder ist einzeln austauschbar.

| Ordner | Aufgabe | kennt |
| --- | --- | --- |
| `net/` | TCP, Zeilenrahmen, JSON-Objekte rein und raus (4096-Byte-Grenze) | nur das Transportformat |
| `state/` | deutet alle Nachrichten (mit Typprüfung), Karte, Einheiten, Auswahl, offene Ziele, erzeugt `command`; ohne Szenenknoten | nichts weiter |
| `view/` | Gelände, Himmel, Kamera, Einheiten (`unit_catalog.gd`: defid -> Aussehen), Zielmarker, Anzeige; liest den Zustand | `state/` |
| `input/` | Maus, Trackpad, Tastatur; meldet `move_requested` | `state/`, `view/` (Kamera, Auswahl am Bildschirm) |

Signale des Zustands: `map_changed`, `frame_changed`, `unit_added`, `unit_changed`, `unit_removed`, `selection_changed`, `order_added`, `order_removed`, `command_answered`.

`move_test.gd` ist der Testmodus (`godot --headless --path client -- --test-move`). `shots.gd` speichert eine feste Kamerafahrt als PNG (1920 x 1080) mit Kameraangaben (`godot --path client -- --shots=<Ordner>`, Szene: `tests/mock_bridge.py --scene showcase --assets assets-extern`), dazu je Modellart eine Nahaufnahme `n-<defid>`; `ZKG_SHOTS_ONLY=<name>,…` beschränkt auf einzelne Ansichten.
