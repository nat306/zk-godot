extends MeshInstance3D
# Retreat zones on the ground: a white ring with the zone colour inside (ZK draws both on the same circle), a
# pulsing cross as symbol and optionally the player name. Rebuilt only when the zones change.

const LIFT := 8.0      # elmos above the ground
const WIDE := 14.0     # white ring
const NARROW := 7.0    # coloured ring
const PARTS := 48
const SYMBOL := 44.0   # elmos
const PULSE := 40.0 / 30.0  # seconds, ZK: 40 game frames

var drawn: Array = []  # what is shown (tests): per zone {"pos", "radius", "colour", "name"}
var symbols: Array[Sprite3D] = []
var _ground: Callable
var _cross: ImageTexture

func _init() -> void:
	material_override = _material()
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var image := Image.create_empty(24, 24, false, Image.FORMAT_RGBA8)
	for part in [Rect2i(8, 1, 8, 22), Rect2i(1, 8, 22, 8)]:
		image.fill_rect(part, Color.WHITE)
	_cross = ImageTexture.create_from_image(image)

# The next show_zones draws again, also for unchanged zones (new ground).
func forget() -> void:
	drawn = []
	_clear()

func show_zones(zones: Array, ground: Callable) -> void:
	if zones == drawn:
		return
	_clear()
	drawn = zones
	_ground = ground
	if zones.is_empty():
		return
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for zone in zones:
		var center := Vector2(zone["pos"].x, zone["pos"].z)
		_ring(surface, center, zone["radius"], WIDE, Color(1, 1, 1, 0.5))
		_ring(surface, center, zone["radius"], NARROW, zone["colour"])
		_symbol(center, zone["name"], zone["colour"])
	mesh = surface.commit()

func _process(_delta: float) -> void:
	var step := fmod(Time.get_ticks_msec() / 1000.0, PULSE) / PULSE
	var fade := absf(step * 2.0 - 1.0)
	for symbol in symbols:
		symbol.modulate = Color(1.0, fade, fade, minf(fade + 0.1, 1.0))

func _clear() -> void:
	mesh = null
	symbols.clear()
	for child in get_children():
		remove_child(child)
		child.queue_free()

func _symbol(center: Vector2, player: String, colour: Color) -> void:
	var foot: Vector3 = _ground.call(center)
	var symbol := Sprite3D.new()
	symbol.texture = _cross
	symbol.pixel_size = SYMBOL / _cross.get_width()
	symbol.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	symbol.no_depth_test = true
	symbol.position = foot + Vector3(0, SYMBOL, 0)
	add_child(symbol)
	symbols.append(symbol)
	if player != "":
		var label := Label3D.new()
		label.text = player
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.no_depth_test = true
		label.modulate = Color(colour, 1.0)
		label.font_size = 48
		label.pixel_size = 0.6
		label.position = foot + Vector3(0, SYMBOL * 2.0, 0)
		add_child(label)

func _ring(surface: SurfaceTool, center: Vector2, radius: float, width: float, color: Color) -> void:
	for i in PARTS:
		var a := Vector2.from_angle(TAU * i / PARTS)
		var b := Vector2.from_angle(TAU * (i + 1) / PARTS)
		var corners := [a * (radius - width / 2.0), a * (radius + width / 2.0), b * (radius + width / 2.0),
			b * (radius - width / 2.0)].map(func(at: Vector2): return _ground.call(center + at) + Vector3(0, LIFT, 0))
		for k in [0, 1, 2, 0, 2, 3]:
			surface.set_color(color)
			surface.add_vertex(corners[k])

static func _material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.no_depth_test = true  # also behind hills
	return material
