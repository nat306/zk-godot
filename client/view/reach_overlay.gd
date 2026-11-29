extends Node3D
# Range and aim previews after Zero-K, drawn as ground-following rings:
#   defence   rings of fixed defences (gui_defenserange.lua: types, colours and default visibility)
#   selection weapon ranges (unit_show_selected_range.lua, off by default) and decloak radius
#             (unit_decloak_range.lua) of the selected own units
#   cursor    blast radius at the build site (gui_blastradius.lua) and, while aiming an attack, area of effect
#             and spread at the pointer (gui_attack_aoe.lua, spread simplified to a circle)
# One mesh and draw call per layer, rebuilt only when its rings change; the width in pixels is applied in the
# vertex shader, so zooming rebuilds nothing.

const Reach := preload("res://state/reach.gd")
const ID := "reach"
const SETTINGS := [{"schluessel": "weapons", "typ": "bool", "standard": false}]  # ZK default: off
const REFRESH := 0.1      # s between looks at the selection, 0.25 s for the defences
const DEFENCE_REFRESH := 0.25
# Snapshot and sight grid are not simultaneous: a remembered enemy defence is only dropped once its place has been
# in sight without it for CONFIRM seconds of arriving data. MAX_STEP: a hitch must not count as confirmation.
const CONFIRM := 2.0
const MAX_STEP := 0.5
const MAX_SELECTED := 96  # rings per kind of the selection
const LIFT := 6.0
const WIDTH := 2.0        # pixels
const ALPHA := 0.35

# gui_defenserange.lua: class and colour per type. The radius is the first weapon range, except where noted.
const GROUND := "ground"
const AIR := "air"
const NUKE := "nuke"
const SHIELD := "shield"
const RADAR := "radar"
const MIXED := "mixed"
const RED := Color(1.0, 0.0, 0.0)
const DEFENCES := {
	"staticantinuke": [NUKE, Color(1, 1, 1)],
	"turretemp": [GROUND, Color(1, 0.56, 0)], "turretriot": [GROUND, Color(1, 0.54, 0)],
	"turretgauss": [GROUND, RED], "mahlazer": [GROUND, RED], "turretantiheavy": [GROUND, Color(1, 0.47, 0)],
	"staticheavyarty": [GROUND, Color(1, 0.3, 0)], "tacnuke": [GROUND, Color(1, 0.4, 0)],
	"turretlaser": [GROUND, RED], "turretheavylaser": [GROUND, Color(1, 0.15, 0)],
	"turretheavy": [GROUND, Color(1, 0.47, 0)], "staticarty": [GROUND, Color(1, 0.13, 0)],
	"turrettorp": [GROUND, RED], "turretimpulse": [GROUND, RED],
	"turretaafar": [AIR, Color(0, 0.56, 0.44)], "turretaalaser": [AIR, Color(0, 0.8, 0.2)],
	"turretaaflak": [AIR, Color(0, 0.43, 0.57)], "turretaaheavy": [AIR, Color(0, 0, 1)],
	"turretaaclose": [AIR, Color(0, 0, 1)],
	"turretmissile": [MIXED, RED],
	"staticshield": [SHIELD, Color(1, 0, 1)],
	"staticradar": [RADAR, Color(0, 0.8, 0)], "staticheavyradar": [RADAR, Color(0, 0.8, 0)],
}
const SECOND := Color(0.0, 1.0, 0.0)  # mixed: second ring 3 elmos further out
# The missile silo shows the reach of its tactical missile; the missile itself shows nothing.
const REMAP := {"staticmissilesilo": "tacnuke"}
const IGNORED := ["tacnuke"]
const SHOWN := {"enemy": [GROUND, AIR, NUKE, SHIELD, MIXED], "own": [NUKE]}  # ZK defaults

