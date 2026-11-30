extends Node
# Eingabe (Maus, Trackpad, Tastatur): Kamera, Auswahl (Klick, Rahmen, Doppelklick mit Zusatztasten wie ZK,
# Auswahltasten, Kontrollgruppen; Regeln in input/selection.gd und input/groups.gd), Befehle per Rechtsklick,
# Zielwahl, Platzierung. Kamera: mittlere Taste, zwei Finger, Bildschirmrand
# und die Kameratasten. Welche Taste was tut, steht in widgets/host/keys.gd (ZK-Standard).
# Ziehen wie Zero-K: Befehlslinie (rechts; mit gewaehltem move/fight/patrol auch links; attack mit Alt),
# Flaechenbefehl als Kreis (Zielwahl attack, repair, reclaim und andere Flaechenbefehle des Katalogs, links)
# und Bauen (links: Shift Reihe, Shift+Alt Rechteck, Shift+Alt+Ctrl Rand; ohne Shift ein Gebaeude).
# Meta (Leertaste) reiht vorn ein. Bauabstand: Z/X oder Shift+Mausrad.
# Waehrend des Ziehens gedrueckt = Geste "drag"; was sie war, entscheidet sich beim Loslassen.
# Line orders also start on the minimap (map_press, map_move, map_release). Path mode (one unit, or Alt with
# a movement order) sends waypoints while dragging; Ctrl caps the group speed; settings: SETTINGS.

signal mode_changed

const WorldState := preload("res://state/world_state.gd")
const Commands := preload("res://state/commands.gd")
const WorldView := preload("res://view/world_view.gd")
const Placement := preload("res://input/placement.gd")
const Formation := preload("res://input/formation.gd")
const SelectionBox := preload("res://input/selection_box.gd")
const Keys := preload("res://widgets/host/keys.gd")
const Selection := preload("res://input/selection.gd")
const Groups := preload("res://input/groups.gd")
const GroupMarks := preload("res://input/group_marks.gd")
const MacCtrl := preload("res://input/mac_ctrl.gd")
const ZOOM_STEP := 1.15
const PAN_SPEED := 0.9  # Anteil des Kameraabstands je Sekunde
const TURN_SPEED := 1.6  # Bogenmass je Sekunde
const ZOOM_RATE := 8.0  # Zoomstufen je Sekunde bei gehaltener Taste
const EDGE_PX := 4.0    # Streifen am Fensterrand, der die Kamera schiebt
const DRAG_PX := 6.0
# gui_selection_modkeys.lua "leeway_time"/"leeway_distance": ein kurzer Zug ab einer Einheit ist ein Klick.
# ZK cmd_customformations2.lua "formationCmds": the first list draws a line, the second only with Alt.
const FREE_LINES := ["move", "fight", "patrol", "jump", "placebeacon"]
const ALT_LINES := ["attack", "manualfire", "airmanualfire", "unloadunits", "settarget", "settargetcircle"]
# Movement orders: ranks, and type spreading with the setting "move".
const MOVEMENT := ["move", "fight", "patrol", "unloadunits", "jump", "placebeacon"]
# Map target commands of the catalog the client can aim (besides area commands).
const TARGET_ORDERS := ["jump", "placebeacon", "manualfire", "airmanualfire", "settarget", "settargetcircle",
	"sethaven",  # retreat zone (ZK widget command of gui_havens.lua, widgets/retreat)
	"setferry", "setfirezone"]  # ZK cmd_ferry_points.lua, cmd_newton_firezone.lua (widgets/ferry, widgets/firezone)
# Target commands dragged as a rectangle: params x1, y1, z1, x2, y2, z2 (the ZK widget reads nothing else).
const RECT_ORDERS := ["setfirezone"]
# Commands whose ZK widget discards a half-made entry on a right press: cancelling sends it with "right".
const DISCARD_ORDERS := ["setferry"]
# Keys shared by several commands (zk_keys.lua): the first one the selection offers starts.
const SHARED_KEYS := {"manualfire": ["manualfire", "airmanualfire", "oneclickwep", "placebeacon"],  # D
	"settargetcircle": ["settargetcircle", "resurrect"]}  # T
# Catalog commands of a shared key that act at once instead of starting a target selection.
const INSTANT_ORDERS := ["oneclickwep"]
# Selection keys which zk_keys.lua also gives to a command: the command wins when the selection offers it.
const COMMAND_FIRST := {"uikey4": "stopproduction"}  # Ctrl+S
# Target commands of the catalog and their ZK standard key; without one they only follow a shared key.
const TARGET_KEYS := [["manualfire", ["D"]], ["settargetcircle", ["T"]], ["jump", ["J"]], ["unloadunits", ["U"]],
	["loadunits", ["L"]], ["areaguard", ["G"]], ["areamex", ["W"]], ["resurrect", []], ["airmanualfire", []],
	["placebeacon", []], ["areaattack", ["Alt+A"]], ["areaterramex", ["Alt+W"]], ["globalbuildcancel", ["Alt+S"]]]
const PATH_STEP := 50.0   # elmos between two waypoints of path mode (ZK "minPathSpacingSq")
const GUARD_NODES := 8    # fewer mouse positions: a drag over a guardable unit stays a guard order
const MAP_DRAG_PX := 5.0  # ZK ignores smaller mouse movement on the minimap
const SETTINGS_ID := "formation"
const SETTINGS := [
	{"schluessel": "spread", "typ": "auswahl", "standard": "move", "bereich": ["never", "move", "all"]},
	{"schluessel": "ignore_size", "typ": "zahl", "standard": 1.0, "bereich": [0.0, 50.0, 1.0]},
	{"schluessel": "rank_gap", "typ": "zahl", "standard": 100.0, "bereich": [20.0, 250.0, 5.0]},
	{"schluessel": "draw_mode", "typ": "auswahl", "standard": "both", "bereich": ["both", "lines", "dots"]},
	{"schluessel": "line_width", "typ": "zahl", "standard": 2.0, "bereich": [1.0, 2.0, 1.0]},
	{"schluessel": "dot_size", "typ": "zahl", "standard": 1.0, "bereich": [0.5, 2.0, 0.1]},
	{"schluessel": "override_guard", "typ": "bool", "standard": true},
	{"schluessel": "right_line", "typ": "bool", "standard": false},
	# ZK "Double-Click Attack-Move" (off in Zero-K) and "Guard Remove"/"shiftRemovesGuard" (on), switched in
	# widgets/behaviour.
	{"schluessel": "double_click_fight", "typ": "bool", "standard": false},
	{"schluessel": "shift_removes_guard", "typ": "bool", "standard": true},
	# ZK gui_selection_modkeys.lua "leeway_time" (seconds) and "leeway_distance" (pixels); 0 switches it off.
	{"schluessel": "leeway_time", "typ": "zahl", "standard": 0.15, "bereich": [0.0, 1.0, 0.01]},
	{"schluessel": "leeway_distance", "typ": "zahl", "standard": 150.0, "bereich": [0.0, 1000.0, 1.0]},
	# ZK gui_group_recall_fix.lua "Shift Adds To Group".
	{"schluessel": "shift_adds", "typ": "bool", "standard": false},
	# ZK gui_persistent_build_height.lua "enterSetHeightWithB" and "altMouseToSetHeight".
	{"schluessel": "enterSetHeightWithB", "typ": "bool", "standard": true},
	{"schluessel": "altMouseToSetHeight", "typ": "bool", "standard": true},
	# ZK init_autofirstbuildfacing.lua (a widget which is on by default).
	{"schluessel": "auto_first_facing", "typ": "bool", "standard": true}
]
const SCROLL_SPEED := 25.0  # ZK camera_smooth_move.lua: elmos per second and pixel from the anchor
const CIRCLE_PX := 25.0  # ZK "circleDragThreshold": mehr Mausweg zieht einen Kreis (breite Bilder doppelt)
const WIDE_PX := 3000.0
# Engine ZeroRadiusAllowed (GuiHandler.cpp): these area commands do nothing on a click on empty ground.
const NO_ZERO_RADIUS := ["capture", "guard", "loadunits", "reclaim", "repair", "restore", "resurrect"]
# Aktion (ZK-Name) -> Befehl
const ORDER_ACTIONS := {"rawmove": "move", "fight": "fight", "patrol": "patrol", "attack": "attack",
	"repair": "repair", "stop": "stop"}

