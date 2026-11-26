extends Node
# Eingabe (Maus, Trackpad, Tastatur): steuert Kamera und Auswahl, meldet Bewegungswuensche.
# Q/E drehen die Kamera.

signal move_requested(unit: int, point: Vector3)  # point auf der Anzeigeebene

const WorldState := preload("res://state/world_state.gd")
const WorldView := preload("res://view/world_view.gd")
const ZOOM_STEP := 1.15
const PAN_SPEED := 0.9  # Anteil des Kameraabstands je Sekunde
const TURN_SPEED := 1.6  # Bogenmass je Sekunde (Q/E)

var state: WorldState
var view: WorldView
var follow_start := true  # erste eigene Einheit anfahren, solange niemand die Kamera bewegt
var dragging := false

func setup(world: WorldState, world_view: WorldView) -> void:
	state = world
	view = world_view
	state.map_changed.connect(reset)

func reset() -> void:
	follow_start = true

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

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var strength: float = event.factor if event.factor > 0.0 else 1.0
		match event.button_index:
			MOUSE_BUTTON_LEFT:
				if event.pressed:
					_click(event.position)
			MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE:
				dragging = event.pressed
			MOUSE_BUTTON_WHEEL_UP:
				if event.pressed:
					_zoom(pow(ZOOM_STEP, -strength), event.position)
			MOUSE_BUTTON_WHEEL_DOWN:
				if event.pressed:
					_zoom(pow(ZOOM_STEP, strength), event.position)
	elif event is InputEventMouseMotion:
		if dragging and event.button_mask & (MOUSE_BUTTON_MASK_RIGHT | MOUSE_BUTTON_MASK_MIDDLE):
			follow_start = false
			view.camera.drag(event.position - event.relative, event.position)
		else:
			dragging = false
			Input.set_default_cursor_shape(
				Input.CURSOR_POINTING_HAND if view.pick_own(event.position) >= 0 else Input.CURSOR_ARROW)
	elif event is InputEventPanGesture:
		_pan(event.delta * view.camera.distance_goal * 0.02)
	elif event is InputEventMagnifyGesture:
		_zoom(1.0 / maxf(event.factor, 0.1), event.position)
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			state.select(-1)
		elif event.keycode == KEY_SPACE:
			_home()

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
	var own := state.own_units()
	if state.selected >= 0:
		view.camera.approach(state.position_of(state.selected))
	elif not own.is_empty():
		view.camera.approach(state.position_of(own[0]))
	else:
		view.camera.frame_map(state.map_size)

func _click(screen: Vector2) -> void:
	var picked := view.pick_own(screen)
	if picked >= 0:
		follow_start = false
		state.select(picked)
		return
	if state.selected < 0:
		return
	var hit = view.camera.ground_point(screen)
	if hit == null or hit.x < 0 or hit.z < 0 or hit.x > state.map_size.x or hit.z > state.map_size.y:
		return
	move_requested.emit(state.selected, hit)