const CLOAKED := Color(0.4, 0.4, 0.9)
const WANT_CLOAK := Color(0.9, 0.5, 0.3)
# gui_blastradius.lua: these show their blast without holding Space.
const ALWAYS_BLAST := ["energyfusion", "energysingu", "staticcon", "staticnuke", "energygeo"]
const BLAST := Color(1.0, 0.1, 0.0)
const BLAST_UPGRADED := Color(1.0, 0.85, 0.0)
const AOE := Color(1.0, 0.0, 0.0)
const SPREAD := Color(1.0, 0.9, 0.1)

const SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_test_disabled, shadows_disabled, fog_disabled;
uniform float width = 1.5;
void vertex() {
	float depth = length((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
	VERTEX += NORMAL * UV.x * width * depth
		/ (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y);
}
void fragment() {
	ALBEDO = COLOR.rgb;
	ALPHA = COLOR.a;
}
"""

var world: Node3D = null   # world_view.gd
var settings: RefCounted = null
# Shown rings per layer: [x, z, radius, Color]
var rings := {"defence": [], "selection": [], "cursor": []}
var builds := {"defence": 0, "selection": 0, "cursor": 0}  # mesh rebuilds
var known := {}             # defences seen: id -> {"defid", "pos", "team": "enemy"|"own"}
var _gone := {}             # remembered enemy defences missing in sight: id -> seconds confirmed
var _checked_frame := -1    # game frame at the last look at the defences
var _meshes := {}
var _selection_age := REFRESH
var _defence_age := DEFENCE_REFRESH

func _init(view: Node3D) -> void:
	world = view
	var shader := Shader.new()
	shader.code = SHADER
	var material := ShaderMaterial.new()
	material.shader = shader
	material.set_shader_parameter("width", WIDTH)
	for layer in rings:
		var drawing := MeshInstance3D.new()
		drawing.mesh = ArrayMesh.new()
		drawing.material_override = material
		drawing.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(drawing)
		_meshes[layer] = drawing
	view.state.map_changed.connect(_reset)
	view.state.catalog_changed.connect(_catalog_changed)
	view.state.unit_killed.connect(_forget)  # seen dying: gone at once, as widget:UnitDestroyed
	view.state.sight.alliance_changed.connect(_forget_all)  # a spectator's memory of the other side
	view.state.selection_changed.connect(func(): _selection_age = REFRESH)

func bind(store: RefCounted) -> void:
	settings = store
	settings.declare(ID, SETTINGS)

func mesh_of(layer: String) -> ArrayMesh:
	return _meshes[layer].mesh

func _reset() -> void:
	_forget_all()
	for layer in rings:
		rings[layer] = []
		mesh_of(layer).clear_surfaces()
	_selection_age = REFRESH
	_defence_age = DEFENCE_REFRESH

func _forget(id: int) -> void:
	known.erase(id)
	_gone.erase(id)

func _forget_all() -> void:
	known.clear()
	_gone.clear()

func _catalog_changed() -> void:
	if world.state.catalog.units.is_empty():  # connection lost
		_reset()
	_selection_age = REFRESH
	_defence_age = DEFENCE_REFRESH

func update(delta: float) -> void:
	_selection_age += delta
	_defence_age += delta
	if _defence_age >= DEFENCE_REFRESH:
		_show("defence", defence_rings(_defence_age))
		_defence_age = 0.0
	if _selection_age >= REFRESH:
		_selection_age = 0.0
		_show("selection", selection_rings())

# order: the controls' target mode, point: ground under the pointer or null, meta: Space or Meta held.
func update_cursor(order: String, point, placement: RefCounted, meta: bool) -> void:
	_show("cursor", cursor_rings(order, point, placement, meta))

# elapsed: seconds since the last call.
func defence_rings(elapsed := 0.0) -> Array:
	var state: RefCounted = world.state
	var fresh: bool = state.frame != _checked_frame  # no new data (pause, stalled link): nothing is confirmed
	_checked_frame = state.frame
	for id in state.units:
		var unit: Dictionary = state.units[id]
		var defid: String = unit["defid"]
		if defid == "":
			continue  # untyped radar contact: what was seen there before stays
		if DEFENCES.has(defid) or REMAP.has(defid):
			known[id] = {"defid": defid, "pos": unit["pos"],
				"team": "enemy" if unit["visibility"] in ["enemy", "radar"] else "own"}
		else:
			_forget(id)
	for id in known.keys():
		if state.units.has(id):
			_gone.erase(id)
			continue
		# Gone from the snapshot: an enemy defence stays until its place stays in sight without it.
		if known[id]["team"] != "enemy":
			_forget(id)
		elif not _in_sight(known[id]["pos"]):
			_gone.erase(id)
		elif not _gone.has(id):
			_gone[id] = 0.0
		elif fresh:
			_gone[id] += minf(elapsed, MAX_STEP)
			if _gone[id] >= CONFIRM:
				_forget(id)
	var out := []
	for id in known:
		var entry: Dictionary = known[id]
		var type: String = REMAP.get(entry["defid"], entry["defid"])
		if entry["defid"] in IGNORED:  # the tactical missile itself
			continue
		var look: Array = DEFENCES[type]
		if not look[0] in SHOWN[entry["team"]]:
			continue
		var data: Dictionary = state.catalog.info(type)
		var radius := 0.0
		match look[0]:
			NUKE, SHIELD:
				radius = data.get("coverage", 0.0)
			RADAR:
				radius = data.get("sensors", {}).get("radar", 0.0)
			_:
				var ranges: Array = data.get("weapon_ranges", [])
				radius = ranges[0] if not ranges.is_empty() else 0.0
		if radius <= 0.0:
			continue
		var p: Vector3 = entry["pos"]
		out.append([p.x, p.z, radius, Color(look[1], ALPHA)])
		if look[0] == MIXED:
			out.append([p.x, p.z, radius + 3.0, Color(SECOND, ALPHA)])
	return out

# The grid is measured at cell centres: all four centres around the place must be in sight, so that a defence
# just beyond the edge of sight does not count as seen.
func _in_sight(p: Vector3) -> bool:
	var sight: RefCounted = world.state.sight
	if not sight.known:
		return false
	var first := Vector2i((Vector2(p.x, p.z) / sight.cell - Vector2(0.5, 0.5)).floor())
	for offset in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
		var cell: Vector2i = (first + offset).clamp(Vector2i.ZERO, sight.size - Vector2i.ONE)
		if sight.image.get_pixelv(cell).r <= 0.5:
			return false
	return true

func selection_rings() -> Array:
	var state: RefCounted = world.state
	var weapons: bool = settings != null and settings.value(ID, "weapons")
	var out := []
	var seen := {}
	var counts := [0, 0]
	for id in state.selected:
		if counts[0] >= MAX_SELECTED and counts[1] >= MAX_SELECTED:
			break
		if not state.units.has(id) or not state.is_own(id):
			continue
		var unit: Dictionary = state.units[id]
		var at: Vector3 = unit["pos"]
		if weapons:
			var ranges: Array = unit.get("weapon_ranges",
				state.catalog.info(unit["defid"]).get("weapon_ranges", []))
			for i in ranges.size():
				_add(out, seen, counts, 0, at, ranges[i], Color(1.0 - minf(i + 1, 5) / 5.0, 0, 0, ALPHA))
		var cloak: Dictionary = unit.get("cloak", {})
		if not cloak.is_empty():
			_add(out, seen, counts, 1, at, cloak["radius"], Color(CLOAKED if cloak["on"] else WANT_CLOAK, 0.5))
	return out

# One ring per radius, colour and 16-elmo cell: stacked units would only paint the same line again.
func _add(out: Array, seen: Dictionary, counts: Array, kind: int, at: Vector3, radius: float, color: Color) -> void:
	var key := [int(at.x / 16.0), int(at.z / 16.0), int(radius), color]
	if counts[kind] >= MAX_SELECTED or seen.has(key):
		return
	seen[key] = true
	counts[kind] += 1
	out.append([at.x, at.z, radius, color])

func cursor_rings(order: String, point, placement: RefCounted, meta: bool) -> Array:
	var out := []
	if placement != null and placement.active() and placement.has_position:
		if meta or placement.def in ALWAYS_BLAST:
			var blast: Array = world.state.catalog.info(placement.def).get("blast", [])
			for i in mini(blast.size(), 2):
				out.append([placement.position.x, placement.position.z, blast[i],
					Color(BLAST if i == 0 else BLAST_UPGRADED, 0.7)])
	elif order == "attack" and point != null:
		var aimer := _aimer()
		if aimer.is_empty():
			return out
		var aim: Dictionary = aimer[1]
		var from: Vector3 = aimer[0]
		var distance := Vector2(point.x - from.x, point.z - from.z).length()
		if aim["aoe"] > 8.0:
			out.append([point.x, point.z, aim["aoe"], Color(AOE, 0.7)])
		var spread := spread_radius(aim, distance)
		if spread > 8.0:
			out.append([point.x, point.z, spread, Color(SPREAD, 0.55)])
	return out

# Radius around the target in which shots may land, 0: none shown (also beyond the weapon range).
static func spread_radius(aim: Dictionary, distance: float) -> float:
	if aim.has("range") and distance > aim["range"]:
		return 0.0
	match aim["kind"]:
		"direct", "ballistic":
			return aim["scatter"] * distance
		"wobble":
			if aim.has("range_scatter"):
				return aim["range_scatter"] * distance + aim["scatter"]
			return aim["scatter"]
		"orbital":
			return aim["scatter"]
	return 0.0

# [position, aim] of the selected type with the highest cost times number among those with a weapon to preview.
func _aimer() -> Array:
	var state: RefCounted = world.state
	var count := {}
	var best := []
	var worth := -1.0
	for id in state.selected:
		if not state.units.has(id) or not state.is_own(id):
			continue
		var unit: Dictionary = state.units[id]
		var type: Dictionary = state.catalog.info(unit["defid"])
		var aim: Dictionary = unit.get("aim", type.get("aim", {}))
		if aim.is_empty():
			continue
		var defid: String = unit["defid"]
		count[defid] = count.get(defid, 0) + 1
		var value: float = type.get("metal", 0.0) * count[defid]
		if value > worth:
			worth = value
			best = [unit["pos"], aim]
	return best

func _show(layer: String, next: Array) -> void:
	if next == rings[layer]:
		return
	rings[layer] = next
	builds[layer] += 1
	var mesh := mesh_of(layer)
	mesh.clear_surfaces()
	if next.is_empty():
		return
	var vertices := PackedVector3Array()
	var sides := PackedVector3Array()
	var uvs := PackedVector2Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	var terrain: Node3D = world.terrain
	for ring in next:
		var steps := segments(ring[2])
		var first := vertices.size()
		for k in steps + 1:
			var angle := TAU * (k % steps) / steps
			var out := Vector3(cos(angle), 0, sin(angle))
			var x: float = ring[0] + out.x * ring[2]
			var z: float = ring[1] + out.z * ring[2]
			var p := Vector3(x, terrain.height_at(x, z) + LIFT, z)
			for side in [-1.0, 1.0]:
				vertices.append(p)
				sides.append(out)
				uvs.append(Vector2(side, 0))
				colors.append(ring[3])
			if k < steps:
				var i := first + 2 * k
				indices.append_array(PackedInt32Array([i, i + 1, i + 2, i + 1, i + 3, i + 2]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = sides
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	# The shader widens the line; keep the ring visible when its centre line is just outside the view.
	_meshes[layer].extra_cull_margin = 64.0

static func segments(radius: float) -> int:
	return clampi(int(radius / 10.0), 32, 128)