var state: WorldState
var view: WorldView
var commands: Commands
var keys: Keys           # vom Widget-Host; vor setup() setzen
var placement: Placement
var order := ""          # Zielmodus: naechster Linksklick sendet diesen Befehl
var follow_start := true  # erste eigene Einheit anfahren, solange niemand die Kamera bewegt
var panning := false
var pressed := false     # linke Taste auf der Welt gedrueckt
var press_at := Vector2.ZERO
var boxing := false
var press_unit := -1     # eigene Einheit unter dem Druck, sonst -1
var press_ms := 0
var groups := Groups.new()
var part_next := 0  # place of "select_half" and "select_one"
var comm_next := 0       # naechster Commander bzw. untaetiger Bauer der Auswahltasten
var con_next := 0
var mac := MacCtrl.new()
var marks: GroupMarks = null
var mouse := Vector2.ZERO
var hovering := false    # Zeiger wurde im Fenster bewegt und hat es nicht verlassen
var box: SelectionBox = null  # Anzeige des Auswahlrahmens, ohne add_box() keine
# Laufende Geste, leer: keine. {"button" (gedrueckte Taste), "right" (zaehlt als Rechtsklick), "type"
# (line order, "build" or "area"), "order" (area command), "at" (Bildschirm), "point"
# (Boden), "target" (Einheit), "shift", "alt", "ctrl" (laufend), "units" (Auswahl beim Druecken), "dragged",
# "moved" (Mausweg in Pixeln), "last", "line" (Bodenpunkte)}
var drag := {}
var settings: RefCounted = null  # widgets/host/settings.gd, via use_settings(); without: defaults
var shift_kept := false  # Shift kept the targeting mode after a line order; releasing Shift ends it
var space := false       # Leertaste gehalten (Engine "fakemeta")
var mouse_mods := {}  # "alt", "ctrl", "meta" des letzten Mausereignisses (auch ueber der Oberflaeche)
var middle_scroll := false  # ZK "MMB scrolls instead of dragging" (widgets/camera_motion)
var scrolling := false      # middle button held with middle_scroll
var scroll_anchor := Vector2.ZERO
var interface_hidden := false  # widgets/hud_hide
var confined := false          # pointer confined to the window (widgets/menu)
var hud: Node = null           # of add_box()
var first_facing_done := false  # the automatic facing of the first building happens once per match

func setup(world: WorldState, world_view: WorldView, command_source: Commands) -> void:
	state = world
	view = world_view
	commands = command_source
	commands.setting = option
	placement = Placement.new(state)
	placement.option = option
	placement.ground = view.ground
	state.map_changed.connect(reset)
	state.selection_changed.connect(_on_selection)
	state.game_changed.connect(_on_game)
	if keys != null:
		# ZK-Standard (zk_keys.lua).
		for entry in [["buildspacing_inc", ["Any+Z"], "platzierung"], ["buildspacing_dec", ["Any+X"], "platzierung"],
				["reclaim", ["E"], "global"],
				# ZK gui_persistent_build_height.lua (B, C, V) and unit_building_starter.lua (Q held).
				["buildheight_toggle", ["Any+B"], "platzierung"], ["buildheight_inc", ["Any+C"], "platzierung"],
				["buildheight_dec", ["Any+V"], "platzierung"], ["buildstarter", ["Any+Q", "Shift+Q"], "platzierung"]]:
			_define(entry[0], entry[1], entry[2], entry[2] == "global")
		for action in Selection.FILTER_KEYS:
			_define(action, [Selection.FILTER_KEYS[action][0]] if Selection.FILTER_KEYS[action][0] != "" else [])
		for action in Selection.UNIT_KEYS:
			_define(action, [Selection.UNIT_KEYS[action]])
		for number in 10:
			_define("group%d" % number, ["Any+%d" % number])
		_define("groupclear", ["Shift+Q"])
		for entry in TARGET_KEYS:
			_define(entry[0], entry[1], "global", true)
		_define("wait", ["Ctrl+W"], "global", true)
	if OS.get_name() == "macOS" and is_inside_tree():
		get_window().window_input.connect(mac.adapt)

func _define(action: String, specs: Array, where := "global", shift := false) -> void:
	if not keys.actions.has(action):
		var error: String = keys.define(action, specs, where, shift)
		if error != "":
			push_warning(error)

func use_settings(store: RefCounted) -> void:
	settings = store
	settings.declare(SETTINGS_ID, SETTINGS)

func option(key: String) -> Variant:
	if settings != null:
		return settings.value(SETTINGS_ID, key)
	for entry in SETTINGS:
		if entry["schluessel"] == key:
			return entry["standard"]
	return null

# Gruppennummern und Auswahlrahmen anlegen, auf dem HUD (blenden mit ihm aus).
func add_box(layer: Node) -> void:
	hud = layer
	marks = GroupMarks.new(state, view)
	hud.add_child(marks)
	box = SelectionBox.new()
	hud.add_child(box)

func reset() -> void:
	follow_start = true
	first_facing_done = false
	end_scroll()

# ---- Pre-selection, middle button scrolling, hidden interface

# Units to highlight now (ZK api_preselection.lua): while the selection box is drawn those a release would
# select, else the unit under the pointer. Empty during other gestures, over the interface and after the game.
func preselection() -> Array:
	if state.phase == "over" or panning or scrolling or not drag.is_empty() or order != "" \
			or placement.active():
		return []
	if pressed and boxing:
		var leeway := _leeway_unit(mouse)
		if leeway >= 0:
			return [leeway]
		var inside := view.own_in_rect(_rect(mouse), false)
		var keys_held := [mouse_mods.get("ctrl", false), mouse_mods.get("shift", false),
			mouse_mods.get("alt", false)]
		var wanted := Selection.box(state.selected, inside, keys_held[0], keys_held[1])
		return Selection.common(_filtered(wanted, keys_held[0], keys_held[1], keys_held[2], false), inside)
	if not _pointer_in_world():
		return []
	var id := view.pick_own(mouse) if pressed else view.pick_hover(mouse)
	return [id] if id >= 0 else []

func _pointer_in_world() -> bool:
	return hovering and not (is_inside_tree() and get_viewport().gui_get_hovered_control() != null)

# Unit under the pointer for the hover highlight (ZK gui_highlight_unit_gl4.lua): none while the interface is
# hidden, over the interface or outside the window. -1: none.
func hovered_unit() -> int:
	if interface_hidden or not _pointer_in_world():
		return -1
	return view.pick_hover(mouse)

