extends Node3D
# Darstellung des Zustandsmodells: liest den Zustand und folgt seinen Signalen, aendert ihn nie.
# Nach aussen: setup, update, pick_own, has_terrain, die Kamera und assets (vor setup zu setzen).

const Shapes := preload("res://view/shapes.gd")
const UnitCatalog := preload("res://view/unit_catalog.gd")
const UnitView := preload("res://view/unit_view.gd")
const OrderMarker := preload("res://view/order_marker.gd")
const Terrain := preload("res://view/terrain.gd")
const CameraRig := preload("res://view/camera_rig.gd")
const UnitIcons := preload("res://view/unit_icons.gd")
const WorldState := preload("res://state/world_state.gd")
const PICK_RADIUS_PX := 24.0
const ICONS_FROM := 1900.0  # Kameraabstand: ab hier blenden Symbole ein und Teamringe aus
const ICONS_FULL := 3200.0

var assets: RefCounted = null
var state: WorldState
var terrain: Terrain
var camera: CameraRig
var views := {}    # id -> UnitView
var markers := {}  # id -> OrderMarker
var selection: Node3D
var icons: UnitIcons
var clock := 0.0

func setup(world: WorldState) -> void:
	state = world
	terrain = Terrain.new()
	add_child(terrain)
	terrain.setup(assets)
	camera = CameraRig.new()
	camera.terrain = terrain
	add_child(camera)
	_add_unit_light()
	selection = Node3D.new()
	selection.add_child(Shapes.instance(Shapes.ring(1.0, 1.09, 4, 0.62), Shapes.glow(Color(0.55, 0.95, 1.0) * 1.5, 0.85)))
	selection.visible = false
	add_child(selection)
	_add_vignette()
	var layer := CanvasLayer.new()
	layer.layer = -1
	icons = UnitIcons.new()
	icons.world = self
	layer.add_child(icons)
	add_child(layer)
	state.map_changed.connect(_on_map)
	state.unit_added.connect(_on_unit)
	state.unit_changed.connect(_on_unit)
	state.unit_removed.connect(_on_unit_removed)
	state.selection_changed.connect(_on_selection)
	state.order_added.connect(_on_order)
	state.order_removed.connect(_on_order_removed)
	_on_map()

# Fuehrungslicht schraeg von der Kamera, nur fuer Einheiten (Ebene 2): hellt sie auf, ohne den Boden.
func _add_unit_light() -> void:
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-12.0, 28.0, 0.0)
	light.light_color = Color(0.86, 0.9, 1.0)
	light.light_energy = 0.35
	light.light_specular = 0.35
	light.light_cull_mask = 2
	light.shadow_enabled = false
	light.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	camera.add_child(light)

# Leichte Randabdunklung (wie ein Objektiv): lenkt den Blick zur Bildmitte; liegt unter dem HUD.
func _add_vignette() -> void:
	var layer := CanvasLayer.new()
	layer.layer = -1
	var rect := ColorRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var m := ShaderMaterial.new()
	m.shader = preload("res://view/vignette.gdshader")
	rect.material = m
	layer.add_child(rect)
	add_child(layer)

func has_terrain() -> bool:
	return terrain.has_relief()

func update(delta: float) -> void:
	clock += delta
	camera.update(delta)
	terrain.set_view_distance(camera.distance)
	var far := smoothstep(ICONS_FROM, ICONS_FULL, camera.distance)
	# Befehlsmarken wachsen nur massvoll mit dem Abstand.
	var mark_scale := clampf(camera.distance / 1600.0, 1.0, 2.0)
	for id in views:
		views[id].animate(delta, far)
	icons.strength = far
	icons.queue_redraw()
	if views.has(state.selected):
		var v: Node3D = views[state.selected]
		selection.position = v.position + Vector3(0, 2.5, 0)
		var pulse: float = v.radius * 1.2 * mark_scale * (1.0 + 0.03 * sin(clock * 5.0))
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
		var r: float = views[id].radius
		var foot: Vector3 = views[id].position
		var middle := foot + Vector3(0, r, 0)
		if camera.is_position_behind(middle):
			continue
		var at := camera.unproject_position(middle)
		# Trefferflaeche waechst mit der Groesse auf dem Bildschirm.
		var side := middle + camera.global_basis.x * r * 1.3
		var radius := maxf(PICK_RADIUS_PX, at.distance_to(camera.unproject_position(side)))
		var d := minf(at.distance_to(screen), camera.unproject_position(foot).distance_to(screen))
		if d <= radius and d < best_distance:
			best = id
			best_distance = d
	return best

# Anzeigeposition: auf dem Gelaende, ohne Gelaende auf der Ebene y = 0.
func ground(p: Vector3) -> Vector3:
	return Vector3(p.x, terrain.height_at(p.x, p.z), p.z)

func _on_map() -> void:
	terrain.set_map(state.map_name, state.map_size)
	camera.frame_map(state.map_size)

func _on_unit(id: int) -> void:
	var unit: Dictionary = state.units[id]
	var target := ground(unit["pos"])
	var look := "%s %s %s" % [unit["visibility"], unit["team"], unit["defid"]]
	var view: Node3D = views.get(id)
	if view == null or view.get_meta("look") != look:
		var fresh := UnitView.new()
		fresh.setup(unit, UnitCatalog.look(unit, assets), assets, view.position if view != null else target)
		fresh.set_meta("look", look)
		add_child(fresh)
		if view != null:
			view.queue_free()
		views[id] = fresh
	views[id].move_to(target, unit["dir"])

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
	marker.terrain = terrain
	marker.setup(ground(state.orders[unit]["target"]), views[unit].radius if views.has(unit) else 18.0)
	marker.visible = false
	add_child(marker)
	markers[unit] = marker

func _on_order_removed(unit: int) -> void:
	if markers.has(unit):
		markers[unit].queue_free()
		markers.erase(unit)
