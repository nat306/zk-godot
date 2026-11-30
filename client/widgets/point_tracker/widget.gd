extends "res://widgets/host/api_widget.gd"
# Recently placed map points of allies, ZK gui_point_tracker.lua: a box with a cross on screen, an arrow with the
# label at the screen edge otherwise, and a small box on the minimap. Everything fades out within TTL seconds.

const Marks := preload("res://widgets/shared/map_marks.gd")

const TTL := 15.0
const LIMIT := 50
const HALF := 32.0       # half side of the box on screen
const LINE_MIN := 24.0
const LINE_MAX := 40.0
const EDGE := 16.0       # arrow at the screen edge
const FONT := 16

var points: Array = []   # {"pos": Vector3, "color": Color, "label": String, "left": seconds}
var canvas := Control.new()

func start() -> void:
	canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	api.screen.add_child(canvas)
	canvas.draw.connect(_draw)
	api.state.points_received.connect(_received)
	api.state.map_changed.connect(_clear)
	api.state.game_changed.connect(_game)

func stop() -> void:
	_clear()

func _received(new: Array) -> void:
	for point in new:
		if points.size() >= LIMIT:
			break
		points.append(point.merged({"left": TTL}))
	_show()

func _game() -> void:
	if api.state.phase == "":
		_clear()

func _clear() -> void:
	points.clear()
	_show()

func _process(delta: float) -> void:
	step(delta)

func step(delta: float) -> void:
	if points.is_empty():
		return
	for point in points:
		point["left"] -= delta
	points = points.filter(func(point): return point["left"] > 0.0)
	_show()

func _show() -> void:
	Marks.put(api.id, points.map(func(p): return {"at": Vector2(p["pos"].x, p["pos"].z), "color": _color(p)}))
	canvas.queue_redraw()

func _color(point: Dictionary) -> Color:
	return Color(point["color"], point["left"] / TTL)

# Where and how a projected place is marked: {"screen": true, "at"} on screen, else "side" (right, left, top,
# bottom), the arrow corners "arrow" and the label anchor "text" (vertical middle).
static func placement(at: Vector2, behind: bool, size: Vector2) -> Dictionary:
	if not behind and at.x >= 0 and at.y >= 0 and at.x <= size.x and at.y <= size.y:
		return {"screen": true, "at": at}
	var middle := size / 2.0
	var off := at - middle
	if behind:
		off = -off
	var x_ratio := middle.x / maxf(absf(off.x), 0.001)
	var y_ratio := middle.y / maxf(absf(off.y), 0.001)
	var side: String
	var tip: Vector2
	if x_ratio < y_ratio:
		side = "right" if off.x > 0 else "left"
		tip = Vector2(size.x if side == "right" else 0.0, middle.y + off.y * x_ratio)
	else:
		side = "bottom" if off.y > 0 else "top"
		tip = Vector2(middle.x + off.x * y_ratio, size.y if side == "bottom" else 0.0)
	var inward: Vector2 = {"right": Vector2.LEFT, "left": Vector2.RIGHT, "top": Vector2.DOWN,
		"bottom": Vector2.UP}[side]
	var across := inward.orthogonal()
	var arrow := PackedVector2Array([tip, tip + (inward + across) * EDGE, tip + (inward - across) * EDGE])
	var text := tip + inward * (EDGE if side in ["right", "left"] else EDGE * 1.5)
	return {"screen": false, "side": side, "arrow": arrow, "text": text}

func _draw() -> void:
	var font := canvas.get_theme_default_font()
	for point in points:
		var seen: Dictionary = api.map.project(point["pos"])
		if seen.is_empty():
			continue
		var color := _color(point)
		var mark := placement(seen["at"], seen["behind"], canvas.size)
		if mark["screen"]:
			var at: Vector2 = mark["at"]
			canvas.draw_rect(Rect2(at - Vector2(HALF, HALF), Vector2(HALF, HALF) * 2.0), color, false, 1.0)
			for way in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
				canvas.draw_line(at + way * LINE_MIN, at + way * LINE_MAX, color, 1.0)
			continue
		canvas.draw_colored_polygon(mark["arrow"], color)
		var label: String = point["label"]
		if label.is_empty():
			continue
		var width := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT).x
		var anchor: Vector2 = mark["text"]
		if mark["side"] == "right":
			anchor.x -= width
		elif mark["side"] != "left":
			anchor.x -= width / 2.0
		anchor.y += (font.get_ascent(FONT) - font.get_descent(FONT)) / 2.0
		canvas.draw_string(font, anchor, label, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT, Color(1, 1, 1, color.a))
