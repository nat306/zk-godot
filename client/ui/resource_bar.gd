extends Control
# Ressourcenleiste oben Mitte: Metall und Energie mit Vorrat, Speicher, Einnahmen und Ausgaben.

const Style := preload("res://widgets/shared/style.gd")
const WorldState := preload("res://state/world_state.gd")
const PART := 270.0

var state: WorldState

func setup(world: WorldState) -> void:
	state = world
	mouse_filter = Control.MOUSE_FILTER_STOP
	size = Vector2(PART * 2 + 8, 50)
	visible = false
	state.economy_changed.connect(_refresh)

func _refresh() -> void:
	visible = state.economy.size() == 2
	queue_redraw()

func _process(_delta: float) -> void:
	position = Vector2((get_viewport_rect().size.x - size.x) / 2.0, 10)

func _draw() -> void:
	if state == null or state.economy.size() != 2:
		return
	Style.box(self, Rect2(Vector2.ZERO, size), Style.PANEL, 12, Style.EDGE)
	var x := 0.0
	for key in ["metal", "energy"]:
		var r: Dictionary = state.economy[key]
		var color := Style.METAL if key == "metal" else Style.ENERGY
		Style.icon(self, key, Vector2(x + 24, 25), 12.0, color)
		var part := clampf(r["current"] / maxf(r["storage"], 1.0), 0.0, 1.0)
		Style.box(self, Rect2(x + 46, 27, 150, 11), Color(0, 0, 0, 0.6), 5)
		if part > 0.0:
			Style.box(self, Rect2(x + 46, 27, maxf(10.0, 150 * part), 11), color, 5)
		Style.text(self, Vector2(x + 46, 21), str(int(r["current"])), 15, Style.TEXT)
		Style.text(self, Vector2(x + 46, 21), str(int(r["storage"])), 11, Style.DIM, HORIZONTAL_ALIGNMENT_RIGHT, 150)
		Style.text(self, Vector2(x + 204, 21), "+%.1f" % r["income"], 13, Style.GOOD)
		Style.text(self, Vector2(x + 204, 39), "−%.1f" % r["expense"], 13, Style.BAD)
		x += PART + 8
