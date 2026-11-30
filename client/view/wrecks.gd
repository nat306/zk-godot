extends Node3D
## Wrecks and debris on the ground (state/features.gd). One MultiMesh per model and map cell, rebuilt only when
## its content changes, so a battlefield full of wrecks costs a few draw calls and nothing per frame.
## Metal highlight: each instance carries its colour; showing it only flips a shader switch. Features without a
## model of their own (rocks) that hold metal are drawn as simple marks, visible only while highlighting.

const Features := preload("res://state/features.gd")
const UnitModel := preload("res://view/unit_model.gd")
const Graphics := preload("res://view/graphics.gd")
const SHADER := preload("res://view/wreck.gdshader")

const CELL := 2048.0        # elmos
const COOLING := 9.0        # seconds a fresh wreck glows
const RECENT := 3.0         # seconds between a destruction and the report of its wreck
const NEAR := 64.0          # elmos between them
const FALLBACK := "?"       # key of the own block shape (no usable asset)
const MARK := "*"           # key of the mark of a feature with metal and no model
const MIN_METAL := 1.0      # only more metal than this is highlighted (ZK gui_metal_features_gl4.lua)
const GENERIC := ["debris", "dead", "wreck", "heap"]
const SUFFIX := "_d"        # wrecks named like this; GENERIC and SUFFIX select what the bridge sends (Features.WORDS)

var terrain: Object = null  # height_at(x, z)
var assets: RefCounted = null
var features: Features = null

var cells := {}     # "model x z" -> {"node": MultiMeshInstance3D, "model": String, "ids": {id: true}}
var placed := {}    # id -> cell key
var born := {}      # id -> destruction time of a fresh wreck
var meshes := {}    # model key -> Mesh
var materials := {} # texture pair -> ShaderMaterial
var recent: Array = []  # [seconds, Vector3] of destroyed units
var clock := 0.0
var hot_until := 0.0
var highlighting := false
var written := {}  # id -> instance data of its multimesh (headless runs cannot read it back)
var _slots := {}  # id -> instance index in its cell
var _dirty := {}

func setup(state: Features, ground: Object, external: RefCounted) -> void:
	features = state
	terrain = ground
	assets = external
	features.changed.connect(_changed)
	features.resources_changed.connect(_resources)

## Colour of the metal highlight (ZK gui_metal_features_gl4.lua AddFeature); black: not highlighted.
static func metal_color(metal: float) -> Color:
	if not metal > MIN_METAL:
		return Color(0, 0, 0)
	var x100 := 80.0 / (80.0 + metal)
	var x1000 := 1000.0 / (1000.0 + metal)
	return Color(1.0 - x1000, x1000 - x100, x100)

func set_highlight(on: bool) -> void:
	if on == highlighting:
		return
	highlighting = on
	for m: ShaderMaterial in materials.values():
		m.set_shader_parameter("highlight", on)
	for cell in cells.values():
		if cell["model"] == MARK:
			(cell["node"] as Node3D).visible = on

func _resources(ids: Array) -> void:
	for id in ids:
		var key: String = placed.get(id, "")
		if key == "":  # a feature without a model that holds metal now
			if features.items.has(id) and features.items[id]["metal"] > MIN_METAL:
				_changed([id], [], false)
			continue
		if cells[key]["model"] == MARK and features.items[id]["metal"] <= MIN_METAL:
			_changed([id], [], false)  # nothing left to mark
			continue
		_write((cells[key]["node"] as MultiMeshInstance3D).multimesh, id)

# Instance data: destruction time and highlight colour.
func _write(multi: MultiMesh, id: int) -> void:
	var c := metal_color(features.items[id]["metal"])
	written[id] = Color(born.get(id, -1000.0), c.r, c.g, c.b)
	multi.set_instance_custom_data(_slots[id], written[id])

## A unit was destroyed here: a wreck reported at this place shortly after is still hot.
func destroyed(at: Vector3) -> void:
	recent.append([clock, at])
	if recent.size() > 64:
		recent.pop_front()

## Drops every node and cache (map change); the known features are placed again.
func rebuild() -> void:
	_drop_all()
	meshes.clear()
	materials.clear()
	if features != null:
		_changed(features.items.keys(), [], false)

func animate(delta: float) -> void:
	clock += delta
	if clock < hot_until + delta:
		for m: ShaderMaterial in materials.values():
			m.set_shader_parameter("now", clock)

func count() -> int:
	return placed.size()

func _drop_all() -> void:
	for cell in cells.values():
		(cell["node"] as Node).queue_free()
	cells.clear()
	placed.clear()
	_slots.clear()
	written.clear()
	born.clear()
	_dirty.clear()

func _changed(added: Array, removed: Array, full: bool) -> void:
	if full:
		_drop_all()
	for id in removed:
		_remove(id)
		born.erase(id)
	while not recent.is_empty() and clock - recent[0][0] > RECENT:
		recent.pop_front()
	for id in added:
		_remove(id)
		var item: Dictionary = features.items.get(id, {})
		if item.is_empty():
			continue
		var model := _model_for(item)
		if model == "":
			continue
		var p: Vector2 = item["pos"]
		var key := "%s %d %d" % [model, floori(p.x / CELL), floori(p.y / CELL)]
		if not cells.has(key):
			cells[key] = _cell(model)
		cells[key]["ids"][id] = true
		placed[id] = key
		_dirty[key] = true
		for r in recent:
			var at: Vector3 = r[1]
			if Vector2(at.x, at.z).distance_to(p) <= NEAR:
				born[id] = r[0]
				hot_until = maxf(hot_until, r[0] + COOLING)
				break
	for key in _dirty:
		_fill(key)
	_dirty.clear()

