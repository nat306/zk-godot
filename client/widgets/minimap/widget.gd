extends "res://widgets/host/api_widget.gd"
# Minimap at the top left or bottom right (setting "on_right", button with the arrows): map (north up),
# units in team colour, radar contacts, camera frame. Dragging with the left or middle button moves the
# camera; a right click gives a command; during target selection or placement the left click belongs to the
# command. Only what changed is redrawn. Fog (fog.gdshader): material of the map layer while a sight raster
# exists and the setting "nebel" is on. The eye beside the map shows whether the minimap draws fog (setting
# on and fog not switched off with Ctrl+L) and toggles that. At the bottom right as in ZK "Minimap Right";
# the buttons then sit left of the map.

const MapMarks := preload("res://widgets/shared/map_marks.gd")
const Style := preload("res://widgets/shared/style.gd")
const Team := preload("res://widgets/shared/team.gd")
const Fog := preload("res://widgets/minimap/fog.gdshader")

const MARGIN := 8.0
const PAD := 6.0
const LIMIT := Vector2(223, 180)  # groesste Kartenflaeche, Basisgroesse 1280 x 720 (Entwurf «Glas»)
const DOT := 4.0
const COMMANDER_DOT := 6.0
const RADAR_RADIUS := 2.6
const PICK := 5.0                 # Fangradius eines Klicks auf eine Einheit
const SWITCH := 24.0              # Kantenlaenge des Nebelknopfs
const SWITCH_GAP := 4.0
const REDRAW := 0.1               # Sekunden zwischen zwei Zeichnungen der Einheiten, mindestens
const REDRAW_PER_UNIT := 0.00005  # bei vielen Einheiten seltener (ab 2000; 5000: 0,25 s) ...
const REDRAW_SLOWEST := 1.0       # ... aber spaetestens nach so vielen Sekunden

var panel := Control.new()  # Klickflaeche samt Rand
var map := Control.new()    # Kartenflaeche, schneidet den Kamerarahmen ab
var ground := Control.new()
var fog := ShaderMaterial.new()
var fog_switch := Control.new()  # Nebelknopf, nur mit Sichtraster sichtbar
var side_switch := Control.new()  # button left/right
var side_hover := false
var units := Control.new()
var view := Control.new()   # Kamerarahmen
var picture: Texture2D = null
var frame := PackedVector2Array()  # Bildecken in Kartenkoordinaten
var dirty := true
var waited := 0.0
var pause := REDRAW         # Abstand zur naechsten Zeichnung, nach der Einheitenzahl der letzten
var held := 0               # Maustaste, die gerade die Kamera zieht
var hover := false          # Maus ueber dem Nebelknopf
var drawing := 0            # mouse button that draws a line order on the minimap
var marks_seen := -1        # version of the lines other widgets draw here (shared/map_marks.gd)
var line := {}              # dragged line (api.intents.map_line), drawn over the camera frame
var marked := -1            # drawn revision of the point marks of other widgets (shared/map_marks.gd)
var mark_boxes: Array[Rect2] = []  # boxes of those point marks as last drawn