# The circle of the running area gesture: {"order", "center", "radius" (map x, z), "pointer"}, else empty.
func area_circle() -> Dictionary:
	var circle := _circle()
	if circle.is_empty():
		return {}
	var center: Vector3 = circle["center"]
	return {"order": drag["order"], "center": Vector2(center.x, center.z), "radius": circle["radius"],
		"pointer": mouse}

# The own unit pressed on, if a release at "at" still counts as a click on it; else -1.
func _leeway_unit(at: Vector2) -> int:
	if not state.is_own(press_unit):
		return -1
	var distance: float = option("leeway_distance")
	if view.pick_own(at) == press_unit or Time.get_ticks_msec() - press_ms < option("leeway_time") * 1000.0 \
			and absf(at.x - press_at.x) < distance and absf(at.y - press_at.y) < distance:
		return press_unit
	return -1

# The camera moves towards where the pointer is from the screen centre, the farther the faster. Where the
# system cannot move the pointer, the point of the press is the anchor instead.
func _start_scroll(at: Vector2) -> void:
	scrolling = true
	follow_start = false
	scroll_anchor = at
	if DisplayServer.has_feature(DisplayServer.FEATURE_MOUSE_WARP):
		scroll_anchor = (get_viewport().get_visible_rect().size / 2.0).floor()
		get_viewport().warp_mouse(scroll_anchor)
	mouse = scroll_anchor
	_apply_mouse_mode()

func end_scroll() -> void:
	if scrolling:
		scrolling = false
		_apply_mouse_mode()

# For still pictures: ends every running input and keeps the pointer from marking or moving anything.
func freeze() -> void:
	set_process(false)
	set_process_input(false)
	set_process_unhandled_input(false)
	cancel_drag()
	end_scroll()
	pressed = false
	boxing = false
	panning = false
	hovering = false  # no input arrives from now on, so nothing counts as under the pointer
	if box != null:
		box.hide_rect()
	view.highlight([])

# Rings around these units in the world (pre-selection).
func highlight(ids: Array) -> void:
	view.highlight(ids)

# Seconds until a camera movement has settled; 0 follows at once.
func set_camera_smoothness(seconds: float) -> void:
	view.camera.smooth_time = clampf(seconds, 0.0, 1.0)

func set_middle_scroll(on: bool) -> void:
	middle_scroll = on
	if not on:
		end_scroll()

# ZK gui_hide_interface_action.lua: interface, unit icons, bars and pointer; Escape brings them back.
func set_interface_hidden(on: bool) -> void:
	if on == interface_hidden:
		return
	interface_hidden = on
	if hud != null:
		hud.visible = not on
	view.overlay.visible = not on
	_apply_mouse_mode()

func set_confined(on: bool) -> void:
	confined = on
	_apply_mouse_mode()

func mouse_mode() -> Input.MouseMode:
	if interface_hidden or scrolling:
		return Input.MOUSE_MODE_CONFINED_HIDDEN if confined else Input.MOUSE_MODE_HIDDEN
	return Input.MOUSE_MODE_CONFINED if confined else Input.MOUSE_MODE_VISIBLE

func _apply_mouse_mode() -> void:
	Input.mouse_mode = mouse_mode()

func _on_game() -> void:
	if not state.can_command():
		cancel_mode()

# Fallen waehrend einer Geste nur Einheiten weg (zerstoert), laeuft sie mit den uebrigen weiter.
func _on_selection() -> void:
	if not drag.is_empty() and not state.selected.is_empty() \
			and state.selected.all(func(id): return id in drag["units"]):
		return
	cancel_mode()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		hovering = false
		space = false
		mouse_mods.erase("meta")
		mouse_mods.erase("shift")
		cancel_drag()
		end_scroll()
	elif what == NOTIFICATION_WM_MOUSE_EXIT:
		hovering = false

# Tastenkontext (widgets/host/keys.gd): Texteingabe, Platzierung, Zielwahl, sonst global.
func context() -> String:
	var focus: Control = get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	if focus is LineEdit or focus is TextEdit:
		return "fokus"
	if placement != null and placement.active():
		return "platzierung"
	return "zielwahl" if order != "" else "global"

# A click outside the focused text field ends the typing, also on the world and on panels which take no focus
# themselves; the click then acts as usual. The wheel is no click.
func _leave_text_field(event: InputEventMouseButton) -> void:
	if not event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE] or context() != "fokus":
		return
	var field: Control = get_viewport().gui_get_focus_owner()
	if not field.get_global_rect().has_point(event.position):
		field.release_focus()

# ---- Modi (auch vom Befehlsmenue aufgerufen)

func cancel_drag() -> void:
	if drag.is_empty():
		return
	drag = {}
	view.formation.clear()
	view.ghost.show_row(placement, [])

func cancel_mode() -> void:
	cancel_drag()
	if order == "" and (placement == null or not placement.active()):
		return
	order = ""
	shift_kept = false
	placement.cancel()
	mode_changed.emit()

# type: Befehlsart oder Aktionsname eines Flaechenbefehls aus dem Katalog (z. B. "reclaim").
func start_order(type: String) -> void:
	if not state.can_command() or commands.able(type).is_empty() and (type in ORDER_ACTIONS.values() \
			or _area_entry(type).is_empty() and _target_entry(type).is_empty()):
		return
	if type == "stop":
		cancel_mode()
		if meta_held():
			commands.front_stop()
		else:
			commands.stop()
		return
	cancel_drag()
	placement.cancel()
	order = type
	shift_kept = false
	mode_changed.emit()

# Cancelled by the player (right button, cancel key).
func _abort_mode() -> void:
	if order in DISCARD_ORDERS:
		var entry := _target_entry(order)
		if not entry.is_empty():
			commands.cmd(entry["id"], [], false, {"right": true})
	cancel_mode()

func start_build(def: String) -> void:
	if not state.can_command() or commands.builders(def, false).is_empty():
		return
	cancel_drag()
	order = ""
	placement.start(def)
	_face_centre()
	_aim(mouse)
	mode_changed.emit()

# ZK init_autofirstbuildfacing.lua: the first building of a match faces the map centre, seen from the middle of
# the own units, else from the start position, else from the pointer.
func _face_centre() -> void:
	if first_facing_done or state.spectator:
		return
	first_facing_done = true
	if not option("auto_first_facing"):
		return
	var from := Vector2.ZERO
	var own := state.own_units()
	for id in own:
		var at := state.position_of(id)
		from += Vector2(at.x, at.z)
	if not own.is_empty():
		from /= own.size()
	elif state.start_box.chosen != null and state.start_box.chosen.x > 0:
		from = state.start_box.chosen
	else:
		var hit = _ground(mouse)
		if hit == null:
			return
		from = Vector2(hit.x, hit.z)
	var size := state.map_size
	if absf(size.x - 2.0 * from.x) > absf(size.y - 2.0 * from.y):
		placement.facing = 3 if 2.0 * from.x > size.x else 1
	else:
		placement.facing = 2 if 2.0 * from.y > size.y else 0

# ---- Ereignisse

func _process(delta: float) -> void:
	var own := state.own_units()
	if follow_start and not own.is_empty():
		view.camera.approach(state.position_of(own[0]))
		follow_start = false
	_move_camera(delta)
	if keys != null:  # without the setting the key B stays with the build menu
		if option("enterSetHeightWithB"):
			keys.off.erase("buildheight_toggle")
		else:
			keys.off["buildheight_toggle"] = true
	if placement.active():
		_aim(mouse)  # Kamera oder Gebaeude koennen sich aendern
	var row := _row()
	view.ghost.show_row(placement, row)
	view.ghost.show_placement(placement if placement.active() and row.is_empty() else null)
	_show_line()
	_show_jump()
	var aiming := order == "attack"
	view.reach.update_cursor(order, _ground(mouse) if aiming else null, placement, meta_held(),
		view.pick(mouse) if aiming and hovering else -1)

