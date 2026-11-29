extends RefCounted
# Gemeinsame Bausteine der Oberflaeche: Flaechen, Balken, Text und gezeichnete Symbole (keine Bilddateien).
# Farben und Masse stehen in theme.gd.

const UiTheme := preload("res://widgets/shared/theme.gd")
const PANEL := UiTheme.PANEL
const EDGE := UiTheme.EDGE
const SLOT := UiTheme.SLOT
const TILE := UiTheme.TILE
const TILE_HOVER := UiTheme.TILE_HOVER
const TILE_ACTIVE := UiTheme.TILE_ACTIVE
const TRACK := UiTheme.TRACK
const BADGE := UiTheme.BADGE
const ACCENT := UiTheme.ACCENT
const TEXT := UiTheme.TEXT
const DIM := UiTheme.DIM
const KEY := UiTheme.KEY
const METAL := UiTheme.METAL
const ENERGY := UiTheme.ENERGY
const GOOD := UiTheme.GOOD
const BAD := UiTheme.BAD
const MAP_GROUND := UiTheme.MAP_GROUND
const MAP_SHADE := UiTheme.MAP_SHADE
const MAP_VIEW := UiTheme.MAP_VIEW
const MAP_SELECTED := UiTheme.MAP_SELECTED
const OFF := UiTheme.OFF
const RADIUS := UiTheme.RADIUS
const TILE_RADIUS := UiTheme.TILE_RADIUS

static var boxes := {}
static var strong: FontVariation = null
static var tips: Theme = null

# Gecachte StyleBox: einmal je Aussehen angelegt, danach nur noch gezeichnet.
static func stylebox(color: Color, radius := TILE_RADIUS, border := Color(0, 0, 0, 0), width := 1,
		shadow := 0) -> StyleBoxFlat:
	var key := "%s %d %s %d %d" % [color.to_html(), radius, border.to_html(), width, shadow]
	if not boxes.has(key):
		var s := StyleBoxFlat.new()
		s.bg_color = color
		s.set_corner_radius_all(radius)
		if border.a > 0.0:
			s.border_color = border
			s.set_border_width_all(width)
		if shadow > 0:
			s.shadow_size = shadow
			s.shadow_color = UiTheme.SHADOW
			s.shadow_offset = Vector2(0, UiTheme.SHADOW_DROP)
		boxes[key] = s
	return boxes[key]

static func box(canvas: CanvasItem, rect: Rect2, color: Color, radius := TILE_RADIUS, border := Color(0, 0, 0, 0),
		width := 1) -> void:
	canvas.draw_style_box(stylebox(color, radius, border, width), rect)

# Glasflaeche eines Menues: durchscheinend, Rand, weicher Schatten, Lichtkante oben.
static func panel(canvas: CanvasItem, rect: Rect2, fade := 1.0) -> void:
	canvas.draw_style_box(stylebox(Color(PANEL, PANEL.a * fade), RADIUS, Color(EDGE, EDGE.a * fade), 1,
		UiTheme.SHADOW_SIZE if fade >= 1.0 else 0), rect)
	canvas.draw_line(rect.position + Vector2(RADIUS, 1.5), Vector2(rect.end.x - RADIUS, rect.position.y + 1.5),
		Color(UiTheme.SHEEN, UiTheme.SHEEN.a * fade), 1.0)

# Runder Balken, part 0..1.
static func bar(canvas: CanvasItem, rect: Rect2, part: float, color: Color) -> void:
	var radius := ceili(rect.size.y / 2.0)
	box(canvas, rect, TRACK, radius)
	if part > 0.0:
		box(canvas, Rect2(rect.position, Vector2(maxf(rect.size.y, rect.size.x * minf(part, 1.0)), rect.size.y)),
			color, radius)