func start() -> void:
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	map.position = Vector2(PAD, PAD)
	map.clip_contents = true
	map.mouse_filter = Control.MOUSE_FILTER_IGNORE
	api.screen.add_child(panel)
	panel.add_child(map)
	for layer in [ground, units, view]:
		layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		map.add_child(layer)
	fog.shader = Fog
	fog_switch.size = Vector2(SWITCH, SWITCH)
	fog_switch.mouse_filter = Control.MOUSE_FILTER_STOP
	fog_switch.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	panel.add_child(fog_switch)
	fog_switch.draw.connect(_draw_switch)
	fog_switch.gui_input.connect(_on_switch)
	fog_switch.mouse_entered.connect(_on_hover.bind(true))
	fog_switch.mouse_exited.connect(_on_hover.bind(false))
	side_switch.size = Vector2(SWITCH, SWITCH)
	side_switch.mouse_filter = Control.MOUSE_FILTER_STOP
	side_switch.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	panel.theme = Style.tooltip_theme()
	panel.add_child(side_switch)
	side_switch.draw.connect(_draw_side)
	side_switch.gui_input.connect(_on_side)
	side_switch.mouse_entered.connect(_on_side_hover.bind(true))
	side_switch.mouse_exited.connect(_on_side_hover.bind(false))
	api.screen.resized.connect(_place)
	api.map.sight_changed.connect(_on_sight)
	api.setting_changed.connect(_on_setting)
	panel.draw.connect(_draw_panel)
	panel.gui_input.connect(_on_input)
	ground.draw.connect(_draw_ground)
	units.draw.connect(_draw_units)
	view.draw.connect(_draw_view)
	api.state.map_changed.connect(_on_map)
	api.state.game_changed.connect(_on_game)
	api.state.selection_changed.connect(_on_selection)
	api.state.frame_changed.connect(func(_frame): dirty = true)
	api.state.unit_added.connect(_on_unit)
	api.state.unit_changed.connect(_on_unit)
	api.state.unit_removed.connect(_on_unit)
	_on_map()
	_on_game()

func stop() -> void:
	if api.menu != null:
		api.menu.corner = 0.0

func _process(delta: float) -> void:
	if not panel.visible:
		return
	waited += delta
	if dirty and waited >= pause:
		dirty = false
		waited = 0.0
		units.queue_redraw()
	var now: PackedVector2Array = api.map.frame()
	if now != frame:
		frame = now
		view.queue_redraw()
	var dragged: Dictionary = api.intents.map_line() if api.intents != null else {}
	if dragged != line:
		line = dragged
		view.queue_redraw()
	if marks_seen != MapMarks.version or marked != MapMarks.revision:
		marks_seen = MapMarks.version
		marked = MapMarks.revision
		view.queue_redraw()
	var mode: Dictionary = api.mode()
	panel.mouse_default_cursor_shape = Control.CURSOR_ARROW if mode["order"] == "" and mode["build"] == "" \
		else Control.CURSOR_CROSS

# ---- Aufbau und Umrechnung

# Flaeche im Seitenverhaeltnis der Karte.
func _on_map() -> void:
	var size: Vector2 = api.state.map_size
	var area := (size * minf(LIMIT.x / size.x, LIMIT.y / size.y)).round().max(Vector2.ONE)
	map.size = area
	for layer in [ground, units, view]:
		layer.size = area
	panel.size = area + Vector2(PAD, PAD) * 2.0
	picture = api.map.picture()
	held = 0
	dirty = true
	panel.queue_redraw()
	ground.queue_redraw()
	view.queue_redraw()
	_place()
	_on_sight()

# Ohne Spiel (nicht verbunden) bleibt die Karte weg.
func _on_game() -> void:
	panel.visible = api.state.phase != ""
	if not panel.visible:
		held = 0
	dirty = true
	_place()

func _on_unit(_id: int) -> void:
	dirty = true

func _on_selection() -> void:
	dirty = true
	waited = pause  # Auswahl sofort zeigen

# ---- Position

func at_right() -> bool:
	return api.setting("on_right") == true

func _place() -> void:
	var right := at_right()
	var room: Vector2 = panel.get_viewport_rect().size
	panel.position = (room - panel.size - Vector2(MARGIN, MARGIN)).round() if right else Vector2(MARGIN, MARGIN)
	var beside := -SWITCH - SWITCH_GAP if right else panel.size.x + SWITCH_GAP
	fog_switch.position = Vector2(beside, 0)
	side_switch.position = Vector2(beside, panel.size.y - SWITCH)
	side_switch.tooltip_text = "Move minimap left" if right else "Move minimap right"
	if api.menu != null:
		api.menu.corner = panel.size.x + SWITCH + SWITCH_GAP + MARGIN if right and panel.visible else 0.0

func _on_setting(_key: String) -> void:
	_place()
	_on_sight()

