extends RefCounted
# Farbe eines Lebensbalkens (0..1): rot, gelb, gruen. Fuer Menues und die Balken ueber den Einheiten.

static func color(hp: float) -> Color:
	return Color(0.95, 0.25, 0.2).lerp(Color(1.0, 0.8, 0.2), clampf(hp * 2.0, 0, 1)) if hp < 0.5 \
		else Color(1.0, 0.8, 0.2).lerp(Color(0.3, 0.92, 0.4), clampf(hp * 2.0 - 1.0, 0, 1))
