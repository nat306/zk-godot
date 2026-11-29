extends "res://widgets/shared/tile.gd"
# Tile that gives something away. A consequential press first arms the tile (red, check mark); only a second
# press after ARM_DELAY_MS and within ARM_MS fires, so that a double click or a stray click gives nothing.
# Right click, leaving the tile or the time running out disarm it.

signal fired(mods: Dictionary)

const ARM_DELAY_MS := 350
const ARM_MS := 4000
const MAX_UNITS := 256  # units of one gift (WorldState.SHARE_UNITS)

var ask := Callable()  # mods -> bool: does this press need the second one? Without it: always
var base_icon := ""
var base_tint := Style.TEXT
var armed_at := -1
var units := []  # the units a unit button would give

func _init(symbol := "", color := Style.TEXT, side := 28.0) -> void:
	super(Vector2(side, side))
	base_icon = symbol
	base_tint = color
	icon = symbol
	tint = color
	clicked.connect(_clicked)
	mouse_exited.connect(disarm)
	set_process(false)

func armed() -> bool:
	return armed_at >= 0

func disarm() -> void:
	_arm(-1)

# Makes this the button giving these units. Any other selection disarms it, so that the second press never gives
# units the first one did not mean. Off, with the reason as tooltip, without units or with more than one gift takes.
func offer_units(ids: Array) -> void:
	if ids != units:
		units = ids.duplicate()
		disarm()
	disabled = units.is_empty() or units.size() > MAX_UNITS
	if units.is_empty():
		tooltip_text = "Select units to give"
	elif disabled:
		tooltip_text = "Too many units: select at most %d to give (%d selected)" % [MAX_UNITS, units.size()]
	else:
		tooltip_text = "Give %d selected units (press twice)" % units.size()
	queue_redraw()

func _clicked(button: int, event: InputEventMouseButton) -> void:
	if button != MOUSE_BUTTON_LEFT or disabled:
		disarm()
		return
	var mods := {"ctrl": event.ctrl_pressed, "shift": event.shift_pressed, "alt": event.alt_pressed}
	if ask.is_valid() and not ask.call(mods):
		disarm()
		fired.emit(mods)
	elif not armed():
		_arm(Time.get_ticks_msec())
	elif Time.get_ticks_msec() - armed_at >= ARM_DELAY_MS:
		disarm()
		fired.emit(mods)

func _arm(at: int) -> void:
	armed_at = at
	icon = "check" if armed() else base_icon
	tint = Style.BAD if armed() else base_tint
	active = armed()
	set_process(armed())
	queue_redraw()

func _process(_delta: float) -> void:
	if Time.get_ticks_msec() - armed_at > ARM_MS or not is_visible_in_tree():
		disarm()
