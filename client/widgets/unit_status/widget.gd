extends "res://widgets/host/api_widget.gd"
# One centred row of icons above each unit (ZK unit_icons.lua), fed through api.unit_icons by other widgets.
# The row stands in the world and faces the camera, so it shrinks with the distance. All icons with the same
# picture are one MultiMesh; per frame only units whose icons changed or that moved are written. Hidden names
# stay in the buffers: every instance carries the names of its row as bits and the shader leaves out the hidden
# ones and centres the rest, so showing or hiding a name writes no row.

const Billboard := preload("res://widgets/unit_status/billboard.gdshader")
const FAR := AABB(Vector3(-1e5, -1e5, -1e5), Vector3(2e5, 2e5, 2e5))
const STRIDE := 20  # floats per instance: transform rows (12), colour (4), custom data (4)
const NAME_BITS := 11  # as many as a half float of the compatibility renderer holds exactly; as in the shader

class Batch:
	var node: MultiMeshInstance3D
	var data := PackedFloat32Array()  # the MultiMesh buffer, uploaded as a whole when something changed
	var used := 0                     # slots drawn, freed ones among them (all zero)
	var free := PackedInt32Array()    # freed slots below used, taken again first
	var dirty := true

var quad := QuadMesh.new()
var batches := {}  # picture -> Batch
var placed := {}   # unit id -> {"at": Vector3 or null, "icons": [[Batch, instance]]}
var drawn := -1    # layout of api.unit_icons that placed shows
var bits := {}     # name -> its bit in the instances, given at first sight until the next rebuild
var mask := 0      # bits of the hidden names, as the materials have it

func start() -> void:
	process_priority = 20  # after the units have moved and the suppliers have run
	api.setting_changed.connect(func(_key): _resize())

func _resize() -> void:
	for batch in batches.values():
		batch.node.material_override.set_shader_parameter("size", float(api.setting("size")))

func _process(_delta: float) -> void:
	if api == null or api.world == null:
		return
	api.world.visible = not api.interface_hidden() \
		and (api.setting("when_zoomed_out") or not api.map.far_icons())
	if not api.world.visible:
		return
	if drawn != api.unit_icons.layout:
		rebuild()
	elif not api.unit_icons.changed.is_empty():
		update(api.unit_icons.changed.keys())
	_apply_hidden()
	follow()

func _apply_hidden() -> void:
	var wanted := 0
	for name in api.unit_icons.hidden:
		wanted |= bits.get(name, 0)
	if wanted != mask:
		mask = wanted
		for batch in batches.values():
			batch.node.material_override.set_shader_parameter("hidden_mask", mask)

func _bit(name: String) -> int:
	if not bits.has(name):
		if bits.size() >= NAME_BITS:
			push_warning("unit_status: more than %d icon names, '%s' cannot be hidden" % [NAME_BITS, name])
		bits[name] = 1 << bits.size() if bits.size() < NAME_BITS else 0
	return bits[name]

# All rows anew.
func rebuild() -> void:
	drawn = api.unit_icons.layout
	placed.clear()
	bits.clear()
	for batch in batches.values():
		batch.used = 0
		batch.free.clear()
		batch.dirty = true
	update(api.unit_icons.units.keys())
	for picture in batches.keys():
		if batches[picture].used == 0:
			batches[picture].node.queue_free()
			batches.erase(picture)

# The rows of these units anew.
func update(units: Array) -> void:
	var names: Array = api.unit_icons.all_names()  # sorted once for all units
	var row := []
	for unit in units:
		_drop(unit)
		var icons: Dictionary = api.unit_icons.units.get(unit, {})
		row.clear()
		for name in names:
			if icons.has(name):
				row.append(name)
		if row.is_empty():
			continue
		var taken := []
		var all := 0
		for name in row:
			all |= _bit(name)
		var left := 0
		for name in row:
			var icon: Dictionary = icons[name]
			var batch: Batch = batches.get(icon["picture"])
			if batch == null:
				batch = _batch(icon["picture"])
			var own := _bit(name)
			taken.append([batch, _take(batch, icon["colour"], Vector3(left, own, all & ~(left | own)),
				api.unit_icons.pulsing.has(name))])
			left |= own
		placed[unit] = {"at": null, "icons": taken}
	api.unit_icons.changed.clear()
	for batch in batches.values():
		batch.node.multimesh.visible_instance_count = batch.used

# A slot of the batch, written but not yet placed (all zero transform: not drawn).
func _take(batch: Batch, colour: Color, names: Vector3, pulsing: bool) -> int:
	var slot := batch.used
	if batch.free.is_empty():
		batch.used += 1
		var mesh: MultiMesh = batch.node.multimesh
		if batch.used > mesh.instance_count:
			mesh.instance_count = batch.used + batch.used / 4 + 4  # room to grow without a new buffer
			batch.data.resize(mesh.instance_count * STRIDE)
	else:
		slot = batch.free[-1]
		batch.free.remove_at(batch.free.size() - 1)
	var base := slot * STRIDE
	for i in 12:
		batch.data[base + i] = 0.0
	batch.data[base + 12] = colour.r
	batch.data[base + 13] = colour.g
	batch.data[base + 14] = colour.b
	batch.data[base + 15] = colour.a
	batch.data[base + 16] = names.x  # bits of the names left of this icon, of its own name, right of it
	batch.data[base + 17] = names.y
	batch.data[base + 18] = names.z
	batch.data[base + 19] = 1.0 if pulsing else 0.0
	batch.dirty = true
	return slot

func _drop(unit: int) -> void:
	if not placed.has(unit):
		return
	for icon in placed[unit]["icons"]:
		var batch: Batch = icon[0]
		var base: int = icon[1] * STRIDE
		for i in STRIDE:
			batch.data[base + i] = 0.0
		batch.free.append(icon[1])
		batch.dirty = true
	placed.erase(unit)

func follow() -> void:
	for id in placed:
		var unit: Dictionary = placed[id]
		var at = api.map.unit_top(id)
		if at == unit["at"]:
			continue
		unit["at"] = at
		for icon in unit["icons"]:
			_place(icon[0], icon[1], at)
	for batch in batches.values():
		if batch.dirty:
			batch.dirty = false
			batch.node.multimesh.buffer = batch.data

# Unit transform at the place; all zero (nothing drawn) without one.
func _place(batch: Batch, instance: int, at: Variant) -> void:
	var base := instance * STRIDE
	var scale := 0.0 if at == null else 1.0
	var origin: Vector3 = Vector3.ZERO if at == null else at
	batch.data[base] = scale
	batch.data[base + 3] = origin.x
	batch.data[base + 5] = scale
	batch.data[base + 7] = origin.y
	batch.data[base + 10] = scale
	batch.data[base + 11] = origin.z
	batch.dirty = true

func _batch(picture: Texture2D) -> Batch:
	var mesh := MultiMesh.new()
	mesh.transform_format = MultiMesh.TRANSFORM_3D
	mesh.use_colors = true
	mesh.use_custom_data = true
	mesh.mesh = quad
	mesh.custom_aabb = FAR
	var material := ShaderMaterial.new()
	material.shader = Billboard
	material.render_priority = 100
	material.set_shader_parameter("picture", picture)
	material.set_shader_parameter("size", float(api.setting("size")))
	material.set_shader_parameter("hidden_mask", mask)
	var node := MultiMeshInstance3D.new()
	node.multimesh = mesh
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.custom_aabb = FAR
	api.world.add_child(node)
	var batch := Batch.new()
	batch.node = node
	batches[picture] = batch
	return batch