# Rahmen ziehen und Loslassen zaehlen auch ueber der Oberflaeche.
func _input(event: InputEvent) -> void:
	if event is InputEventMouse:
		mouse = event.position
		hovering = true
		mouse_mods = {"alt": event.alt_pressed, "ctrl": event.ctrl_pressed, "meta": event.meta_pressed,
			"shift": event.shift_pressed}
	if event is InputEventMouseButton and event.pressed:
		_leave_text_field(event)
	if event is InputEventKey and event.keycode == KEY_SPACE and not event.echo:
		space = event.pressed
	if event is InputEventKey and event.keycode == KEY_SHIFT and event.pressed and not event.echo \
			and context() != "fokus":  # Shift typed into a text field is no game key
		commands.shift_pressed = true  # reported with the next command (ZK "Guard Remove")
	if event is InputEventKey:
		# Jede Taste traegt den Stand von Meta (Meta+S ohne Mausbewegung); losgelassen gilt nicht weiter als gehalten.
		mouse_mods["meta"] = event.pressed if event.keycode == KEY_META else event.meta_pressed
		mouse_mods["shift"] = event.pressed if event.keycode == KEY_SHIFT else event.shift_pressed
		mouse_mods["ctrl"] = event.pressed if event.keycode == KEY_CTRL else event.ctrl_pressed
		mouse_mods["alt"] = event.pressed if event.keycode == KEY_ALT else event.alt_pressed
	# Before the widgets see the key: Escape only brings the hidden interface back.
	if interface_hidden and event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE \
			and not (event.shift_pressed or event.ctrl_pressed or event.alt_pressed or event.meta_pressed):
		if not event.echo:
			set_interface_hidden(false)
		get_viewport().set_input_as_handled()
		return
	if scrolling and event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_MIDDLE \
			and not event.pressed:
		end_scroll()
	elif scrolling and event is InputEventMouseMotion and not event.button_mask & MOUSE_BUTTON_MASK_MIDDLE:
		end_scroll()  # the release got lost
	if shift_kept and event is InputEventKey and event.keycode == KEY_SHIFT and not event.pressed:
		cancel_mode()
	if not drag.is_empty():
		_drag_input(event)
	if not pressed:
		return
	if event is InputEventMouseMotion:
		if not boxing and event.position.distance_to(press_at) > DRAG_PX:
			boxing = true
		if boxing and box != null:
			box.show_rect(_rect(event.position))
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		_release(event)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var strength: float = event.factor if event.factor > 0.0 else 1.0
		match event.button_index:
			MOUSE_BUTTON_LEFT:
				if event.pressed:
					_left(event)
			MOUSE_BUTTON_RIGHT:
				if event.pressed:
					_right(event)
			MOUSE_BUTTON_MIDDLE:
				if event.pressed and event.alt_pressed and placement.active() and option("altMouseToSetHeight"):
					placement.toggle_height()  # ZK: Alt+middle button switches the height mode
					return
				# During a box or line the pointer must not jump: the button drags the map instead.
				if middle_scroll and event.pressed and not pressed and drag.is_empty():
					_start_scroll(event.position)
				else:
					panning = event.pressed
			MOUSE_BUTTON_WHEEL_UP:
				if event.pressed:
					_wheel(1, strength, event)
			MOUSE_BUTTON_WHEEL_DOWN:
				if event.pressed:
					_wheel(-1, strength, event)
	elif event is InputEventMouseMotion:
		if scrolling:
			return
		if panning and event.button_mask & MOUSE_BUTTON_MASK_MIDDLE:
			follow_start = false
			view.camera.drag(event.position - event.relative, event.position)
		else:
			panning = false
			_cursor(event.position)
	elif event is InputEventPanGesture:
		_pan(event.delta * view.camera.distance_goal * 0.02)
	elif event is InputEventMagnifyGesture:
		_zoom(1.0 / maxf(event.factor, 0.1), event.position)
	elif event is InputEventKey and event.pressed and not event.echo:
		_key(keys.resolve(event), event)

func _key(action: String, event: InputEventKey) -> void:
	match action:
		"cancel":
			if not drag.is_empty():
				cancel_drag()
			elif order != "" or placement.active():
				_abort_mode()
			else:
				state.select([])
		"buildfacing_inc":
			placement.rotate(1)
		"buildfacing_dec":
			placement.rotate(-1)
		"buildheight_toggle":
			placement.toggle_height()
		"buildheight_inc":
			placement.change_height(1)
		"buildheight_dec":
			placement.change_height(-1)
		"buildspacing_inc":
			placement.change_spacing(1)
		"buildspacing_dec":
			placement.change_spacing(-1)
		"manualfire", "settargetcircle":
			for type in SHARED_KEYS[action]:
				if type in INSTANT_ORDERS:
					if _instant(type, event):
						break
				elif not _target_entry(type).is_empty() or not _area_entry(type).is_empty():
					start_order(type)
					break
		"reclaim", "jump", "unloadunits", "loadunits", "areaguard", "areamex", "resurrect", "airmanualfire", \
				"placebeacon", "areaattack", "areaterramex", "globalbuildcancel":
			start_order(action)
		"wait":
			_instant(action, event)
		"toggleoverview":
			follow_start = false
			view.camera.frame_map(state.map_size)
		"camera_selection":
			_home()
		"pause":
			commands.pause(not state.paused)
		"groupclear":
			commands.group(state.selected, -1)
		"selectcomm":
			_select_commander(event.shift_pressed)
		"selectidlecon":
			_select_idle_con(event.shift_pressed)
		"selectidlecon_all":
			var cons := Selection.idle_cons(state)
			state.select(Selection.union(state.selected, cons) if event.shift_pressed else cons)
		_ when action in Selection.FILTER_KEYS:
			if not COMMAND_FIRST.has(action) or not _instant(COMMAND_FIRST[action], event):
				_select_key(action)
		_ when action.begins_with("group"):
			_group(action.trim_prefix("group").to_int(), event)
		_:
			var type: String = ORDER_ACTIONS.get(action, "")
			if type in state.catalog.common_orders(state.selected_defs()):
				start_order(type)

func _left(event: InputEventMouseButton) -> void:
	if placement.active():
		_aim(event.position)
		if placement.lines() and state.can_command() and not placement.forces_height():
			_start_drag(event, "build", false)
		else:
			_place(event.position, event.shift_pressed, _meta(event))
	elif _line_order(event.alt_pressed) and _ground(event.position) != null:
		_start_drag(event, order, false)
	elif order in RECT_ORDERS:
		if _ground(event.position) != null:
			_start_drag(event, "rect", false)
			drag["order"] = order
	elif order != "" and not _area_entry(order).is_empty() and _ground(event.position) != null:
		_start_drag(event, "area", false)
		drag["order"] = order
	elif order != "":
		_target(event.position, event.shift_pressed, _meta(event),
			{"alt": event.alt_pressed, "ctrl": event.ctrl_pressed})
	elif state.start_box.open and not state.spectator:
		var at = _ground(event.position)  # vor Spielbeginn waehlt der Klick die Startposition
		if at != null:
			commands.start_at(Vector2(at.x, at.z))
	elif event.double_click:
		_same_type(event)
	else:
		pressed = true
		boxing = false
		press_at = event.position
		press_unit = view.pick_own(event.position)
		press_ms = Time.get_ticks_msec()

