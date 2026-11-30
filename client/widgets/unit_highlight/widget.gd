extends "res://widgets/host/api_widget.gd"
# Highlights the unit under the pointer in the colour of its side (ZK gui_highlight_unit_gl4.lua). An overlay
# material on that one model; nothing else is touched.

const SHADER := preload("res://widgets/unit_highlight/highlight.gdshader")
# ZK TeamColorConfig.lua, default mode.
const MY_COLOUR := Color8(50, 250, 50)
const ALLY_COLOUR := Color8(50, 110, 255)
const ENEMY_COLOUR := Color8(255, 65, 65)
const FADE := 0.05  # seconds to fade in and out

var entries: Array = []  # {"id", "model", "material", "parts", "level", "on"}; at most one is "on"

# Colour of the side, mixed towards white by the saturation.
static func mixed(colour: Color, saturation: float) -> Color:
	var white := 1.0 - saturation
	return Color(colour.r * saturation + white, colour.g * saturation + white, colour.b * saturation + white)

func side_colour(id: int) -> Color:
	var visibility: String = api.state.unit(id).get("visibility", "enemy")
	var colour := ENEMY_COLOUR
	if visibility == "own" and not api.state.spectator and not api.setting("self_as_ally"):
		colour = MY_COLOUR
	elif visibility in ["own", "ally"]:
		colour = ALLY_COLOUR
	return mixed(colour, api.setting("saturation"))

func _process(delta: float) -> void:
	if api == null or api.intents == null:
		return
	var strength: float = api.setting("strength")
	var id: int = api.intents.hovered_unit() if strength > 0.0 else -1
	# A radar contact is not drawn as its model and does not glow (ZK gfx_highlight_api_gl4.lua, drawFlag).
	var shown: bool = id >= 0 and api.state.unit(id).get("visibility") != "radar"
	var model: Node3D = api.intents.unit_model(id) if shown else null
	var current: Dictionary = {}
	for entry in entries:
		entry["on"] = model != null and is_instance_valid(entry["model"]) and entry["model"] == model
		if entry["on"]:
			current = entry
	if model != null and current.is_empty():
		current = _add(id, model)
	if not current.is_empty():
		current["material"].set_shader_parameter("colour", side_colour(id))
		current["material"].set_shader_parameter("strength", strength)
	for i in range(entries.size() - 1, -1, -1):
		var entry: Dictionary = entries[i]
		var level: float = move_toward(entry["level"], 1.0 if entry["on"] else 0.0, delta / FADE)
		if not is_instance_valid(entry["model"]) or not entry["on"] and level <= 0.0:
			_remove(entry)
			entries.remove_at(i)
		elif level != entry["level"]:
			entry["level"] = level
			entry["material"].set_shader_parameter("fade", level)

func _add(id: int, model: Node3D) -> Dictionary:
	var material := ShaderMaterial.new()
	material.shader = SHADER
	var parts: Array = api.intents.model_meshes(model)
	for part: MeshInstance3D in parts:
		part.material_overlay = material
	var entry := {"id": id, "model": model, "material": material, "parts": parts, "level": 0.0, "on": true}
	entries.append(entry)
	return entry

func _remove(entry: Dictionary) -> void:
	for part in entry["parts"]:
		if is_instance_valid(part) and part.material_overlay == entry["material"]:
			part.material_overlay = null

func stop() -> void:
	for entry in entries:
		_remove(entry)
	entries.clear()
