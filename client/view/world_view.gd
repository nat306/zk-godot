extends Node3D
# Darstellung des Zustandsmodells: liest den Zustand und folgt seinen Signalen, aendert ihn nie.
# Nach aussen: setup, update, pick, pick_own, own_in_rect, has_terrain, Kamera, ghost, overlay und assets.

const Shapes := preload("res://view/shapes.gd")
const UnitCatalog := preload("res://view/unit_catalog.gd")
const UnitView := preload("res://view/unit_view.gd")
const OrderMarker := preload("res://view/order_marker.gd")
const Terrain := preload("res://view/terrain.gd")
const CameraRig := preload("res://view/camera_rig.gd")
const UnitIcons := preload("res://view/unit_icons.gd")
const HealthBars := preload("res://view/health_bars.gd")
const Effects := preload("res://view/effects.gd")
const Wrecks := preload("res://view/wrecks.gd")
const Lights := preload("res://view/lights.gd")
const RangeRings := preload("res://view/range_rings.gd")
const ReachOverlay := preload("res://view/reach_overlay.gd")
const BuildGhost := preload("res://view/build_ghost.gd")
const FormationPreview := preload("res://view/formation_preview.gd")
const JumpArc := preload("res://view/jump_arc.gd")
const Placement := preload("res://input/placement.gd")
const WorldState := preload("res://state/world_state.gd")
const PICK_RADIUS_PX := 24.0
const ICONS_FROM := 1900.0  # Kameraabstand: ab hier blenden Symbole ein und Teamringe aus
const ICONS_FULL := 3200.0

var assets: RefCounted = null
var state: WorldState
var terrain: Terrain
var camera: CameraRig
var views := {}    # id -> UnitView
var markers := {}  # id -> [OrderMarker]
var rings := {}    # ausgewaehlte id -> Ring
var highlights := {}  # pre-selected id -> ring (highlight())
var effects: Effects
var wrecks: Wrecks
var lights: Lights
var ghost: BuildGhost
var ranges: RangeRings
var reach: ReachOverlay = null
var planner: Placement
var formation: FormationPreview
var jump: JumpArc
var overlay: CanvasLayer  # Symbole und Balken ueber der Welt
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
	lights = Lights.new()
	add_child(lights)
	effects = Effects.new()
	effects.lights = lights
	effects.terrain = terrain
	add_child(effects)
	wrecks = Wrecks.new()
	wrecks.setup(state.features, terrain, assets)
	add_child(wrecks)
	ghost = BuildGhost.new()
	ghost.world = self
	add_child(ghost)
	ranges = RangeRings.new(self)
	reach = ReachOverlay.new(self)
	add_child(reach)
	planner = Placement.new(state)
	formation = FormationPreview.new()
	formation.world = self
	add_child(formation)
	jump = JumpArc.new()
	jump.world = self
	add_child(jump)
	_add_vignette()
	overlay = CanvasLayer.new()
	overlay.layer = -1
	icons = UnitIcons.new()
	icons.world = self
	overlay.add_child(icons)
	var bars := HealthBars.new()
	bars.world = self
	overlay.add_child(bars)
	add_child(overlay)
	state.map_changed.connect(_on_map)
	state.unit_added.connect(_on_unit)
	state.unit_changed.connect(_on_unit)
	state.unit_removed.connect(_on_unit_removed)
	state.selection_changed.connect(_on_selection)
	state.orders_changed.connect(_on_orders)
	state.catalog_changed.connect(_on_catalog)
	state.spots_changed.connect(ghost.reset_spots)
	state.events_received.connect(_on_events)
	state.unit_destroyed.connect(func(p):
		effects.destroyed(ground(p), _far_scale())
		wrecks.destroyed(ground(p)))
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

# Einstellungen, die die Darstellung selbst deklariert (ADR 0011: Gelaendeanzeigen sind keine Widgets).
func bind_settings(store: RefCounted) -> void:
	ranges.bind(store)
	reach.bind(store)

func has_terrain() -> bool:
	return terrain.has_relief()

