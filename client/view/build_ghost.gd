extends Node3D
# Bauvorschau: Geistkoerper mit Fussabdruck beim Platzieren, geplante Bauplaetze und Metallpunkte.

const Shapes := preload("res://view/shapes.gd")
const UnitCatalog := preload("res://view/unit_catalog.gd")
const UnitModel := preload("res://view/unit_model.gd")
const GOOD := Color(0.3, 1.0, 0.55)
const BAD := Color(1.0, 0.25, 0.2)
const PLAN := Color(0.4, 0.75, 1.0)

var world: Node3D = null  # world_view.gd
var cursor: Node3D = null
var cursor_key := ""
var cursor_def := ""
var row_def := ""
var row: Array = []       # Bauzeile beim Ziehen: [Schluessel, Node3D]
var plans := {}           # Schluessel -> Node3D
var spot_root: Node3D = null
var spot_nodes := []      # [Node3D, Vector4]
var placing_extractor := false
var level_mark: MeshInstance3D = null  # build height: lines from the ground to the chosen level

func show_placement(placement) -> void:
	placing_extractor = false
	if placement == null or not placement.active() or not placement.has_position:
		if cursor != null:
			cursor.visible = false
		_show_level(null)
		placing_extractor = placement != null and placement.active() \
			and world.state.catalog.info(placement.def).get("extractor", false)
		return
	placing_extractor = world.state.catalog.info(placement.def).get("extractor", false)
	var key := "%s %d %s" % [placement.def, placement.facing, placement.valid]
	if key != cursor_key:
		if cursor != null:
			cursor.queue_free()
		cursor = _ghost(placement.def, placement.facing, GOOD if placement.valid else BAD, placement, 0.5)
		cursor_key = key
		add_child(cursor)
	cursor_def = placement.def
	cursor.visible = true
	cursor.position = world.ground(placement.position)
	if placement.height_mode():
		cursor.position.y = placement.level()
	_show_level(placement if placement.height_mode() else null)

# ZK widget:DrawWorld: green outline at the chosen height, corner lines to the ground, blue water outline when
# the level lies below the water surface over land above it.
func _show_level(placement) -> void:
	if placement == null:
		if level_mark != null:
			level_mark.visible = false
		return
	if level_mark == null:
		level_mark = MeshInstance3D.new()
		level_mark.mesh = ImmediateMesh.new()
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.vertex_color_use_as_albedo = true
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		level_mark.material_override = material
		level_mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(level_mark)
	level_mark.visible = true
	var mesh: ImmediateMesh = level_mark.mesh
	mesh.clear_surfaces()
	mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	var at: Vector3 = placement.position
	var half: Vector2 = placement.size_of(placement.def, placement.facing) * 0.5
	var top: float = placement.level()
	var corners := [Vector2(1, 1), Vector2(1, -1), Vector2(-1, -1), Vector2(-1, 1)].map(
		func(c): return Vector3(at.x + c.x * half.x, top, at.z + c.y * half.y))
	var water: bool = world.ground(at).y > 0.0 and top < 0.0
	for i in 4:
		var a: Vector3 = corners[i]
		var b: Vector3 = corners[(i + 1) % 4]
		_line(mesh, a, b, Color(0.2, 1.0, 0.2, 0.9))
		_line(mesh, a, Vector3(a.x, world.ground(a).y, a.z), Color(0.2, 1.0, 0.2, 0.5))
		if water:
			_line(mesh, Vector3(a.x, 0, a.z), Vector3(b.x, 0, b.z), Color(0.2, 0.2, 1.0, 0.8))
	mesh.surface_end()

static func _line(mesh: ImmediateMesh, from: Vector3, to: Vector3, color: Color) -> void:
	for point in [from, to]:
		mesh.surface_set_color(color)
		mesh.surface_add_vertex(point)

# Bauzeile beim Ziehen (placement.line); leer: ausblenden.
func show_row(placement, spots: Array) -> void:
	if not spots.is_empty():
		row_def = placement.def
	while row.size() > spots.size():
		row.pop_back()[1].queue_free()
	for i in spots.size():
		var good: bool = spots[i]["valid"]
		var key := "%s %d %s" % [placement.def, placement.facing, good]
		if i == row.size():
			row.append(["", null])
		if row[i][0] != key:
			if row[i][1] != null:
				row[i][1].queue_free()
			row[i] = [key, _ghost(placement.def, placement.facing, GOOD if good else BAD, placement, 0.5)]
			add_child(row[i][1])
		row[i][1].position = world.ground(spots[i]["position"])