# Send the instant catalog command "action" if the selection offers it (Shift: append, Meta: insert at the
# front). false: not offered, nothing sent.
func _instant(action: String, event: InputEventKey) -> bool:
	var entry := state.catalog.command(action)
	if not state.can_command() or entry.is_empty() or entry["disabled"] \
			or not state.selected.any(func(id): return id in entry["units"]):
		return false
	commands.cmd(entry["id"], [], event.shift_pressed, {"meta": true} if _meta(event) else {})
	return true

# Does a press draw a line for the active order? Orders of ALT_LINES only with Alt (ZK "requiresAlt"),
# otherwise they are a click or a circle.
func _line_order(alt: bool) -> bool:
	if not (order in FREE_LINES or order in ALT_LINES and alt):
		return false
	return not commands.line_units(order).is_empty()

# Catalog entry of a map target command the selection offers, else empty.
func _target_entry(type: String) -> Dictionary:
	if not type in TARGET_ORDERS:
		return {}
	var entry := state.catalog.command(type)
	if entry.is_empty() or entry["disabled"] or not state.selected.any(func(id): return id in entry["units"]):
		return {}
	return entry

# Katalogeintrag, wenn der Befehl als Kreis gezogen werden kann, sonst leer. attack meldet die Bridge als
# "icon_unit_or_map"; die Engine behandelt ihn als Flaechenbefehl.
func _area_entry(type: String) -> Dictionary:
	var entry := state.catalog.command(Commands.ACTIONS.get(type, type))
	if entry.is_empty() or entry["disabled"] or (type != "attack" and not "area" in entry["type"]) \
			or not state.selected.any(func(id): return id in entry["units"]):
		return {}
	return entry

func _meta(event: InputEvent) -> bool:
	return context() != "fokus" and (space or event is InputEventWithModifiers and event.meta_pressed)

# Wie _meta zum letzten Mausereignis; fuer Klicks, die ein Widget meldet (Minimap).
func meta_held() -> bool:
	return context() != "fokus" and (space or mouse_mods.get("meta", false))

# Mausrad: Zoom; beim Bauen mit Shift der Bauabstand (ZK "Persistent Build Spacing").
func _wheel(direction: int, strength: float, event: InputEventMouseButton) -> void:
	if placement.active() and event.alt_pressed and option("altMouseToSetHeight"):
		placement.wheel_height(direction)
	elif placement.active() and event.shift_pressed:
		placement.change_spacing(direction)
	else:
		_zoom(pow(ZOOM_STEP, -direction * strength), event.position)

# Loslassen der linken Taste: Rahmen oder Klick, mit den Zusatztasten dieses Augenblicks.
func _release(event: InputEventMouseButton) -> void:
	pressed = false
	if box != null:
		box.hide_rect()
	if not state.can_command() and state.phase == "over":
		return
	var at := event.position
	var keep := event.ctrl_pressed or event.shift_pressed
	var picked := -1
	if boxing:
		boxing = false
		picked = _leeway_unit(at)
		if picked < 0:
			var inside := view.own_in_rect(_rect(at), false)
			if not inside.is_empty():
				follow_start = false
			_choose(Selection.box(state.selected, inside, event.ctrl_pressed, event.shift_pressed), event)
			return
	else:
		picked = view.pick_own(at)
	if picked >= 0:
		follow_start = false
		var same := _of_type(_on_screen(), picked) if event.ctrl_pressed else []
		_choose(Selection.click(state.selected, picked, same, event.ctrl_pressed, event.shift_pressed), event)
	elif not keep:
		state.select([])

# Doppelklick: alle eigenen Einheiten desselben Typs im Bild, mit Ctrl auf der ganzen Karte.
func _same_type(event: InputEventMouseButton) -> void:
	var picked := view.pick_own(event.position)
	if picked < 0 or state.phase == "over":
		return
	follow_start = false
	_choose(Selection.double_click(state.selected, _of_type(_on_screen(), picked),
		_of_type(state.own_units(), picked), event.ctrl_pressed, event.shift_pressed), event)

# Neue Auswahl durch den Rangfilter von ZK.
func _choose(wanted: Array, event: InputEventWithModifiers, group := false) -> void:
	state.select(_filtered(wanted, event.ctrl_pressed, event.shift_pressed, event.alt_pressed, group))

func _filtered(wanted: Array, ctrl: bool, shift: bool, alt: bool, group: bool) -> Array:
	return Selection.filtered(wanted, state.selected, func(id):
		return Selection.rank(state.catalog.info(state.units[id]["defid"])), ctrl, shift, alt, group)

func _on_screen() -> Array:
	return view.own_in_rect(Rect2(Vector2.ZERO, get_viewport().get_visible_rect().size), false)

func _of_type(ids: Array, like: int) -> Array:
	var def: String = state.units[like]["defid"]
	return ids.filter(func(id): return state.units[id]["defid"] == def)

# ---- Kontrollgruppen und Auswahltasten

# gui_selectkeys.lua; "select_one" also moves the camera to the unit, as the engine does.
func _select_key(action: String) -> void:
	var done := Selection.apply(action, Selection.by_key(action, state, _on_screen()), state.selected, part_next)
	part_next = done["next"]
	state.select(done["select"])
	if action == "select_one" and not done["select"].is_empty():
		_approach(done["select"])

func _group(number: int, event: InputEventKey) -> void:
	# gui_group_recall_fix.lua CheckShiftAdd: the selection joins the group, then Shift selects it as usual.
	if event.shift_pressed and not event.ctrl_pressed and not event.alt_pressed and option("shift_adds") \
			and not state.selected.is_empty():
		commands.group(state.selected, number, true)
	var effect := groups.press(state, number, event.ctrl_pressed, event.shift_pressed, event.alt_pressed,
		_meta(event), Time.get_ticks_msec())
	if effect.has("assign"):
		commands.group(state.selected, number, effect["assign"])
	elif effect.has("select"):
		follow_start = false
		_choose(effect["select"], event, true)
	elif effect.has("camera"):
		_approach(effect["camera"])

# selectcomm: der naechste nicht gewaehlte Commander; Shift nimmt ihn dazu, sonst faehrt die Kamera hin.
func _select_commander(add: bool) -> void:
	var list := Selection.commanders(state)
	if list.is_empty():
		return
	var id := -1
	for i in list.size():
		id = list[comm_next % list.size()]
		comm_next = (comm_next + 1) % list.size()
		if not id in state.selected:
			break
	if add:
		state.select(Selection.union(state.selected, [id]))
	else:
		state.select([id])
		_approach([id])

# selectidlecon: reihum ein untaetiger Bauer samt Kamera; Shift nimmt den dem Zeiger naechsten dazu.
func _select_idle_con(add: bool) -> void:
	var list := Selection.idle_cons(state)
	if add:
		var hit = _ground(mouse)
		var near := Vector2(hit.x, hit.z) if hit != null else state.map_size / 2.0
		var best := -1
		var distance := INF
		for id in Selection.without(list, state.selected):
			var at := state.position_of(id)
			var d := near.distance_squared_to(Vector2(at.x, at.z))
			if d < distance:
				best = id
				distance = d
		if best >= 0:
			state.select(state.selected + [best])
	elif list.is_empty():
		state.select([])
	else:
		con_next %= list.size()
		state.select([list[con_next]])
		_approach([list[con_next]])
		con_next += 1

