extends RefCounted
# Theme der Oberflaeche (ADR 0011): Stil A "Glas" (Nutzerwahl, ZKG-89). Ruhige, durchscheinende Flaechen mit
# runden Ecken und weichem Schatten, Akzent Eisblau; bewusst ohne Weichzeichner (Bildzeit).
# Nur hier stehen Farben und Formmasse; Widgets lesen sie ueber style.gd.
# Masse in Pixeln der Basisgroesse 1280 x 720.

const PANEL := Color(0.055, 0.078, 0.118, 0.80)
const EDGE := Color(0.62, 0.80, 1.0, 0.16)
const SHEEN := Color(1.0, 1.0, 1.0, 0.15)     # Lichtkante oben auf Flaechen
const SHADOW := Color(0.0, 0.0, 0.0, 0.35)
const SLOT := Color(1.0, 1.0, 1.0, 0.025)     # leerer Platz im Raster
const TILE := Color(0.62, 0.76, 0.98, 0.085)
const TILE_HOVER := Color(0.62, 0.78, 1.0, 0.19)
const TILE_ACTIVE := Color(0.28, 0.72, 1.0, 0.34)
const TRACK := Color(0.0, 0.0, 0.0, 0.45)     # Grund eines Balkens
const BADGE := Color(0.02, 0.04, 0.07, 0.82)  # Taste und Anzahl auf Bildern
const ACCENT := Color(0.40, 0.82, 1.0)
const TEXT := Color(0.93, 0.96, 1.0)
const DIM := Color(0.64, 0.72, 0.83)
const KEY := Color(0.80, 0.91, 1.0)
const METAL := Color(0.74, 0.84, 0.95)
const ENERGY := Color(1.0, 0.82, 0.24)
const GOOD := Color(0.40, 0.92, 0.55)
const BAD := Color(1.0, 0.43, 0.38)
const MAP_GROUND := Color(0.10, 0.14, 0.19)      # Minimap ohne Kartenbild
const MAP_SHADE := Color(0.80, 0.82, 0.86)       # Kartenbild leicht abgedunkelt, damit Punkte tragen
const MAP_VIEW := Color(1.0, 1.0, 1.0, 0.92)     # Kamerarahmen
const MAP_SELECTED := Color(1.0, 1.0, 1.0)       # Rand ausgewaehlter Einheiten
const OFF := Color(0.45, 0.45, 0.45, 0.7)         # Bild eines gesperrten Knopfes

const RADIUS := 10        # Flaechen
const TILE_RADIUS := 6    # Kacheln
const SHADOW_SIZE := 9
const SHADOW_DROP := 3.0
const EMBOLDEN := 0.6     # fette Schrift aus der Standardschrift
const EDGE_GAP := 8.0     # Abstand der Menues zum Bildrand und zueinander
const MENU_WIDTH := 400.0 # Befehlsmenue unten links; die Auswahl steht rechts daneben
# Aufteilung wie das Chili Integral Menu: oben die Reiterleiste, darunter links 3 x 6 Befehle oder Bauplaetze
# (Widgets orders und build_menu), rechts 4 x 3 Zustaende.
const MENU_PAD := 5.0
const MENU_SPACE := 3.0   # Abstand der Kacheln
const MENU_SPLIT := 4.0   # Abstand der Flaechen
const MENU_TILE := 45.0   # Befehl oder Bauplatz
const MENU_GRID := Vector2(6 * MENU_TILE + 5 * MENU_SPACE + 2 * MENU_PAD, 3 * MENU_TILE + 2 * MENU_SPACE + 2 * MENU_PAD)
const MENU_TABS := 28.0   # Hoehe der Reiterleiste
