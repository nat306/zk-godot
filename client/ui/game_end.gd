extends Control
# Spielende: abgedunkeltes Bild mit Zeichen und Ergebnis. Befehle sind dann ohne Wirkung.

const Style := preload("res://widgets/shared/style.gd")
const WorldState := preload("res://state/world_state.gd")
const TITLES := {"won": "Sieg", "lost": "Niederlage", "draw": "Unentschieden", "": "Spielende"}
const COLORS := {"won": Color(0.38, 0.92, 0.55), "lost": Color(1.0, 0.4, 0.34), "draw": Color(1.0, 0.82, 0.3),
	"": Color(0.8, 0.86, 0.94)}

var state: WorldState
var title := ""
var fade := 0.0

func setup(world: WorldState) -> void:
	state = world
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE  # die Kamera bleibt bedienbar
	visible = false
	state.game_changed.connect(_on_game)

func _on_game() -> void:
	var over := state.phase == "over"
	if over and not visible:
		fade = 0.0
	visible = over
	title = TITLES.get(state.result, TITLES[""]) if over else ""
	queue_redraw()

func _process(delta: float) -> void:
	if visible and fade < 1.0:
		fade = minf(1.0, fade + delta * 1.8)
		queue_redraw()

func _draw() -> void:
	var color: Color = COLORS.get(state.result, COLORS[""])
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.01, 0.02, 0.04, 0.55 * fade))
	var middle := size / 2.0
	draw_rect(Rect2(0, middle.y - 110, size.x, 220), Color(0.03, 0.045, 0.075, 0.82 * fade))
	for y in [-110.0, 108.0]:
		draw_rect(Rect2(0, middle.y + y, size.x, 2), Color(color, 0.85 * fade))
	var mark := middle + Vector2(0, -40)
	draw_arc(mark, 40.0, 0.0, TAU, 48, Color(color, fade), 4.0, true)
	Style.icon(self, state.result if state.result != "" else "draw", mark, 24.0, Color(color, fade))
	Style.text(self, Vector2(0, middle.y + 70), title, 52, Color(color.lightened(0.35), fade),
		HORIZONTAL_ALIGNMENT_CENTER, size.x)