func _on_side(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		side_switch.accept_event()
		var problem: String = api.set_setting("on_right", not at_right())
		if problem != "":
			push_warning(problem)

func _on_side_hover(on: bool) -> void:
	side_hover = on
	side_switch.queue_redraw()

func _draw_side() -> void:
	var all := Rect2(Vector2.ZERO, side_switch.size)
	Style.panel(side_switch, all)
	if side_hover:
		Style.box(side_switch, all.grow(-2.0), Style.TILE_HOVER)
	Style.icon(side_switch, "swap", all.size / 2.0, 7.0, Style.DIM)

# ---- Nebel

func fog_wanted() -> bool:
	return api.setting("nebel") != false

func fog_shown() -> bool:
	return fog_wanted() and api.map.fog_on()

# Ohne Sichtraster wird nichts verdunkelt. Ob der Nebel global aus ist, prueft auch der Shader.
func _on_sight() -> void:
	var texture: Texture2D = api.map.sight_texture()
	fog_switch.visible = texture != null
	fog_switch.queue_redraw()
	if texture == null or not fog_wanted():
		ground.material = null
		return
	fog.set_shader_parameter("sight", texture)
	fog.set_shader_parameter("map_px", map.size)
	fog.set_shader_parameter("covered", api.state.map_size / api.map.sight_area())
	ground.material = fog

func _on_switch(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		fog_switch.accept_event()
		var show := not fog_shown()
		var problem: String = api.set_setting("nebel", show)
		if problem != "":
			push_warning(problem)
		if show and api.intents != null:
			api.intents.show_fog()

func _on_hover(on: bool) -> void:
	hover = on
	fog_switch.queue_redraw()

# Kartenkoordinaten (x, z) -> Punkt auf der Kartenflaeche.
func to_map(at: Vector2) -> Vector2:
	return at / api.state.map_size * map.size

# Punkt der Klickflaeche -> Kartenkoordinaten, auf die Karte begrenzt.
func to_world(at: Vector2) -> Vector2:
	var size: Vector2 = api.state.map_size
	return ((at - map.position) / map.size * size).clamp(Vector2.ZERO, size)

# Naechste Einheit am Punkt der Klickflaeche oder -1.
func unit_at(at: Vector2) -> int:
	var best := -1
	var near := PICK
	for mark in api.state.marks():
		var distance := to_map(Vector2(mark["pos"].x, mark["pos"].z)).distance_to(at - map.position)
		if distance <= near:
			near = distance
			best = mark["id"]
	return best

# ---- Maus

func _on_input(event: InputEvent) -> void:
	if api.intents == null:
		return
	if drawing != 0 and _on_line(event):
		return
	if event is InputEventMouseButton:
		if not event.pressed:
			if event.button_index == held:
				held = 0
		elif Rect2(map.position, map.size).has_point(event.position):
			_press(event)
	elif event is InputEventMouseMotion and held != 0:
		if event.button_mask & (1 << (held - 1)):
			api.intents.camera_to(to_world(event.position))
		else:
			held = 0  # Loslassen ging verloren

# Movement and release of a line order; true: the event belongs to the line.
func _on_line(event: InputEvent) -> bool:
	if event is InputEventMouseMotion:
		if event.button_mask & (1 << (drawing - 1)):
			api.intents.map_move(to_world(event.position), event.position)
		else:
			drawing = 0  # release got lost
			api.intents.map_cancel()
		return true
	if event is InputEventMouseButton and event.button_index == drawing and not event.pressed:
		drawing = 0
		api.intents.map_release(to_world(event.position), event.position, unit_at(event.position), _mods(event))
		return true
	return false

func _mods(event: InputEventWithModifiers) -> Dictionary:
	return {"shift": event.shift_pressed, "alt": event.alt_pressed, "ctrl": event.ctrl_pressed}

func _press(event: InputEventMouseButton) -> void:
	var button := event.button_index
	var at := to_world(event.position)
	if button in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT] \
			and api.intents.map_press(button, at, event.position, unit_at(event.position), _mods(event)):
		drawing = button
		return
	if button == MOUSE_BUTTON_RIGHT:
		api.intents.map_command(at, unit_at(event.position), event.shift_pressed)
		return
	if not button in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_MIDDLE]:
		return
	if button == MOUSE_BUTTON_LEFT and api.intents.map_target(at, unit_at(event.position), event.shift_pressed):
		return
	held = event.button_index
	api.intents.camera_to(at)

