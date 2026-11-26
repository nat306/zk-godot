extends Node
# Eingabe (Maus, Trackpad, Tastatur): Kamera, Auswahl (Klick, Shift, Rahmen, Doppelklick), Befehle per
# Rechtsklick (Mac: auch Ctrl-Klick), Zielwahl, Platzierung. Kamera: mittlere Taste, zwei Finger, WASD, Q/E.

signal mode_changed

const WorldState := preload("res://state/world_state.gd")
const Commands := preload("res://state/commands.gd")
const WorldView := preload("res://view/world_view.gd")
const Placement := preload("res://input/placement.gd")
const ZOOM_STEP := 1.15
const PAN_SPEED := 0.9  # Anteil des Kameraabstands je Sekunde
const TURN_SPEED := 1.6  # Bogenmass je Sekunde (Q/E)
const DRAG_PX := 6.0
const HOTKEYS := {KEY_M: "move", KEY_F: "fight", KEY_P: "patrol", KEY_T: "attack", KEY_R: "repair", KEY_X: "stop"}

var state: WorldState
var view: WorldView
var commands: Commands
var placement: Placement
var order := ""          # Zielmodus: naechster Linksklick sendet diesen Befehl
var follow_start := true  # erste eigene Einheit anfahren, solange niemand die Kamera bewegt
var panning := false
var pressed := false     # linke Taste auf der Welt gedrueckt
var press_at := Vector2.ZERO
var boxing := false
var mouse := Vector2.ZERO
var box: Control = null  # Anzeige des Auswahlrahmens (ui/selection_box.gd)

func setup(world: WorldState, world_view: WorldView, command_source: Commands) -> void:
	state = world
	view = world_view
	commands = command_source
	placement = Placement.new(state)
	state.map_changed.connect(reset)
	state.selection_changed.connect(cancel_mode)
	state.game_changed.connect(_on_game)

func reset() -> void:
	follow_start = true

func _on_game() -> void:
	if not state.can_command():
		cancel_mode()

# ---- Modi (auch vom Befehlsmenue aufgerufen)

func cancel_mode() -> void:
	if order == "" and (placement == null or not placement.active()):
		return
	order = ""
	placement.cancel()
	mode_changed.emit()

func start_order(type: String) -> void:
	if not state.can_command() or commands.able(type).is_empty():
		return
	if type == "stop":
		cancel_mode()
		commands.stop()
		return
	placement.cancel()
	order = type
	mode_changed.emit()

func start_build(def: String) -> void:
	if not state.can_command() or commands.builders(def, false).is_empty():
		return
	order = ""
	placement.start(def)
	_aim(mouse)
	mode_changed.emit()

# ---- Ereignisse

func _process(delta: float) -> void:
	var own := state.own_units()
	if follow_start and not own.is_empty():
		view.camera.approach(state.position_of(own[0]))
		follow_start = false
	var pan := Vector2(
		_axis(KEY_D, KEY_RIGHT) - _axis(KEY_A, KEY_LEFT),
		_axis(KEY_S, KEY_DOWN) - _axis(KEY_W, KEY_UP))
	if pan != Vector2.ZERO:
		_pan(pan.normalized() * view.camera.distance_goal * PAN_SPEED * delta)
	var spin := _axis(KEY_E, KEY_PAGEDOWN) - _axis(KEY_Q, KEY_PAGEUP)
	if spin != 0.0:
		follow_start = false
		view.camera.turn(spin * TURN_SPEED * delta)
	if placement.active():
		_aim(mouse)  # Kamera oder Gebaeude koennen sich aendern
		view.ghost.show_placement(placement)
	else:
		view.ghost.show_placement(null)

# Rahmen ziehen und Loslassen zaehlen auch ueber der Oberflaeche.
func _input(event: InputEvent) -> void:
	if event is InputEventMouse:
		mouse = event.position
	if not pressed:
		return
	if event is InputEventMouseMotion:
		if not boxing and event.position.distance_to(press_at) > DRAG_PX:
			boxing = true
		if boxing and box != null:
			box.show_rect(_rect(event.position))
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		_release(event.position, event.shift_pressed)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var strength: float = event.factor if event.factor > 0.0 else 1.0
		match event.button_index:
			MOUSE_BUTTON_LEFT:
				if event.pressed:
					_left(event)
			MOUSE_BUTTON_RIGHT:
				if event.pressed:
					_right(event.position, event.shift_pressed)
			MOUSE_BUTTON_MIDDLE:
				panning = event.pressed
			MOUSE_BUTTON_WHEEL_UP:
				if event.pressed:
					_zoom(pow(ZOOM_STEP, -strength), event.position)
			MOUSE_BUTTON_WHEEL_DOWN:
				if event.pressed:
					_zoom(pow(ZOOM_STEP, strength), event.position)
	elif event is InputEventMouseMotion:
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
		_key(event)

