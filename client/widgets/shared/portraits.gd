extends Node
# Pictures for tiles. Per unit type the build picture from the foreign assets, else the model rendered once in
# its own small viewport (not without graphics, headless: then the tiles show short names).
# Command icons only come from the foreign assets, else the widget draws its own.

const CommandPictures := preload("res://widgets/shared/command_pictures.gd")
const UnitCatalog := preload("res://view/unit_catalog.gd")
const UnitModel := preload("res://view/unit_model.gd")
const SIZE := 128

var assets: RefCounted = null
var state: RefCounted = null  # world_state.gd
var cache := {}  # defid -> SubViewport

func texture(def: String) -> Texture2D:
	if def == "":
		return null
	var original: Texture2D = assets.icon("builds", def) if assets != null else null
	if original != null:
		return original
	if DisplayServer.get_name() == "headless":
		return null
	if not cache.has(def):
		cache[def] = _render(def)
	return cache[def].get_texture()

# Icon of a command; for a state the one of value out of count values. null without mapping or file.
func command_icon(action: String, value := -1, count := 0) -> Texture2D:
	var name: String = CommandPictures.picture(action, value, count)
	return assets.icon("commands", name) if assets != null and name != "" else null

# Rank picture of Zero-K ("rank1", "star", ...), null without the foreign assets.
func rank_icon(file: String) -> Texture2D:
	return assets.icon("ranks", file) if assets != null else null

## Reply sounds of a unit type and one of them, from the foreign assets; {} and null without.
func unit_sounds(def: String, commander: bool) -> Dictionary:
	return assets.unit_sounds(def, commander) if assets != null else {}

func sound(name: String) -> AudioStream:
	return assets.sound(name) if assets != null else null

func clear() -> void:
	for view in cache.values():
		view.queue_free()
	cache.clear()

func _render(def: String) -> SubViewport:
	var view := SubViewport.new()
	view.size = Vector2i(SIZE, SIZE)
	view.own_world_3d = true
	view.transparent_bg = true
	view.msaa_3d = Viewport.MSAA_4X
	view.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(view)
	var unit := {"defid": def, "visibility": "own", "team": 0}
	var look: Dictionary = UnitCatalog.look(unit, assets, state.catalog.info(def))
	var model: Node3D = UnitModel.build(unit, look, assets)["node"]
	model.rotation.y = 0.65
	view.add_child(model)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_CLEAR_COLOR
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.62, 0.68, 0.8)
	env.environment.ambient_light_energy = 0.75
	view.add_child(env)
	for light_setup in [[Vector3(-42, -35, 0), 1.5], [Vector3(-12, 130, 0), 0.7]]:
		var light := DirectionalLight3D.new()
		light.rotation_degrees = light_setup[0]
		light.light_energy = light_setup[1]
		view.add_child(light)
	var box := _bounds(model)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = maxf(8.0, box.size.length() * 0.82)
	camera.far = 20000.0
	view.add_child(camera)
	var middle := box.get_center()
	camera.look_at_from_position(middle + Vector3(0, 0.55, 1.0).normalized() * 2000.0, middle, Vector3.UP)
	return view

# Huelle der sichtbaren Netze ueber dem Boden.
static func _bounds(root: Node3D) -> AABB:
	var box := AABB()
	var first := true
	for m in root.find_children("*", "MeshInstance3D", true, false):
		var mi := m as MeshInstance3D
		if mi.mesh == null or not mi.visible:
			continue
		var part := mi.global_transform * mi.get_aabb()
		box = part if first else box.merge(part)
		first = false
	if box.position.y < 0.0:
		box.size.y = maxf(1.0, box.end.y)
		box.position.y = 0.0
	return box