# Gegner angreifen und reparieren wirken sofort; Fahren erst beim Loslassen (Klick oder Linie).
# With an active order the right button cancels, unless "right_line" lets it draw the line.
func _right(event: InputEventMouseButton) -> void:
	var at := event.position
	if order != "" or placement.active():
		if order != "" and option("right_line") and _line_order(true) and _ground(at) != null:
			_start_drag(event, order, true)
		else:
			_abort_mode()
		return
	if state.selected.is_empty():
		return
	var target := view.pick(at)
	# Ziehen faehrt auch ueber Bewachenswertem (cmd_customformations2.lua:95-109, 182-184); ein Klick bewacht.
	if not pressed and _ground(at) != null and _moves(target, _ground(at)):
		_start_drag(event, "move", true)
		_aimed(target)
		return
	_context(target, _ground(at), event.shift_pressed, _meta(event), event.ctrl_pressed)

# Does a right click on this target start a movement line (move, or guard which a longer drag overrides)?
func _moves(target: int, point) -> bool:
	return state.can_command() and commands.context_type(target, point) in ["move", "guard"] \
		and not commands.able("move").is_empty()

# Target under the press of a right button drag; over a guardable unit there is no path mode.
func _aimed(target: int) -> void:
	drag["target"] = target
	if commands.context_type(target, drag["point"]) == "guard":
		drag["guard"] = true
		drag["path"] = false

func _context(target: int, point, queue: bool, meta := false, ctrl := false) -> String:
	var type := commands.context_type(target, point)
	if commands.context(target, point, queue, meta, ctrl) == "":
		return ""
	follow_start = false
	return type

# ---- Gesten

func _start_drag(event: InputEventMouseButton, type: String, right: bool) -> void:
	_new_drag(event.button_index, event.position, _ground(event.position), type, right,
		{"shift": event.shift_pressed, "alt": event.alt_pressed, "ctrl": event.ctrl_pressed,
		"meta": _meta(event)})

func _new_drag(button: int, at: Vector2, point, type: String, right: bool, mods: Dictionary) -> void:
	var line_type := type in FREE_LINES or type in ALT_LINES
	drag = {"button": button, "right": right, "type": type, "at": at, "point": point, "target": -1,
		"shift": mods["shift"], "alt": mods["alt"], "ctrl": mods["ctrl"], "meta": mods["meta"],
		"units": state.selected.duplicate(), "dragged": false, "moved": 0.0, "last": at,
		"line": [] if point == null else [point], "map": false, "guard": false, "nodes": 1,
		# ZK "pathCandidate": one unit, or Alt with an order that does not need it.
		"path": line_type and (state.selected.size() == 1 or mods["alt"] and type in FREE_LINES),
		"sent": []}

# ---- Minimap: point is the ground point, screen the position in the minimap

# Starts a line on the minimap like a press in the world; false: the click keeps its old meaning.
func map_press(button: int, point: Vector3, screen: Vector2, target: int, mods: Dictionary) -> bool:
	if not drag.is_empty() or placement.active() or state.selected.is_empty() or not state.can_command():
		return false
	var right := button == MOUSE_BUTTON_RIGHT
	var all := {"shift": mods.get("shift", false), "alt": mods.get("alt", false),
		"ctrl": mods.get("ctrl", false), "meta": meta_held()}
	if order == "":
		if not right or not _moves(target, point):
			return false
		_new_drag(button, screen, point, "move", true, all)
		_aimed(target)
	elif _line_order(all["alt"] or right) and (not right or option("right_line")):
		_new_drag(button, screen, point, order, right, all)
		drag["target"] = target
	else:
		return false
	drag["map"] = true
	return true

func map_move(point: Vector3, screen: Vector2) -> void:
	if not drag.is_empty() and drag["map"]:
		_drag_to(screen, point)

func map_release(point: Vector3, screen: Vector2, target: int, mods: Dictionary) -> void:
	if drag.is_empty() or not drag["map"]:
		return
	drag["shift_now"] = mods.get("shift", false)
	drag["ctrl"] = mods.get("ctrl", false)
	drag["meta"] = meta_held()
	_finish_drag(screen, point, target, mods.get("shift", false))

func _drag_input(event: InputEvent) -> void:
	if event is InputEventKey:
		# Zusatztaste waehrend des Zugs: Vorschau der Bauplaetze folgt.
		for entry in [[KEY_SHIFT, "shift_now"], [KEY_ALT, "alt"], [KEY_CTRL, "ctrl"]]:
			if event.keycode == entry[0]:
				drag[entry[1]] = event.pressed
		if event.keycode in [KEY_SPACE, KEY_META]:
			drag["meta"] = _meta(event) and event.pressed
		return
	if event is InputEventMouseMotion:
		if drag["map"]:
			return  # the minimap reports its own movement
		if not event.button_mask & (1 << (drag["button"] - 1)):
			cancel_drag()  # Loslassen ging verloren
			return
		_held_keys(event)
		_drag_to(event.position, _ground(event.position))
	elif event is InputEventMouseButton and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		if event.button_index == drag["button"]:
			if not event.pressed and not drag["map"]:
				_held_keys(event)
				var end = _ground(event.position)
				_finish_drag(event.position, end, view.pick(event.position), event.shift_pressed)
		elif event.pressed:  # andere Taste bricht die Linie ab
			cancel_drag()
			get_viewport().set_input_as_handled()

func _held_keys(event: InputEventWithModifiers) -> void:
	drag["shift_now"] = event.shift_pressed
	drag["alt"] = event.alt_pressed
	drag["ctrl"] = event.ctrl_pressed
	drag["meta"] = _meta(event)

# at: screen position, point: ground point there (null: off the map).
func _drag_to(at: Vector2, point) -> void:
	drag["moved"] += at.distance_to(drag["last"])
	drag["last"] = at
	if at.distance_to(drag["at"]) > (MAP_DRAG_PX if drag["map"] else DRAG_PX):
		drag["dragged"] = true
	if point == null or drag["map"] and not drag["dragged"]:
		return
	if drag["line"].is_empty() or drag["line"][-1] != point:
		drag["nodes"] += 1
	Formation.extend(drag["line"], point)
	if drag["dragged"] and drag["path"] and drag["line"].size() >= 2:
		_walk(point)

# Path mode: the first waypoint as soon as the line has a second point (replaces the queue unless Shift),
# then one more every PATH_STEP elmos, appended.
func _walk(point: Vector3) -> void:
	var sent: Array = drag["sent"]
	if not state.can_command() or not sent.is_empty() \
			and Vector2(point.x - sent[-1].x, point.z - sent[-1].z).length() <= PATH_STEP:
		return
	var first := sent.is_empty()
	var queue: bool = drag["shift"] if first else true
	var done: bool
	# ZK gives the further path points past CommandNotify: they neither report nor consume a Shift press.
	var pressed := commands.shift_pressed
	if not first:
		commands.shift_pressed = false
	if first and drag["type"] == "move":  # ZK: only the first waypoint passes CommandNotify, where Ctrl acts
		done = commands.move(point, queue, drag["meta"], drag["right"], drag["ctrl"]) != ""
	else:
		done = commands.waypoint(drag["type"], point, queue, first and drag["meta"], drag["right"])
	if not first:
		commands.shift_pressed = pressed
	if done:
		sent.append(point)
		follow_start = false
		if first:
			commands.group_speed(drag["ctrl"])