# Verlauf von durchsichtig (oben) nach color (unten), damit Schrift auf Bildern lesbar bleibt.
static func shade(canvas: CanvasItem, rect: Rect2, color: Color) -> void:
	var clear := Color(color, 0.0)
	canvas.draw_polygon(PackedVector2Array([rect.position, Vector2(rect.end.x, rect.position.y),
		rect.end - Vector2(0, 3), rect.end - Vector2(3, 0), Vector2(rect.position.x + 3, rect.end.y),
		Vector2(rect.position.x, rect.end.y - 3)]), PackedColorArray([clear, clear, color, color, color, color]))

static func bold_font() -> Font:
	if strong == null:
		strong = FontVariation.new()
		strong.base_font = ThemeDB.fallback_font
		strong.variation_embolden = UiTheme.EMBOLDEN
	return strong

static func text_width(value: String, size: int, bold := false) -> float:
	var font: Font = bold_font() if bold else ThemeDB.fallback_font
	return font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x

static func text(canvas: CanvasItem, at: Vector2, value: String, size: int, color := TEXT,
		align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0, bold := false) -> void:
	var font: Font = bold_font() if bold else ThemeDB.fallback_font
	canvas.draw_string(font, at, value, align, width, size, color)

# Tooltips im selben Stil; als theme eines Menues gesetzt, gilt es fuer dessen Kacheln.
static func tooltip_theme() -> Theme:
	if tips == null:
		tips = Theme.new()
		var s: StyleBoxFlat = stylebox(Color(PANEL, 0.98), TILE_RADIUS, EDGE).duplicate()
		s.content_margin_left = 9.0
		s.content_margin_right = 9.0
		s.content_margin_top = 5.0
		s.content_margin_bottom = 5.0
		tips.set_stylebox("panel", "TooltipPanel", s)
		tips.set_color("font_color", "TooltipLabel", TEXT)
		tips.set_font_size("font_size", "TooltipLabel", 13)
	return tips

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
		list.append(list[0])
		canvas.draw_polyline(list, color, 1.0, true)  # glatte Kanten ohne 2D-MSAA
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
		"orders":
			for x in [-0.8, 0.12]:
				for y in [-0.8, 0.12]:
					poly.call([x, y, x + 0.68, y, x + 0.68, y + 0.68, x, y + 0.68])
		"cloak":  # Auge, durchgestrichen
			line.call([-0.95, 0.0, -0.5, -0.45, 0.0, -0.58, 0.5, -0.45, 0.95, 0.0, 0.5, 0.45, 0.0, 0.58, -0.5, 0.45, -0.95, 0.0])
			canvas.draw_circle(at, r * 0.22, color)
			line.call([-0.7, 0.8, 0.7, -0.8])
		"ferry":  # two places and the way between them
			canvas.draw_arc(p.call(-0.55, 0.45), r * 0.3, 0.0, TAU, 16, color, w, true)
			canvas.draw_arc(p.call(0.55, -0.45), r * 0.3, 0.0, TAU, 16, color, w, true)
			line.call([-0.3, 0.2, 0.3, -0.2])
		"firezone":  # area with a target cross
			line.call([-0.8, -0.8, 0.8, -0.8, 0.8, 0.8, -0.8, 0.8, -0.8, -0.8])
			line.call([-0.35, 0.0, 0.35, 0.0])
			line.call([0.0, -0.35, 0.0, 0.35])
		"retreat":  # Pfeil zurueck
			line.call([0.7, 0.75, 0.7, -0.3, -0.35, -0.3])
			poly.call([-0.9, -0.3, -0.25, -0.8, -0.25, 0.2])
		"priority":
			line.call([-0.7, 0.0, 0.0, -0.65, 0.7, 0.0])
			line.call([-0.7, 0.65, 0.0, 0.0, 0.7, 0.65])
		"assist":  # zwei verbundene Ringe
			canvas.draw_arc(p.call(-0.35, 0.0), r * 0.5, 0.0, TAU, 24, color, w, true)
			canvas.draw_arc(p.call(0.35, 0.0), r * 0.5, 0.0, TAU, 24, color, w, true)
		"repeat":
			canvas.draw_arc(at, r * 0.68, -1.2, 4.2, 28, color, w, true)
			poly.call([0.05, -0.98, 0.65, -0.66, 0.05, -0.3])
		"check":
			line.call([-0.8, 0.05, -0.25, 0.65, 0.85, -0.6])
		"join":  # arrow into a squad
			canvas.draw_arc(p.call(0.4, 0.0), r * 0.5, 0.0, TAU, 20, color, w, true)
			line.call([-0.95, 0.0, 0.2, 0.0])
			poly.call([0.45, 0.0, -0.05, -0.38, -0.05, 0.38])
		"kick":  # cross
			line.call([-0.65, -0.65, 0.65, 0.65])
			line.call([-0.65, 0.65, 0.65, -0.65])
		"movestate":
			for d in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
				var side := Vector2(-d.y, d.x)
				canvas.draw_line(at, at + d * r * 0.7, color, w, true)
				canvas.draw_polyline(PackedVector2Array([at + (d * 0.55 + side * 0.3) * r, at + d * r * 0.9,
					at + (d * 0.55 - side * 0.3) * r]), color, w, true)
		"firestate":  # Flamme
			poly.call([0.05, -0.95, 0.5, -0.25, 0.68, 0.25, 0.45, 0.75, 0.0, 0.92, -0.45, 0.75, -0.65, 0.25, -0.3, -0.35, -0.12, 0.05])
		"onoff":
			canvas.draw_arc(at, r * 0.7, -1.0, 4.14, 28, color, w, true)
			line.call([0.0, -0.95, 0.0, -0.15])
		"idle":  # Landen
			line.call([-0.8, 0.75, 0.8, 0.75])
			line.call([0.0, -0.85, 0.0, 0.2])
			poly.call([-0.45, -0.05, 0.45, -0.05, 0.0, 0.5])
		"avoid_aa":  # flight path around a gun
			canvas.draw_circle(p.call(0.0, 0.5), r * 0.3, color)
			canvas.draw_arc(p.call(0.0, 0.5), r * 0.82, PI, TAU - 0.15, 24, color, w, true)
			poly.call([0.84, 0.92, 0.46, 0.28, 1.12, 0.22])
		"state":
			canvas.draw_arc(at, r * 0.66, 0.0, TAU, 28, color, w, true)
			canvas.draw_circle(at, r * 0.26, color)
		"menu":
			for y in [-0.6, 0.0, 0.6]:
				line.call([-0.75, y, 0.75, y])
		"play":
			poly.call([-0.5, -0.8, 0.8, 0.0, -0.5, 0.8])
		"exit":  # door with an arrow leaving
			line.call([0.05, -0.8, -0.8, -0.8, -0.8, 0.8, 0.05, 0.8])
			line.call([-0.3, 0.0, 0.6, 0.0])
			poly.call([0.4, -0.45, 0.95, 0.0, 0.4, 0.45])
		"grab":  # mouse pointer inside the corners of a window
			for x in [-0.9, 0.9]:
				for y in [-0.9, 0.9]:
					line.call([x, y * 0.5, x, y, x * 0.5, y])
			poly.call([-0.3, -0.45, 0.45, 0.12, 0.08, 0.17, 0.28, 0.55, 0.04, 0.62, -0.12, 0.25, -0.3, 0.45])
		"swap":  # arrows to the left and right
			line.call([-0.5, -0.4, 0.8, -0.4])
			line.call([-0.8, 0.4, 0.5, 0.4])
			poly.call([-0.9, -0.4, -0.45, -0.75, -0.45, -0.05])
			poly.call([0.9, 0.4, 0.45, 0.05, 0.45, 0.75])
		"won":
			line.call([-0.8, 0.0, -0.25, 0.55, 0.85, -0.6])
		"lost":
			line.call([-0.65, -0.65, 0.65, 0.65])
			line.call([0.65, -0.65, -0.65, 0.65])
		"draw":
			line.call([-0.7, -0.3, 0.7, -0.3])
			line.call([-0.7, 0.3, 0.7, 0.3])