func _remove(id: int) -> void:
	var key: String = placed.get(id, "")
	if key == "":
		return
	placed.erase(id)
	_slots.erase(id)
	written.erase(id)
	cells[key]["ids"].erase(id)
	_dirty[key] = true

# Key of the mesh to draw: the model itself, a generic debris heap for wrecks of units without converted
# assets, the own block shape without assets; for features the client cannot show (trees, rocks) the mark if
# they hold metal, else "".
func _model_for(item: Dictionary) -> String:
	var name: String = item["model"]
	var known: Dictionary = assets.wreck_info(name) if assets != null else {}
	if not known.is_empty() and _mesh(name) != null:
		return name
	if not (name.ends_with(SUFFIX) or GENERIC.any(func(word): return name.contains(word))):
		return MARK if item.get("metal", 0.0) > MIN_METAL and _mesh(MARK) != null else ""
	var side := clampi(roundi(item["size"] / 16.0), 2, 4)
	for stem in ["debris%dx%da" % [side, side], "debris%dx%dc" % [side, side], "debris2x2a"]:
		if assets != null and not assets.wreck_info(stem).is_empty() and _mesh(stem) != null:
			return stem
	return FALLBACK

func _mesh(model: String) -> Mesh:
	if meshes.has(model):
		return meshes[model]
	var mesh: Mesh = null
	if model == MARK:
		var crystal := SphereMesh.new()
		crystal.radius = 9.0
		crystal.height = 16.0
		crystal.radial_segments = 6
		crystal.rings = 2
		crystal.material = _material({})
		mesh = crystal
	elif model == FALLBACK:
		var block := BoxMesh.new()
		block.size = Vector3(18, 7, 14)
		block.material = _material({})
		mesh = block
	else:
		mesh = _merged(model)
	meshes[model] = mesh
	return mesh

# All pieces of the model in their rest position as one surface.
func _merged(model: String) -> Mesh:
	var scene: Node3D = assets.instance_wreck(model)
	if scene == null:
		return null
	UnitModel._hide_unused(scene)
	var tool := SurfaceTool.new()
	var parts := 0
	for n in scene.find_children("*", "MeshInstance3D", true, false):
		var part := n as MeshInstance3D
		if part.mesh == null:
			continue
		var xform := part.transform
		var parent := part.get_parent()
		while parent != null and parent != scene:
			xform = (parent as Node3D).transform * xform
			parent = parent.get_parent()
		for surface in part.mesh.get_surface_count():
			tool.append_from(part.mesh, surface, xform)
			parts += 1
	scene.free()
	if parts == 0:
		return null
	var mesh := tool.commit()
	mesh.surface_set_material(0, _material(assets.wreck_info(model)))
	return mesh

func _material(info: Dictionary) -> Material:
	var key := "%s %s" % [info.get("color"), info.get("other")]
	if not materials.has(key):
		var m := ShaderMaterial.new()
		m.shader = SHADER
		m.set_shader_parameter("highlight", highlighting)
		if info.is_empty():  # own shapes: plain dark colour
			m.set_shader_parameter("tint", Color(0.13, 0.11, 0.1))
		else:
			m.set_shader_parameter("color_tex", assets.texture(info, "color", true, true))
		if info.has("other"):
			m.set_shader_parameter("other_tex", assets.texture(info, "other", true, true))
		m.set_shader_parameter("cooling", COOLING)
		m.set_shader_parameter("now", clock)
		materials[key] = m
	return materials[key]

func _cell(model: String) -> Dictionary:
	var multi := MultiMesh.new()
	multi.transform_format = MultiMesh.TRANSFORM_3D
	multi.use_custom_data = true
	multi.mesh = _mesh(model)
	var node := MultiMeshInstance3D.new()
	node.multimesh = multi
	node.layers = UnitModel.LAYERS  # lit like units, scorch decals stay on the ground
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if Graphics.tier() >= 2 \
			else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if model == MARK:
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.visible = highlighting
	add_child(node)
	return {"node": node, "model": model, "ids": {}}

func _fill(key: String) -> void:
	var cell: Dictionary = cells.get(key, {})
	if cell.is_empty():
		return
	var node: MultiMeshInstance3D = cell["node"]
	var ids: Array = cell["ids"].keys()
	if ids.is_empty():
		node.queue_free()
		cells.erase(key)
		return
	var multi := node.multimesh
	multi.instance_count = ids.size()
	for i in ids.size():
		var item: Dictionary = features.items[ids[i]]
		var at := transform_for(item["pos"], item["dir"])
		if cell["model"] == MARK:
			at.basis = at.basis.scaled(Vector3.ONE * clampf(item["size"] / 24.0, 0.7, 3.0))
		_slots[ids[i]] = i
		multi.set_instance_transform(i, at)
		_write(multi, ids[i])

## Standing on the ground, turned to the heading and leaning a little with the slope.
func transform_for(p: Vector2, heading: float) -> Transform3D:
	var y := 0.0
	var up := Vector3.UP
	if terrain != null:
		y = terrain.height_at(p.x, p.y)
		up = Vector3(terrain.height_at(p.x - 12, p.y) - terrain.height_at(p.x + 12, p.y), 24.0,
				terrain.height_at(p.x, p.y - 12) - terrain.height_at(p.x, p.y + 12)).normalized()
		up = Vector3.UP.slerp(up, 0.7).normalized()
	var basis := Basis(Quaternion(Vector3.UP, up)) * Basis(Vector3.UP, heading)
	return Transform3D(basis, Vector3(p.x, y, p.y))