# at/end: release position on screen and on the ground, picked: unit there or -1.
func _finish_drag(at: Vector2, end, picked: int, shift: bool) -> void:
	_drag_to(at, end)
	var done := drag
	if end != null and not done["line"].is_empty() and done["line"][-1] != end:
		done["line"].append(end)  # genau bis zum Loslassen
	var row := _row()
	var circle := _circle()
	var meta: bool = done["meta"]
	var ctrl: bool = done["ctrl"]
	var long: bool = done["dragged"] and Formation.length(done["line"]) >= Formation.MIN_LENGTH
	var is_line: bool = not done["type"] in ["build", "area", "rect"]
	if is_line and (long or not done["sent"].is_empty()):
		view.formation.release()
	cancel_drag()
	if not state.can_command():
		return
	if done["type"] == "build":
		# Reihe nur mit Shift; ohne Shift ein Gebaeude am Loslasspunkt.
		if not row.is_empty():
			_place_row(row, meta)
		else:
			_place(at if done["dragged"] and not shift else done["at"], shift, meta)
	elif done["type"] == "rect":
		var corners := _corners(done)
		var entry := _target_entry(done["order"])
		if corners.size() == 2 and not entry.is_empty() and commands.cmd(entry["id"],
				[corners[0].x, corners[0].y, corners[0].z, corners[1].x, corners[1].y, corners[1].z], shift,
				{"alt": done["alt"], "ctrl": done["ctrl"], "meta": meta}) != "":
			follow_start = false
			if not shift:
				cancel_mode()
	elif done["type"] == "area":
		if circle.is_empty():
			_target(done["at"], shift, meta, done)
		elif commands.area(done["order"], circle["center"], circle["radius"], shift,
				{"alt": done["alt"], "ctrl": done["ctrl"], "meta": meta}) != "":
			follow_start = false
			if not shift:
				cancel_mode()
	elif not done["sent"].is_empty():
		_line_done(shift)  # path mode: everything is sent already
	elif done["guard"] and picked == done["target"] and done["units"] != [picked] \
			and (not option("override_guard") or done["nodes"] < GUARD_NODES):
		_context(done["target"], done["point"], done["shift"], meta, ctrl)
	elif long:
		var plan := Formation.plan(_movers(done["type"], shift), done["line"], state.map_size,
			{"gap": option("rank_gap"), "ignore": int(option("ignore_size"))})
		if commands.formation(done["type"], plan, shift, done["right"], meta) > 0:
			follow_start = false
			commands.group_speed(ctrl)
			_line_done(shift)
	elif done["guard"] and picked != done["target"]:
		if commands.move(done["point"], done["shift"], meta, true, ctrl) != "":
			commands.group_speed(ctrl)
	elif order == "":
		if _context(done["target"], done["point"], done["shift"], meta, ctrl) == "move":
			commands.group_speed(ctrl)
	elif done["right"]:
		cancel_mode()
	elif done["map"]:
		if order_at(done["target"], done["point"], shift, meta, done):
			commands.group_speed(ctrl)
	elif _target(done["at"], shift, meta, done):
		commands.group_speed(ctrl)

# After a line order the targeting mode ends; with Shift it stays until Shift is released (ZK).
func _line_done(shift: bool) -> void:
	if order == "":
		return
	if shift:
		shift_kept = true
	else:
		cancel_mode()

# Einheiten fuer die Zuordnung; beim Anhaengen zaehlt ihr letztes Ziel als Standort.
func _movers(type: String, queue: bool) -> Array:
	var movement := type in MOVEMENT
	var spread: String = option("spread")
	var by_type := spread == "all" or spread == "move" and movement
	return commands.line_units(type).map(func(id):
		var from := state.position_of(id)
		if queue and state.orders.has(id):
			from = state.orders[id][-1]["target"]
		# Types are spread by the setting "spread", ranks count for movement orders only.
		var unit := {"id": id, "def": state.units[id]["defid"] if by_type else "", "from": from}
		if movement:
			unit["rank"] = commands.rank(id)
		return unit)

# Bauplaetze der laufenden Geste, leer ohne gezogene Reihe (ohne Shift).
func _row() -> Array:
	if drag.is_empty() or drag["type"] != "build" or not drag["dragged"] or drag["line"].is_empty() \
			or not drag.get("shift_now", drag["shift"]):
		return []
	var end = _ground(mouse)
	return placement.line(drag["point"] if drag["point"] != null else drag["line"][0],
		end if end != null else drag["line"][-1], drag["alt"], drag["ctrl"])

# Kreis der laufenden Geste: {"center" (Druckpunkt), "radius"}, leer bei zu kurzem Mausweg.
func _circle() -> Dictionary:
	if drag.is_empty() or drag["type"] != "area" or drag["point"] == null:
		return {}
	var threshold := CIRCLE_PX * (2.0 if get_viewport().get_visible_rect().size.x > WIDE_PX else 1.0)
	var end = view.camera.ground_point(drag["last"])
	if drag["moved"] <= threshold or end == null:
		return {}
	var center: Vector3 = drag["point"]
	return {"center": center, "radius": Vector2(end.x - center.x, end.z - center.z).length()}

# Both ground corners of a dragged rectangle, empty without a drag.
func _corners(gesture: Dictionary) -> Array:
	if not gesture["dragged"] or gesture["point"] == null or gesture["line"].is_empty():
		return []
	return [gesture["point"], gesture["line"][-1]]

# Alle Plaetze anhaengen (die Reihe gibt es nur mit Shift), der Bauauftrag bleibt gewaehlt.
func _place_row(row: Array, meta: bool) -> void:
	if meta:
		_no_front_build()
		return
	for spot in row:
		if spot["valid"]:
			commands.build(placement.def, spot["position"], placement.facing, true, _starter())

func _no_front_build() -> void:
	print("Vorn einreihen beim Bauen: im Protokoll nicht moeglich, nichts gesendet")

func _show_line() -> void:
	var circle := _circle()
	if not circle.is_empty():
		view.formation.show_circle(circle["center"], circle["radius"], drag["order"], view.mark_scale())
		return
	if not drag.is_empty() and drag["type"] == "rect":
		var corners := _corners(drag)
		if corners.is_empty():
			view.formation.clear()
		else:
			view.formation.show_rect(corners[0], corners[1], "attack", view.mark_scale())
		return
	if drag.is_empty() or drag["type"] in ["build", "area"] or not drag["dragged"] or drag["line"].size() < 2:
		view.formation.clear()
		return
	var points: Array = []
	var mode: String = option("draw_mode")
	if drag["path"]:
		points = drag["sent"]
	elif mode != "lines" and Formation.length(drag["line"]) >= Formation.MIN_LENGTH:
		var movers := _movers(drag["type"], false)
		if not movers.is_empty():
			var spots := Formation.rank_nodes(drag["line"],
				movers.map(func(u): return u.get("rank", Formation.DEFAULT_RANK)), state.map_size,
				option("rank_gap"))
			for list in spots.values():
				points.append_array(list)
	# ZK "drawmode": a path always shows its line.
	view.formation.show_line(drag["line"], points, drag["type"], view.mark_scale(),
		{"line": drag["path"] or mode != "dots", "width": option("line_width") / 2.0,
		"dot": option("dot_size"), "dashed": true})

