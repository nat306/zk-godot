Godot-Client (Projekt 4.7.2), der den Zustand nur darstellt. Linksklick waehlt eine eigene Einheit, Linksklick auf den Boden sendet `move`, Esc hebt die Auswahl auf. Kamera: WASD/Pfeile oder Ziehen mit rechter/mittlerer Taste (Trackpad: zwei Finger), Zoom mit Mausrad oder Pinch, Leertaste faehrt die Auswahl an. Das Gelaende ist flach, die Einheitenhoehe wird nicht dargestellt.

## Aufbau

`main.gd` verdrahtet die Teile; jeder ist einzeln austauschbar.

| Ordner | Aufgabe | kennt |
| --- | --- | --- |
| `net/` | TCP, Zeilen-JSON, Befehle; meldet Signale | nur das Protokoll |
| `state/` | Karte, Einheiten, Auswahl, offene Ziele; ohne Szenenknoten | nichts weiter |
| `view/` | Gelaende, Kamera, Einheit, Zielmarker, Anzeige; liest den Zustand | `state/` |
| `input/` | Maus, Trackpad, Tastatur; meldet `move_requested` | `state/`, `view/` (Kamera, Auswahl am Bildschirm) |

`move_test.gd` ist der Testmodus. Ein anderes Aussehen der Einheit ersetzt `view/unit_model.gd`. Testmodus: `godot --headless --path client -- --test-move`.
