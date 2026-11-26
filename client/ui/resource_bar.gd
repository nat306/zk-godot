extends Control
# Ressourcenleiste oben Mitte: je eine Zeile Metall und Energie mit Vorrat, Balken, Speicher, Einnahmen,
# Ausgaben und Saldo.

const Style := preload("res://widgets/shared/style.gd")
const WorldState := preload("res://state/world_state.gd")
const ROW := 23.0

var state: WorldState

func setup(world: WorldState) -> void:
	state = world
	mouse_filter = Control.MOUSE_FILTER_STOP
	size = Vector2(458, 58)
	visible = false
	state.economy_changed.connect(_refresh)

func _refresh() -> void:
	visible = state.economy.size() == 2
	queue_redraw()

func _process(_delta: float) -> void:
	position = Vector2((get_viewport_rect().size.x - size.x) / 2.0, 8)

func _draw() -> void:
	if state == null or state.economy.size() != 2:
		return
	Style.panel(self, Rect2(Vector2.ZERO, size))
	var y := 7.0
	for key in ["metal", "energy"]:
		var r: Dictionary = state.economy[key]
		var color := Style.METAL if key == "metal" else Style.ENERGY
		var net: float = r["income"] - r["expense"]
		var tone := Style.GOOD if net > -0.05 else Style.BAD
		Style.icon(self, key, Vector2(18, y + 10), 8.0, color)
		_number(Vector2(30, y + 15), 44, str(int(r["current"])), 15, Style.TEXT, true)
		Style.bar(self, Rect2(82, y + 5, 188, 10), r["current"] / maxf(r["storage"], 1.0), color)
		Style.text(self, Vector2(276, y + 14), str(int(r["storage"])), 11, Style.DIM)
		_number(Vector2(306, y + 14), 46, "+%.1f" % r["income"], 12, Style.GOOD)
		_number(Vector2(354, y + 14), 44, "−%.1f" % r["expense"], 12, Style.BAD)
		Style.box(self, Rect2(404, y + 1, 46, 18), Color(tone, 0.18), 5)
		Style.text(self, Vector2(404, y + 14.5), "%+.1f" % (net if absf(net) >= 0.05 else 0.0), 12, tone,
			HORIZONTAL_ALIGNMENT_CENTER, 46, true)
		y += ROW

# Rechtsbuendige Zahl im Feld der Breite width.
func _number(at: Vector2, width: float, value: String, px: int, color: Color, bold := false) -> void:
	Style.text(self, at, value, px, color, HORIZONTAL_ALIGNMENT_RIGHT, width, bold)