# Gezeigte Bauplaetze (Zeiger und Reihe) als [Typ, Position].
func sites() -> Array:
	var out := []
	if cursor != null and cursor.visible:
		out.append([cursor_def, cursor.position])
	for entry in row:
		out.append([row_def, entry[1].position])
	return out

# Geplante Bauplaetze, solange dort noch keine Einheit steht.
func update_plans(placement) -> void:
	var wanted := {}
	for unit in world.state.orders:
		for o in world.state.orders[unit]:
			if o["type"] == "build" and world.state.unit_at_site(o["def"], o["target"]) < 0:
				wanted["%s %s %d" % [o["def"], o["target"], o["facing"]]] = o
	for key in plans.keys():
		if not wanted.has(key):
			plans[key].queue_free()
			plans.erase(key)
	for key in wanted:
		if not plans.has(key):
			var o: Dictionary = wanted[key]
			var node := _ghost(o["def"], o["facing"], PLAN, placement, 0.28)
			node.position = world.ground(o["target"])
			add_child(node)
			plans[key] = node

func reset_spots() -> void:
	if spot_root != null:
		spot_root.queue_free()
	spot_root = Node3D.new()
	add_child(spot_root)
	spot_nodes.clear()
	for s in world.state.catalog.spots:
		var node := Node3D.new()
		node.add_child(Shapes.instance(Shapes.ring(30.0, 36.0, 6, 0.7), Shapes.glow(Color(0.75, 0.9, 1.0) * 1.6, 0.85)))
		node.add_child(Shapes.instance(Shapes.ring(0.0, 7.0), Shapes.glow(Color(0.85, 0.95, 1.0) * 1.8, 0.8)))
		node.position = world.ground(Vector3(s.x, s.y, s.z)) + Vector3(0, 3.0, 0)
		spot_root.add_child(node)
		spot_nodes.append([node, s])

# Metallpunkte: deutlich beim Setzen eines Extraktors, dezent bei ausgewaehltem Bauer, sonst aus.
func animate(clock: float, builder_selected: bool) -> void:
	if spot_root == null:
		return
	spot_root.visible = placing_extractor or builder_selected
	if not spot_root.visible:
		return
	for entry in spot_nodes:
		var s: Vector4 = entry[1]
		var taken: bool = world.state.unit_at_site("staticmex", Vector3(s.x, s.y, s.z)) >= 0
		var node: Node3D = entry[0]
		node.visible = not taken
		if taken:
			continue
		node.rotation.y = clock * 0.6
		var scale_now := (1.25 + 0.08 * sin(clock * 4.0)) if placing_extractor else 0.8
		node.scale = Vector3(scale_now, 1.0, scale_now)

func _ghost(def: String, facing: int, color: Color, placement, alpha: float) -> Node3D:
	var node := Node3D.new()
	var unit := {"defid": def, "visibility": "own", "team": 0}
	var look: Dictionary = UnitCatalog.look(unit, world.assets, world.state.catalog.info(def))
	var built := UnitModel.build(unit, look, world.assets)
	var model: Node3D = built["node"]
	model.rotation.y = facing * PI / 2.0
	var material := Shapes.glow(color, alpha * 0.8)
	for m in model.find_children("*", "MeshInstance3D", true, false):
		(m as MeshInstance3D).material_override = material
		(m as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.add_child(model)
	var size: Vector2 = placement.size_of(def, facing)
	var plate := Shapes.instance(Shapes.box(size.x, 1.0, size.y), Shapes.glow(color, alpha * 0.55))
	plate.position.y = 2.0
	node.add_child(plate)
	for edge in [[size.x, 2.5, Vector3(0, 3, size.y / 2)], [size.x, 2.5, Vector3(0, 3, -size.y / 2)],
			[2.5, size.y, Vector3(size.x / 2, 3, 0)], [2.5, size.y, Vector3(-size.x / 2, 3, 0)]]:
		var bar := Shapes.instance(Shapes.box(edge[0], 1.5, edge[1]), Shapes.glow(color * 1.5, 0.9))
		bar.position = edge[2]
		node.add_child(bar)
	return node
