extends "res://widgets/host/api_widget.gd"
# Metal and energy inside the circle of a running area reclaim, at the pointer (ZK gui_reclaiminfo.lua).
# Summed only when the circle or the features change.

const ENERGY_COLOUR := Color8(255, 255, 128)
const FONT_DIVISOR := 87.0  # ZK: font size = view width / 87
const FLIP_GAP := 10.0

var row: HBoxContainer
var metal: Label
var energy: Label
var summed: Array = []  # [center, radius, revision] of the shown totals
var sums := 0           # how often features were added up

func start() -> void:
	row = HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 0)
	row.visible = false
	metal = _label(Color.WHITE)
	energy = _label(ENERGY_COLOUR)
	api.screen.add_child(row)

func _label(colour: Color) -> Label:
	var label := Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_color_override("font_color", colour)
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	label.add_theme_constant_override("outline_size", 4)
	row.add_child(label)
	return label

func _process(_delta: float) -> void:
	if api == null or api.intents == null:
		return
	var circle: Dictionary = api.intents.area_circle()
	if circle.get("order", "") != "reclaim" or api.intents.interface_hidden():
		row.visible = false
		return
	var screen := row.get_viewport_rect().size
	var key := [circle["center"], circle["radius"], api.state.features_revision]
	var size := floori(screen.x / FONT_DIVISOR)
	if key != summed or not row.visible or metal.get_theme_font_size("font_size") != size:
		summed = key
		sums += 1
		var total: Dictionary = api.state.reclaim_sum(circle["center"], circle["radius"])
		for label in [metal, energy]:
			label.add_theme_font_size_override("font_size", size)
		metal.text = "    M:%d" % floori(total["metal"])
		energy.text = " E:%d" % floori(total["energy"])
		row.visible = true
		row.reset_size()
	row.position = place(circle["pointer"], row.get_combined_minimum_size(), screen, size)

# Top left corner of the text: it stands on the pointer, flips to the left at the right edge and moves down by
# the font size at the top edge.
static func place(pointer: Vector2, extent: Vector2, screen: Vector2, font_size: int) -> Vector2:
	var at := pointer - Vector2(0, extent.y)
	if pointer.x + extent.x > screen.x:
		at.x -= extent.x + FLIP_GAP
	if pointer.y < 12.0:
		at.y += font_size
	return at