# ZK gui_jumpjets.lua: while jump is the active command, one arc per selected jumper from the unit to the
# ground under the pointer; with Shift from its last open target (estimate: not a movement order).
func _show_jump() -> void:
	var aim = _ground(mouse) if order == "jump" and hovering and state.can_command() else null
	var jumpers := []
	if aim != null:
		for id in commands.line_units("jump"):
			var jump: Dictionary = state.catalog.info(state.units[id]["defid"]).get("jump", {})
			if jump.is_empty():
				continue
			var start: Vector3 = state.units[id]["pos"]
			var estimate := false
			if mouse_mods.get("shift", false) and state.orders.has(id):
				var last: Dictionary = state.orders[id][-1]
				start = view.ground(last["target"])
				estimate = not last["type"] in ["move", "fight", "jump"]
			jumpers.append({"start": start, "range": jump["range"], "height": jump["height"], "estimate": estimate})
	if jumpers.is_empty():
		view.jump.clear()
	else:
		view.jump.show_arcs(jumpers, view.ground(aim), view.mark_scale())

# Line of the running gesture for the minimap: {"line", "targets", "type"}, empty without one.
func dragged_line() -> Dictionary:
	if drag.is_empty() or drag["type"] in ["build", "area", "rect"] or not drag["dragged"] or not view.formation.visible:
		return {}
	return {"line": drag["line"], "targets": view.formation.points, "type": drag["type"]}

func _target(at: Vector2, keep: bool, meta := false, mods := {}) -> bool:
	return order_at(view.pick(at), _ground(at), keep, meta, mods)

# Klick bei laufender Zielwahl auf die Einheit picked (-1: keine) am Bodenpunkt point (null: keiner), aus
# Welt und Minimap; mods: "alt", "ctrl". true: Befehl gesendet (ohne keep endet die Zielwahl).
func order_at(picked: int, point, keep: bool, meta: bool, mods := {}) -> bool:
	var sent := ""
	if not order in ORDER_ACTIONS.values():
		sent = _catalog_target(picked, point, keep,
			{"meta": meta, "alt": mods.get("alt", false), "ctrl": mods.get("ctrl", false)})
	elif order in ["attack", "repair"] and state.units.has(picked) \
			and state.units[picked]["visibility"] in (["enemy", "radar"] if order == "attack" else ["own", "ally"]):
		sent = commands.front(order, picked, keep) if meta else commands.on_unit(order, picked, keep)
	elif order == "move" and point != null:
		sent = commands.move(point, keep, meta, false, mods.get("ctrl", false))
	elif order != "repair" and point != null:
		sent = commands.front(order, point, keep) if meta else commands.ground(order, point, keep)
	if sent != "" and not keep:
		cancel_mode()
	return sent != ""

# Click with a target command of the catalog: the unit (never for resurrect: the engine takes wrecks only),
# else the map point, else radius 0 where the engine allows it. Wrecks are unknown to the client.
func _catalog_target(picked: int, point, keep: bool, options: Dictionary) -> String:
	var entry := _area_entry(order)
	if entry.is_empty():
		entry = _target_entry(order)
	if entry.is_empty():
		return ""
	if picked >= 0 and "unit" in entry["type"] and order != "resurrect":
		return commands.cmd(entry["id"], [picked], keep, options)
	if point == null:
		return ""
	if "map" in entry["type"]:
		return commands.cmd(entry["id"], [point.x, point.y, point.z], keep, options)
	if not "area" in entry["type"] or order in NO_ZERO_RADIUS:
		return ""
	return commands.area(order, point, 0.0, keep, options)

func _place(at: Vector2, keep: bool, meta := false) -> void:
	place_at(_ground(at), keep, meta)

# Gebaeude des laufenden Bauauftrags am Bodenpunkt, aus Welt und Minimap.
func place_at(point, keep: bool, meta := false) -> void:
	placement.aim(point)
	if not placement.has_position or not placement.valid:
		return
	if meta:
		_no_front_build()
	else:
		var extra := _starter()
		if placement.height_mode():
			extra["height"] = placement.height
		if commands.build(placement.def, placement.position, placement.facing, keep, extra) != "" and not keep:
			cancel_mode()

# ZK unit_building_starter.lua: while its key is held, constructions are only started.
func _starter() -> Dictionary:
	return {"start_only": true} if keys != null and keys.held("buildstarter", "platzierung") else {}

func _aim(at: Vector2) -> void:
	placement.aim(_ground(at))

# Bodenpunkt auf der Karte (y: Gelaende, ohne Gelaende 0) oder null.
func _ground(screen: Vector2):
	var hit = view.camera.ground_point(screen)
	if hit == null or hit.x < 0 or hit.z < 0 or hit.x > state.map_size.x or hit.z > state.map_size.y:
		return null
	return hit

func _rect(to: Vector2) -> Rect2:
	return Rect2(press_at, to - press_at).abs()

func _cursor(at: Vector2) -> void:
	var shape := Input.CURSOR_ARROW
	if order != "" or placement.active() or not drag.is_empty():
		shape = Input.CURSOR_CROSS
	elif view.pick_own(at) >= 0:
		shape = Input.CURSOR_POINTING_HAND
	elif not state.selected.is_empty():
		var id := view.pick(at)
		if id >= 0 and state.units[id]["visibility"] in ["enemy", "radar"]:
			shape = Input.CURSOR_CROSS
	Input.set_default_cursor_shape(shape)

# Gehaltene Kameratasten (sonst der Bildschirmrand), Drehen und Hoehe.
func _move_camera(delta: float) -> void:
	if scrolling:
		_pan((mouse - scroll_anchor) * SCROLL_SPEED * delta)
	var pan := Vector2(_held("moveright") - _held("moveleft"), _held("moveback") - _held("moveforward"))
	if pan == Vector2.ZERO:
		pan = _edge()
	if pan != Vector2.ZERO:
		_pan(pan.normalized() * view.camera.distance_goal * PAN_SPEED * delta)
	var spin := _held("camera_turn_right") - _held("camera_turn_left")
	if spin != 0.0:
		follow_start = false
		view.camera.turn(spin * TURN_SPEED * delta)
	var lift := _held("moveup") - _held("movedown")
	if lift != 0.0:
		_zoom(pow(ZOOM_STEP, lift * ZOOM_RATE * delta), get_viewport().get_visible_rect().size / 2.0)

func _held(action: String) -> float:
	return 1.0 if keys.held(action) else 0.0

# Richtung, wenn der Zeiger am Fensterrand steht; nicht bei Texteingabe oder beim Ziehen der Karte.
func _edge() -> Vector2:
	if not hovering or panning or scrolling or context() == "fokus":
		return Vector2.ZERO
	var size := get_viewport().get_visible_rect().size
	if not Rect2(Vector2.ZERO, size).has_point(mouse):
		return Vector2.ZERO  # Zug ueber den Fensterrand hinaus
	return Vector2(
		float(mouse.x >= size.x - 1.0 - EDGE_PX) - float(mouse.x <= EDGE_PX),
		float(mouse.y >= size.y - 1.0 - EDGE_PX) - float(mouse.y <= EDGE_PX))

func _pan(offset: Vector2) -> void:
	follow_start = false
	view.camera.pan(offset)

func _zoom(factor: float, screen: Vector2) -> void:
	follow_start = false
	view.camera.zoom(factor, screen)

# Auswahl (sonst erste eigene Einheit) anfahren, ohne beides: ganze Karte.
func _home() -> void:
	var list := state.selected if not state.selected.is_empty() else state.own_units().slice(0, 1)
	if list.is_empty():
		view.camera.frame_map(state.map_size)
		return
	_approach(list)

# Kamera in die Mitte der Einheiten.
func _approach(list: Array) -> void:
	follow_start = false
	var middle := Vector3.ZERO
	for id in list:
		middle += state.position_of(id)
	view.camera.approach(middle / list.size())
