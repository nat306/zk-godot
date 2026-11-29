extends "res://widgets/host/api_widget.gd"
# Flashing banner after a nuclear launch, ZK gui_chili_nuke_warning.lua. It follows the game's flag only: no
# origin, owner, count or timing; spectators see it too.

const View := preload("res://widgets/nuke_warning/panel.gd")
const FLASH := 0.4  # seconds per colour

var panel: View
var time := 0.0
var bright := false

func start() -> void:
	panel = View.new()
	api.screen.add_child(panel)
	api.state.game_changed.connect(_changed)
	api.setting_changed.connect(func(_key): _apply())
	_apply()
	_changed()

func _apply() -> void:
	panel.configure(api.setting("opacity") / 100.0, int(api.setting("font_size")), api.setting("y_offset"),
		api.setting("huge"))

func _changed() -> void:
	if api.state.nuke_warning and not panel.visible:
		time = 0.0
		bright = false
		panel.flash(bright)
		panel.visible = true

func _process(delta: float) -> void:
	step(delta)

# Colour change every FLASH seconds; the banner leaves at the first change without the flag.
func step(delta: float) -> void:
	if not panel.visible:
		return
	time += delta
	if time < FLASH:
		return
	time = fmod(time, FLASH)
	if not api.state.nuke_warning:
		panel.visible = false
		return
	bright = not bright
	panel.flash(bright)
