extends RefCounted
# Gemeinsames Aussehen der Oberflaeche: Farben, Flaechen und gezeichnete Symbole (keine Bilddateien).

const PANEL := Color(0.045, 0.062, 0.095, 0.86)
const EDGE := Color(0.45, 0.65, 0.85, 0.22)
const TILE := Color(0.1, 0.135, 0.19, 0.95)
const TILE_HOVER := Color(0.17, 0.24, 0.34, 0.98)
const ACCENT := Color(0.35, 0.8, 1.0)
const TEXT := Color(0.9, 0.94, 0.98)
const DIM := Color(0.62, 0.69, 0.78)
const METAL := Color(0.72, 0.82, 0.92)
const ENERGY := Color(1.0, 0.82, 0.22)
const GOOD := Color(0.38, 0.92, 0.5)
const BAD := Color(1.0, 0.42, 0.36)

static var boxes := {}

static func box(canvas: CanvasItem, rect: Rect2, color: Color, radius := 8, border := Color(0, 0, 0, 0), width := 1) -> void:
	var key := "%s %d %s %d" % [color.to_html(), radius, border.to_html(), width]
	if not boxes.has(key):
		var s := StyleBoxFlat.new()
		s.bg_color = color
		s.set_corner_radius_all(radius)
		if border.a > 0.0:
			s.border_color = border
			s.set_border_width_all(width)
		boxes[key] = s
	canvas.draw_style_box(boxes[key], rect)

static func text(canvas: CanvasItem, at: Vector2, value: String, size: int, color := TEXT,
		align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0) -> void:
	var font := ThemeDB.fallback_font
	canvas.draw_string_outline(font, at, value, align, width, size, 4, Color(0, 0, 0, 0.7 * color.a))
	canvas.draw_string(font, at, value, align, width, size, color)

# Symbol "name" mittig in "at" mit halber Kantenlaenge r.
static func icon(canvas: CanvasItem, name: String, at: Vector2, r: float, color: Color) -> void:
	var w := maxf(1.6, r * 0.18)
	var p := func(x: float, y: float) -> Vector2: return at + Vector2(x, y) * r
	var line := func(points: Array) -> void:
		var list := PackedVector2Array()
		for i in range(0, points.size(), 2):
			list.append(p.call(points[i], points[i + 1]))
		canvas.draw_polyline(list, color, w, true)
	var poly := func(points: Array) -> void:
		var list := PackedVector2Array()
		for i in range(0, points.size(), 2):
			list.append(p.call(points[i], points[i + 1]))
		canvas.draw_colored_polygon(list, color)
	match name:
		"move":
			line.call([-0.8, 0.0, 0.55, 0.0])
			poly.call([0.15, -0.6, 0.95, 0.0, 0.15, 0.6])
		"fight":
			line.call([-0.85, 0.85, 0.65, -0.65])
			line.call([-0.85, -0.85, 0.65, 0.65])
			poly.call([0.9, -0.9, 0.3, -0.8, 0.8, -0.3])
			poly.call([0.9, 0.9, 0.3, 0.8, 0.8, 0.3])
		"patrol":
			canvas.draw_arc(at, r * 0.7, -2.5, 0.3, 24, color, w, true)
			canvas.draw_arc(at, r * 0.7, 0.65, 3.45, 24, color, w, true)
			poly.call([0.95, 0.05, 0.42, 0.0, 0.72, 0.52])
			poly.call([-0.95, -0.05, -0.42, 0.0, -0.72, -0.52])
		"attack":
			canvas.draw_arc(at, r * 0.62, 0.0, TAU, 32, color, w, true)
			canvas.draw_circle(at, r * 0.16, color)
			for d in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
				canvas.draw_line(at + d * r * 0.4, at + d * r, color, w, true)
		"stop":
			var list := PackedVector2Array()
			for i in 8:
				list.append(at + Vector2.from_angle(TAU * (i + 0.5) / 8.0) * r * 0.9)
			canvas.draw_colored_polygon(list, color)
		"repair":
			poly.call([-0.28, -0.9, 0.28, -0.9, 0.28, -0.28, 0.9, -0.28, 0.9, 0.28, 0.28, 0.28, 0.28, 0.9, -0.28, 0.9,
				-0.28, 0.28, -0.9, 0.28, -0.9, -0.28, -0.28, -0.28])
		"economy", "energy":
			poly.call([0.2, -1.0, -0.6, 0.15, -0.05, 0.15, -0.2, 1.0, 0.6, -0.2, 0.05, -0.2])
		"metal":
			var list := PackedVector2Array()
			for i in 6:
				list.append(at + Vector2.from_angle(TAU * i / 6.0) * r * 0.92)
			canvas.draw_colored_polygon(list, color)
			canvas.draw_circle(at, r * 0.34, PANEL)
		"defence":
			poly.call([-0.75, -0.75, 0.0, -0.95, 0.75, -0.75, 0.65, 0.25, 0.0, 0.95, -0.65, 0.25])
		"special":
			var list := PackedVector2Array()
			for i in 10:
				list.append(at + Vector2.from_angle(TAU * i / 10.0 - PI / 2.0) * r * (0.98 if i % 2 == 0 else 0.45))
			canvas.draw_colored_polygon(list, color)
		"factory":
			poly.call([-0.9, 0.8, -0.9, -0.55, -0.55, -0.55, -0.55, 0.0, 0.05, -0.4, 0.05, 0.0, 0.65, -0.4, 0.9, -0.4, 0.9, 0.8])
		"units_factory", "units_mobile":
			poly.call([-0.5, -0.75, 0.5, -0.75, 0.5, 0.15, -0.5, 0.15])
			line.call([-0.35, 0.15, -0.6, 0.85, -0.85, 0.85])
			line.call([0.35, 0.15, 0.6, 0.85, 0.85, 0.85])
		"won":
			line.call([-0.8, 0.0, -0.25, 0.55, 0.85, -0.6])
		"lost":
			line.call([-0.65, -0.65, 0.65, 0.65])
			line.call([0.65, -0.65, -0.65, 0.65])
		"draw":
			line.call([-0.7, -0.3, 0.7, -0.3])
			line.call([-0.7, 0.3, 0.7, 0.3])
