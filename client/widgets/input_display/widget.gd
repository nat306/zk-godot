extends "res://widgets/host/api_widget.gd"
# Pressed key combination and mouse button, ZK gui_chili_display_keys.lua ("Display Keys 2"). Off by default.
# Space is the Zero-K "meta" modifier.

const Style := preload("res://widgets/shared/style.gd")

const MODIFIERS := ["Space", "Ctrl", "Alt", "Shift"]  # order of the text
const KEYS_SIZE := Vector2(380, 64)
const MOUSE_SIZE := Vector2(260, 64)
const KEYS_AT := Vector2(0, 740)
const MOUSE_AT := Vector2(60, 676)
const HIGHLIGHT := Color(1.0, 0.7, 0.0)
const FONT := 36

var keys_panel := Control.new()
var mouse_panel := Control.new()
var text := ""       # shown key combination
var button := 0      # highlighted button: 1 left, 2 middle, 3 right, else none
var held := {}       # modifier name -> true
var buttons := {}    # held mouse buttons 1..3
var pressed := false # a key that is no modifier is held
var pressed_text := ""
var mouse_pressed := false
var key_wait := {}   # {"left": seconds, "value"}: delayed change
var mouse_wait := {}

func start() -> void:
	for panel in [keys_panel, mouse_panel]:
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		api.screen.add_child(panel)
	keys_panel.size = KEYS_SIZE
	mouse_panel.size = MOUSE_SIZE
	keys_panel.draw.connect(_draw_keys)
	mouse_panel.draw.connect(_draw_mouse)
	api.screen.resized.connect(_place)
	api.setting_changed.connect(_setting)
	api.input_seen.connect(_input_seen)
	_place()
	_apply()

func _setting(key: String) -> void:
	if key == "enable":
		_apply()

func _apply() -> void:
	held.clear()
	buttons.clear()
	pressed = false
	mouse_pressed = false
	key_wait = {}
	mouse_wait = {}
	_show_text("")
	_show_button(0)
	keys_panel.visible = api.setting("enable")
	mouse_panel.visible = keys_panel.visible

# Zero-K places, kept inside the window, the mouse display never over the key display.
func _place() -> void:
	var room: Vector2 = api.screen.get_viewport_rect().size
	keys_panel.position = Vector2(KEYS_AT.x, minf(KEYS_AT.y, room.y - KEYS_SIZE.y))
	mouse_panel.position = Vector2(MOUSE_AT.x, minf(MOUSE_AT.y, keys_panel.position.y - MOUSE_SIZE.y))

func _input_seen(input: Dictionary) -> void:
	if not keys_panel.visible:
		return
	match input["kind"]:
		"key":
			_key(input)
		"button":
			if input["pressed"]:
				buttons[input["button"]] = true
				mouse_pressed = true
				mouse_wait = {}
				_show_button(input["button"])
			else:
				buttons.erase(input["button"])
		"reset":  # the window lost the focus: releases do not arrive
			held.clear()
			buttons.clear()
			pressed = false
			_delay_keys("")

func _key(input: Dictionary) -> void:
	var modifier: String = input["modifier"]
	if modifier != "":
		if input["pressed"]:
			held[modifier] = true
		else:
			held.erase(modifier)
	if input["pressed"]:
		var only: bool = input["mod"] and not pressed
		if not only:
			if not pressed:
				pressed_text = input["char"]
			pressed = true
		key_wait = {}
		_show_text(_combination(only))
	else:
		if not input["mod"]:
			pressed = false
		_delay_keys(_combination(not pressed))

func _combination(only: bool) -> String:
	var names := MODIFIERS.filter(func(name): return held.has(name))
	if only:
		return " + ".join(names)
	return "".join(names.map(func(name): return name + " + ")) + pressed_text

func _delay_keys(value: String) -> void:
	key_wait = {"left": api.setting("keyReleaseTimeout"), "value": value}

func _process(delta: float) -> void:
	step(delta)

func step(delta: float) -> void:
	if not keys_panel.visible:
		return
	if mouse_pressed and buttons.keys().all(func(b): return b > 3):
		mouse_pressed = false
		mouse_wait = {"left": api.setting("mouseReleaseTimeout"), "value": 0}
	if not key_wait.is_empty():
		key_wait["left"] -= delta
		if key_wait["left"] <= 0.0:
			_show_text(key_wait["value"])
			key_wait = {}
	if not mouse_wait.is_empty():
		mouse_wait["left"] -= delta
		if mouse_wait["left"] <= 0.0:
			_show_button(mouse_wait["value"])
			mouse_wait = {}

func _show_text(value: String) -> void:
	text = value
	keys_panel.queue_redraw()

func _show_button(value: int) -> void:
	button = value
	mouse_panel.queue_redraw()

func _draw_keys() -> void:
	Style.panel(keys_panel, Rect2(Vector2.ZERO, keys_panel.size))
	_caption(keys_panel, Rect2(Vector2.ZERO, keys_panel.size), text)

# Left 40 %, middle 20 %, right 40 %.
func _draw_mouse() -> void:
	var from := 0.0
	for part in [[1, 0.4, "Left"], [2, 0.2, ""], [3, 0.4, "Right"]]:
		var area := Rect2(from, 0, MOUSE_SIZE.x * part[1], MOUSE_SIZE.y)
		from = area.end.x
		Style.panel(mouse_panel, area.grow(-1.0))
		if button == part[0]:
			Style.box(mouse_panel, area.grow(-3.0), HIGHLIGHT)
			_caption(mouse_panel, area, part[2])

func _caption(canvas: Control, area: Rect2, value: String) -> void:
	if value.is_empty():
		return
	var font := canvas.get_theme_default_font()
	var at := Vector2(area.position.x, area.get_center().y + (font.get_ascent(FONT) - font.get_descent(FONT)) / 2.0)
	canvas.draw_string_outline(font, at, value, HORIZONTAL_ALIGNMENT_CENTER, area.size.x, FONT, 4, Color.BLACK)
	canvas.draw_string(font, at, value, HORIZONTAL_ALIGNMENT_CENTER, area.size.x, FONT, Style.TEXT)
