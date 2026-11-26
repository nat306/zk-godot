extends RefCounted
# Stilentwuerfe zur Auswahl (ZKG-79, Phasenplan 3.D1): nur Daten, noch von keinem Widget benutzt.
# Aufbau und Menuefuehrung sind in allen gleich (wie Zero-K), die Varianten unterscheiden sich im Stil.
# Masse in Pixeln bei 1920 x 1080 (der Client rechnet in 1280 x 720, Faktor 1/1,5). Bilder und
# Beschreibung: Ablage docs/design. Nach der Wahl geht die gewaehlte Variante in theme.gd ueber.

const VARIANTS := {
	# Glas: ruhige, durchscheinende Flaechen mit runden Ecken und weichem Schatten.
	"glas": {
		"frame": "round", "radius": 14, "tile_radius": 9, "shadow": 14, "gap": 5,
		"panel": Color(0.055, 0.078, 0.118, 0.80), "edge": Color(0.62, 0.80, 1.0, 0.16),
		"sheen": Color(1.0, 1.0, 1.0, 0.07), "tile": Color(0.62, 0.76, 0.98, 0.085),
		"tile_active": Color(0.28, 0.72, 1.0, 0.34), "accent": Color(0.40, 0.82, 1.0),
		"text": Color(0.93, 0.96, 1.0), "dim": Color(0.64, 0.72, 0.83), "key": Color(0.80, 0.91, 1.0),
		"metal": Color(0.74, 0.84, 0.95), "energy": Color(1.0, 0.82, 0.24),
		"good": Color(0.40, 0.92, 0.55), "bad": Color(1.0, 0.43, 0.38),
	},
	# Stahl: dichte, fast deckende Platten mit abgeschraegten Ecken und Segmentbalken.
	"stahl": {
		"frame": "cut", "radius": 14, "tile_radius": 7, "shadow": 0, "gap": 4,
		"panel": Color(0.062, 0.066, 0.072, 0.95), "edge": Color(0.52, 0.56, 0.60, 0.55),
		"sheen": Color(1.0, 1.0, 1.0, 0.045), "tile": Color(0.135, 0.145, 0.158, 1.0),
		"tile_active": Color(0.27, 0.36, 0.10, 1.0), "accent": Color(0.74, 0.95, 0.24),
		"text": Color(0.94, 0.95, 0.93), "dim": Color(0.62, 0.65, 0.66), "key": Color(0.74, 0.95, 0.24),
		"metal": Color(0.80, 0.86, 0.90), "energy": Color(1.0, 0.74, 0.12),
		"good": Color(0.55, 0.92, 0.35), "bad": Color(1.0, 0.36, 0.28),
	},
	# Klar: keine Kaesten; Elemente schweben ueber weichen Randschatten, maximale Sicht aufs Feld.
	"klar": {
		"frame": "open", "radius": 6, "tile_radius": 6, "shadow": 0, "gap": 6,
		"panel": Color(0.0, 0.0, 0.0, 0.0), "edge": Color(1.0, 1.0, 1.0, 0.20),
		"sheen": Color(1.0, 1.0, 1.0, 0.0), "tile": Color(0.015, 0.022, 0.034, 0.62),
		"tile_active": Color(1.0, 1.0, 1.0, 0.22), "accent": Color(1.0, 1.0, 1.0),
		"text": Color(1.0, 1.0, 1.0), "dim": Color(0.82, 0.84, 0.88), "key": Color(1.0, 1.0, 1.0),
		"metal": Color(0.80, 0.90, 1.0), "energy": Color(1.0, 0.84, 0.28),
		"good": Color(0.48, 0.95, 0.60), "bad": Color(1.0, 0.48, 0.42),
	},
}