func _key(event: InputEventKey) -> void:
	if event.keycode == KEY_ESCAPE:
		if order != "" or placement.active():
			cancel_mode()
		else:
			state.select([])
	elif event.keycode == KEY_SPACE:
		_home()
	elif placement.active() and (event.physical_keycode in [KEY_BRACKETLEFT, KEY_BRACKETRIGHT] or event.keycode == KEY_R):
		placement.rotate(-1 if event.physical_keycode == KEY_BRACKETLEFT else 1)
	elif HOTKEYS.has(event.keycode) and HOTKEYS[event.keycode] in state.catalog.common_orders(state.selected_defs()):
		start_order(HOTKEYS[event.keycode])

func _left(event: InputEventMouseButton) -> void:
	if event.ctrl_pressed and OS.get_name() == "macOS":
		_right(event.position, event.shift_pressed)
	elif placement.active():
		_place(event.position, event.shift_pressed)
	elif order != "":
		_target(event.position, event.shift_pressed)
	elif event.double_click:
		_same_type(event.position)
	else:
		pressed = true
		boxing = false
		press_at = event.position

func _release(at: Vector2, add: bool) -> void:
	pressed = false
	if box != null:
		box.hide_rect()
	if not state.can_command() and state.phase == "over":
		return
	if boxing:
		boxing = false
		var inside := view.own_in_rect(_rect(at))
		if not inside.is_empty():
			follow_start = false
			state.select(state.selected + inside if add else inside)
		elif not add:
			state.select([])
		return
	var picked := view.pick_own(at)
	if picked >= 0:
		follow_start = false
		if add:
			state.toggle(picked)
		else:
			state.select([picked])
	elif not add:
		state.select([])

# Doppelklick: alle eigenen Einheiten desselben Typs im Bild.
func _same_type(at: Vector2) -> void:
	var picked := view.pick_own(at)
	if picked < 0 or state.phase == "over":
		return
	var def: String = state.units[picked]["defid"]
	var all := view.own_in_rect(Rect2(Vector2.ZERO, get_viewport().get_visible_rect().size), false)
	state.select(all.filter(func(id): return state.units[id]["defid"] == def))

func _right(at: Vector2, queue: bool) -> void:
	if order != "" or placement.active():
		cancel_mode()
		return
	if state.selected.is_empty():
		return
	var id := commands.context(view.pick(at), _ground(at), queue)
	if id != "":
		follow_start = false

func _target(at: Vector2, keep: bool) -> void:
	var picked := view.pick(at)
	var sent := ""
	if order in ["attack", "repair"] and picked >= 0 \
			and state.units[picked]["visibility"] in (["enemy", "radar"] if order == "attack" else ["own", "ally"]):
		sent = commands.on_unit(order, picked, keep)
	elif order != "repair":
		var point = _ground(at)
		if point != null:
			sent = commands.ground(order, point, keep)
	if sent != "" and not keep:
		cancel_mode()

func _place(at: Vector2, keep: bool) -> void:
	_aim(at)
	if not placement.has_position or not placement.valid:
		return
	if commands.build(placement.def, placement.position, placement.facing, keep) != "" and not keep:
		cancel_mode()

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
	if order != "" or placement.active():
		shape = Input.CURSOR_CROSS
	elif view.pick_own(at) >= 0:
		shape = Input.CURSOR_POINTING_HAND
	elif not state.selected.is_empty():
		var id := view.pick(at)
		if id >= 0 and state.units[id]["visibility"] in ["enemy", "radar"]:
			shape = Input.CURSOR_CROSS
	Input.set_default_cursor_shape(shape)

func _axis(a: Key, b: Key) -> float:
	return 1.0 if Input.is_physical_key_pressed(a) or Input.is_physical_key_pressed(b) else 0.0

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
	var middle := Vector3.ZERO
	for id in list:
		middle += state.position_of(id)
	view.camera.approach(middle / list.size())
