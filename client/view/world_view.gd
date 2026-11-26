extends Node3D
# Darstellung des Zustandsmodells: liest den Zustand und folgt seinen Signalen, aendert ihn nie.
# Nach aussen: setup, update, pick_own, ground_point und die Kamera.

const Shapes := preload("res://view/shapes.gd")
const UnitModel := preload("res://view/unit_model.gd")
const UnitView := preload("res://view/unit_view.gd")
const OrderMarker := preload("res://view/order_marker.gd")
const Terrain := preload("res://view/terrain.gd")
const CameraRig := preload("res://view/camera_rig.gd")
const WorldState := preload("res://state/world_state.gd")
const PICK_RADIUS_PX := 24.0

var state: WorldState
var terrain: Terrain
var camera: CameraRig
var views := {}    # id -> UnitView
var markers := {}  # id -> OrderMarker
var selection: Node3D
var clock := 0.0

func setup(world: WorldState) -> void:
	state = world
	terrain = Terrain.new()
	add_child(terrain)
	camera = CameraRig.new()
	add_child(camera)
	selection = Node3D.new()
	var size := UnitModel.SIZE
	selection.add_child(Shapes.instance(Shapes.ring(size * 0.98, size * 1.18, 4, 0.7),
		Shapes.glow(Color(0.55, 0.95, 1.0))))
	selection.visible = false
	add_child(selection)
	state.map_changed.connect(_on_map)
	state.unit_added.connect(_on_unit)
	state.unit_updated.connect(_on_unit)
	state.unit_removed.connect(_on_unit_removed)
	state.selection_changed.connect(_on_selection)
	state.order_added.connect(_on_order)
	state.order_removed.connect(_on_order_removed)
	_on_map()

func update(delta: float) -> void:
	clock += delta
	camera.update(delta)
	terrain.set_view_distance(camera.distance)
	var mark_scale := maxf(1.0, camera.distance / 1600.0)
	for id in views:
		views[id].animate(delta, mark_scale)
	if views.has(state.selected):
		selection.position = views[state.selected].position + Vector3(0, 2.5, 0)
		var pulse := mark_scale * (1.0 + 0.04 * sin(clock * 5.0))
		selection.scale = Vector3(pulse, 1, pulse)
		selection.rotation.y = clock * 0.9
	for id in markers:
		markers[id].visible = id == state.selected
		markers[id].animate(delta, views[id].position, mark_scale)

# Eigene Einheit unter dem Bildschirmpunkt oder -1.
func pick_own(screen: Vector2) -> int:
	var best := -1
	var best_distance := INF
	for id in views:
		if not state.is_own(id):
			continue
		var foot: Vector3 = views[id].position
		var middle := foot + Vector3(0, UnitModel.SIZE * 0.8, 0)
		if camera.is_position_behind(middle):
			continue
		var at := camera.unproject_position(middle)
		# Trefferflaeche waechst mit der Groesse auf dem Bildschirm.
		var side := middle + camera.global_basis.x * UnitModel.SIZE * 0.75
		var radius := maxf(PICK_RADIUS_PX, at.distance_to(camera.unproject_position(side)))
		var d := minf(at.distance_to(screen), camera.unproject_position(foot).distance_to(screen))
		if d <= radius and d < best_distance:
			best = id
			best_distance = d
	return best

func _flat(p: Vector3) -> Vector3:
	return Vector3(p.x, 0.0, p.z)

func _on_map() -> void:
	terrain.set_map(state.map_size)
	camera.frame_map(state.map_size)

func _on_unit(id: int) -> void:
	var unit: Dictionary = state.units[id]
	var target := _flat(state.position_of(id))
	var look := "%s %s" % [unit.get("visibility"), unit.get("team")]
	var view: Node3D = views.get(id)
	if view == null or view.get_meta("look") != look:
		var fresh := UnitView.new()
		fresh.setup(unit, view.position if view != null else target)
		fresh.set_meta("look", look)
		add_child(fresh)
		if view != null:
			view.queue_free()
		views[id] = fresh
	views[id].move_to(target, float(unit.get("dir", 0.0)))

func _on_unit_removed(id: int) -> void:
	if views.has(id):
		views[id].queue_free()
		views.erase(id)

func _on_selection(id: int) -> void:
	selection.visible = id >= 0
	if views.has(id):
		selection.position = views[id].position

func _on_order(unit: int) -> void:
	var marker := OrderMarker.new()
	marker.setup(_flat(state.orders[unit]["target"]))
	marker.visible = false
	add_child(marker)
	markers[unit] = marker

func _on_order_removed(unit: int) -> void:
	if markers.has(unit):
		markers[unit].queue_free()
		markers.erase(unit)