func update(delta: float) -> void:
	clock += delta
	camera.update(delta)
	terrain.set_view_distance(camera.distance)
	var far := smoothstep(ICONS_FROM, ICONS_FULL, camera.distance)
	var marks := mark_scale()
	for id in views:
		views[id].animate(delta, far)
	icons.strength = far
	icons.queue_redraw()
	for id in rings:
		if not views.has(id):
			continue
		var v: Node3D = views[id]
		var ring: Node3D = rings[id]
		ring.position = v.position + Vector3(0, 2.5, 0)
		var pulse: float = v.radius * 1.2 * marks * (1.0 + 0.03 * sin(clock * 5.0))
		ring.scale = Vector3(pulse, 1, pulse)
		ring.rotation.y = clock * 0.9
	for id in highlights:
		if not views.has(id):
			continue
		var v: Node3D = views[id]
		var mark: Node3D = highlights[id]
		mark.position = v.position + Vector3(0, 3.0, 0)
		var size: float = v.radius * 1.42 * marks
		mark.scale = Vector3(size, 1, size)
	var heads := {}  # ein Zielring je Befehl
	for id in markers:
		var chosen: bool = id in state.selected
		var list: Array = state.orders.get(id, [])
		for i in mini(markers[id].size(), list.size()):
			var marker: Node3D = markers[id][i]
			var order: Dictionary = list[i]
			marker.visible = chosen
			marker.position = ground(order["target"])
			marker.origin = ground(list[i - 1]["target"]) if i > 0 else null
			marker.head = chosen and not heads.has(order["command"])
			if chosen:
				heads[order["command"]] = true
			marker.animate(delta, views[id].position, marks)
	lights.wanted.clear()
	effects.animate(delta)
	wrecks.animate(delta)
	lights.units(views, state.units, clock)
	lights.apply(camera.focus)
	ranges.update(delta)
	reach.update(delta)
	ghost.update_plans(planner)
	ghost.animate(clock, state.selected.any(func(id):
		return state.catalog.info(state.units[id]["defid"]).get("builder", false) \
			and not state.catalog.info(state.units[id]["defid"]).get("factory", false)))

# Effekte wachsen in der Uebersicht, damit Gefechte sichtbar bleiben.
func _far_scale() -> float:
	return clampf(camera.distance / 1400.0, 1.0, 2.5)

func _on_events(list: Array) -> void:
	for e in list:
		var weapon: Dictionary = state.catalog.weapons.get(e["weapon"], {})
		var color: Color = weapon.get("color", Color(1.0, 0.75, 0.35))
		if e["k"] == "muzzle":
			effects.muzzle(ground(e["pos"]) + Vector3(0, 22, 0), color, _far_scale())
		else:
			effects.impact(ground(e["pos"]) + Vector3(0, 9, 0), color, weapon.get("aoe", 8.0), _far_scale())

# Einheit unter dem Bildschirmpunkt oder -1.
func pick(screen: Vector2, filter := Callable()) -> int:
	var best := -1
	var best_distance := INF
	for id in views:
		if filter.is_valid() and not filter.call(id):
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

var _hover := [-1, Vector2.ZERO, -1]  # frame, screen position, unit

## pick() without a filter, computed once per frame for the same position (several hover readers).
func pick_hover(screen: Vector2) -> int:
	var frame := Engine.get_process_frames()
	if _hover[0] != frame or _hover[1] != screen or _hover[2] >= 0 and not views.has(_hover[2]):
		_hover = [frame, screen, pick(screen)]
	return _hover[2]

func pick_own(screen: Vector2) -> int:
	return pick(screen, state.is_own)

# Eigene Einheiten im Bildschirmrechteck; bewegliche haben Vorrang vor Gebaeuden (wie Zero-K).
func own_in_rect(rect: Rect2, prefer_mobile := true) -> Array:
	var inside := []
	for id in views:
		if not state.is_own(id):
			continue
		var middle: Vector3 = views[id].position + Vector3(0, views[id].radius * 0.5, 0)
		if not camera.is_position_behind(middle) and rect.has_point(camera.unproject_position(middle)):
			inside.append(id)
	var mobile := inside.filter(func(id): return not views[id].building)
	return mobile if prefer_mobile and not mobile.is_empty() else inside