# ---- Zeichnen

func _draw_panel() -> void:
	Style.panel(panel, Rect2(Vector2.ZERO, panel.size))
	panel.draw_rect(Rect2(map.position, map.size).grow(1.0), Style.EDGE, false, 1.0)

# Auge: an in Akzentfarbe, aus blass und durchgestrichen.
func _draw_switch() -> void:
	var all := Rect2(Vector2.ZERO, fog_switch.size)
	Style.panel(fog_switch, all)
	if hover:
		Style.box(fog_switch, all.grow(-2.0), Style.TILE_HOVER)
	var on := fog_shown()
	var color := Style.ACCENT if on else Style.DIM
	var middle := all.size / 2.0
	var upper := PackedVector2Array()
	var lower := PackedVector2Array()
	for i in 13:
		var t := i / 6.0 - 1.0
		upper.append(middle + Vector2(t * 8.0, -(1.0 - t * t) * 5.0))
		lower.append(middle + Vector2(t * 8.0, (1.0 - t * t) * 5.0))
	fog_switch.draw_polyline(upper, color, 1.4, true)
	fog_switch.draw_polyline(lower, color, 1.4, true)
	fog_switch.draw_circle(middle, 2.3, color, true, -1.0, true)
	if not on:
		fog_switch.draw_line(middle + Vector2(-6.5, 6.5), middle + Vector2(6.5, -6.5), Style.TEXT, 1.6, true)

func _draw_ground() -> void:
	var area := Rect2(Vector2.ZERO, ground.size)
	if picture == null:
		ground.draw_rect(area, Style.MAP_GROUND)
	else:
		ground.draw_texture_rect(picture, area, false, Style.MAP_SHADE)

# Eigene zuletzt, damit sie im Gedraenge sichtbar bleiben.
func _draw_units() -> void:
	var marks: Array = api.state.marks()
	pause = clampf(marks.size() * REDRAW_PER_UNIT, REDRAW, REDRAW_SLOWEST)
	var selected := {}
	for id in api.state.selected:
		selected[id] = true
	for own in [false, true]:
		for mark in marks:
			if (mark["visibility"] == "own") != own:
				continue
			var at := to_map(Vector2(mark["pos"].x, mark["pos"].z))
			var color: Color = Team.color(mark)
			if mark["visibility"] == "radar":
				units.draw_arc(at, RADAR_RADIUS, 0.0, TAU, 12, color, 1.1, true)
				continue
			var side := COMMANDER_DOT if String(mark["defid"]).begins_with("dyn") else DOT
			var dot := Rect2(at - Vector2(side, side) / 2.0, Vector2(side, side))
			if selected.has(mark["id"]):
				units.draw_rect(dot.grow(1.0), Style.MAP_SELECTED)
				dot = dot.grow(-0.5)
			units.draw_rect(dot, color)

func _draw_view() -> void:
	for mark in MapMarks.lines():
		view.draw_polyline(PackedVector2Array(mark["points"].map(to_map)), mark["colour"], mark["width"], true)
	mark_boxes.clear()
	for mark in MapMarks.all():  # a box of half side 8 with a cross from 6 to 10 (ZK "Point Tracker")
		var at := to_map(mark["at"])
		mark_boxes.append(Rect2(at - Vector2(8, 8), Vector2(16, 16)))
		view.draw_rect(mark_boxes[-1], mark["color"], false, 1.0)
		for way in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
			view.draw_line(at + way * 6.0, at + way * 10.0, mark["color"], 1.0)
	if not line.is_empty() and line["line"].size() > 1:
		view.draw_polyline(PackedVector2Array(line["line"].map(to_map)), line["color"], 1.4, true)
		for target in line["targets"]:
			view.draw_circle(to_map(target), 1.5, line["color"])
	if frame.size() != 4:
		return
	var points := PackedVector2Array()
	for corner in frame:
		points.append(to_map(corner))
	points.append(points[0])
	view.draw_polyline(points, Style.MAP_VIEW, 1.2, true)