# Befehlsmarken wachsen nur massvoll mit dem Abstand.
func mark_scale() -> float:
	return clampf(camera.distance / 1600.0, 1.0, 2.0)

# Anzeigeposition: auf dem Gelaende, ohne Gelaende auf der Ebene y = 0.
func ground(p: Vector3) -> Vector3:
	return Vector3(p.x, terrain.height_at(p.x, p.z), p.z)

func _on_map() -> void:
	effects.clear()
	Effects.prepare()
	terrain.set_map(state.map_name, state.map_size)
	wrecks.rebuild()
	camera.frame_map(state.map_size)
	ghost.reset_spots()

# Neuer Katalog: Aussehen der Einheiten neu bestimmen.
func _on_catalog() -> void:
	for id in state.units:
		_on_unit(id)

func _on_unit(id: int) -> void:
	var unit: Dictionary = state.units[id]
	var target := ground(unit["pos"])
	var type: Dictionary = state.catalog.info(unit["defid"])
	var look := "%s %s %s %s" % [unit["visibility"], unit["team"], unit["defid"], not type.is_empty()]
	var view: Node3D = views.get(id)
	if view == null or view.get_meta("look") != look:
		var fresh := UnitView.new()
		fresh.setup(unit, UnitCatalog.look(unit, assets, type), assets, view.position if view != null else target)
		fresh.set_meta("look", look)
		add_child(fresh)
		if view != null:
			view.queue_free()
		views[id] = fresh
	views[id].move_to(target, unit["dir"], state.snapshot_interval)
	views[id].set_build(unit.get("build", -1.0))

func _on_unit_removed(id: int) -> void:
	if views.has(id):
		views[id].queue_free()
		views.erase(id)
	if highlights.has(id):
		highlights[id].queue_free()
		highlights.erase(id)
	_on_selection()

# Pre-selection (ZK api_preselection.lua): a closed ring around each unit a click or the running selection box
# would take, outside the turning ring of a selected unit. Rings are only built when the set changes.
func highlight(ids: Array) -> void:
	var wanted := {}
	for id in ids:
		wanted[id] = true
	for id in highlights.keys():
		if not wanted.has(id):
			highlights[id].queue_free()
			highlights.erase(id)
	for id in ids:
		if highlights.has(id) or not views.has(id):
			continue
		var color := Color(0.92, 1.0, 0.9) if state.is_own(id) else Color(1.0, 0.62, 0.5)
		var mark := Node3D.new()
		mark.add_child(Shapes.instance(Shapes.ring(1.0, 1.07, 1, 1.0), Shapes.glow(color * 1.35, 0.9)))
		var size: float = views[id].radius * 1.42 * mark_scale()
		mark.position = views[id].position + Vector3(0, 3.0, 0)
		mark.scale = Vector3(size, 1, size)
		add_child(mark)
		highlights[id] = mark

func _on_selection() -> void:
	for id in rings.keys():
		if not id in state.selected:
			rings[id].queue_free()
			rings.erase(id)
	for id in state.selected:
		if not rings.has(id) and views.has(id):
			var ring := Node3D.new()
			ring.add_child(Shapes.instance(Shapes.ring(1.0, 1.09, 4, 0.62), Shapes.glow(Color(0.55, 0.95, 1.0) * 1.5, 0.85)))
			ring.position = views[id].position
			ring.scale = Vector3(views[id].radius, 1, views[id].radius)
			add_child(ring)
			rings[id] = ring

func _on_orders(unit: int) -> void:
	for marker in markers.get(unit, []):
		marker.queue_free()
	markers.erase(unit)
	if not state.orders.has(unit) or not views.has(unit):
		return
	var list := []
	for order in state.orders[unit]:
		var marker := OrderMarker.new()
		marker.terrain = terrain
		marker.setup(ground(order["target"]), views[unit].radius, order["type"])
		marker.visible = false
		add_child(marker)
		list.append(marker)
	markers[unit] = list
