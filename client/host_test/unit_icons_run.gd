extends SceneTree
# Einheitensymbole (view/unit_icons.gd) am Bildrand und knapp vor der Kameraebene, ohne Bridge
# (tests/test_unit_icons.py): godot --headless --path client --script res://host_test/unit_icons_run.gd
# Knapp vor der Kameraebene liegt die Projektion Zehntausende Pixel neben dem Bild; dort darf nichts gezeichnet
# werden ("triangulation failed", ZKG-114). Wessen Symbol ins Bild reicht, muss bleiben.

const WorldState := preload("res://state/world_state.gd")
const WorldView := preload("res://view/world_view.gd")
const SIZE := Vector2(8192, 8192)
# Weitester sichtbarer Punkt je Rang in Symbol-Pixeln (Bildhoehe / 720), hier knapp darunter: Stern des
# Commanders 6,5 * 1,25 = 8,1, sein Auswahlbogen 6,5 + 3,5 = 10; Raute 4,2 * 1,15 = 4,8; Quadrat 4,2 * 0,82 = 3,4.
const TYPES := {"dynstrike1": 9.5, "raider": 4.5, "solar": 3.0}
const FAR_OUT := 40.0  # so weit ausserhalb ist von keinem Symbol etwas zu sehen

var checks := 0
var failed := false
var finished := false  # ein Skriptfehler bricht ab, ohne dass eine Pruefung scheitert
var world: WorldState
var view: WorldView
var drawn := 0  # Zeichendurchlaeufe der Symbole
var next_id := 0

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, text: String) -> void:
	checks += 1
	print("SYMBOLE %s: %s" % ["ok" if ok else "FAIL", text])
	failed = failed or not ok

func _run() -> void:
	create_timer(60.0).timeout.connect(func(): quit(1))  # nach einem Skriptfehler nicht haengen
	await _test()
	view.queue_free()
	await process_frame
	_check(finished, "alle Teile durchgelaufen")
	if not failed:
		print("SYMBOLE OK: %d Pruefungen" % checks)
	quit(1 if failed else 0)

# Einheit, deren Symbolmitte im Raum bei "middle" liegt; "middle.y" wird auf die Symbolhoehe der Einheit gesetzt.
func _unit(defid: String, middle := Callable()) -> int:
	next_id += 1
	var id := next_id
	world.apply_unit({"id": id, "defid": defid, "team": 0, "pos": Vector3(4096, 0, 4096), "dir": 0.0,
		"visibility": "own"})
	if middle.is_valid():
		var node: Node3D = view.views[id]
		var lift := Vector3(0, node.radius * 0.5, 0)
		node.position = middle.call(lift.y) - lift
	return id

func _clear() -> void:
	world.select([])
	for id in world.units.keys():
		world.remove_unit(id)

func _redraw() -> void:
	view.icons.strength = 1.0
	var before := drawn
	for i in 3:
		view.icons.queue_redraw()
		await process_frame
	_check(drawn > before, "Symbole gezeichnet (%d Einheiten)" % world.units.size())

# id -> Bildschirmpunkt der Symbole, die gezeichnet werden.
func _placed() -> Dictionary:
	var all := {}
	if view.icons.has_method("placements"):
		for entry in view.icons.placements():
			all[entry[0]] = entry[1]
	return all

# Bodenpunkt in Symbolhoehe unter dem Bildschirmpunkt.
func _under(screen: Vector2) -> Callable:
	return func(height: float):
		return Plane(Vector3.UP, height).intersects_ray(view.camera.project_ray_origin(screen),
			view.camera.project_ray_normal(screen))

# Punkt in Symbolhoehe mit der Tiefe "depth" vor der Kamera und seitlichem Versatz "side".
func _at_depth(depth: float, side: float) -> Callable:
	return func(height: float):
		var basis := view.camera.global_basis
		var base: Vector3 = view.camera.global_position - basis.z * depth + basis.x * side
		return base + basis.y * ((height - base.y) / basis.y.y)

# What is handed to the GPU: per rank one instance per icon, in order, with place, team colour and flags
# (1 under construction, 2 selected).
func _instances() -> void:
	var expected := [[], [], []]  # rank (building, mobile, commander) -> [x, y, r, g, b, flags]
	var chosen := []
	for i in 30:
		var defid: String = ["solar", "raider", "dynstrike1"][i % 3]
		var at := Vector2(100 + 35 * i, 200 + 9 * (i % 5))
		var id := _unit(defid, _under(at))
		var making := i % 4 == 1
		var enemy := i % 5 == 2
		if making or enemy:
			var node: Vector3 = view.views[id].position
			var change := {"visibility": "enemy" if enemy else "own"}
			if making:
				change["build"] = 0.5
			world.apply_unit(world.units[id].merged(change, true))
			view.views[id].position = node
		if i % 7 < 3 and not enemy:
			chosen.append(id)
		var color := (Color.from_hsv(0.93, 0.85, 0.95) if enemy else Color(0.2, 0.55, 1.0)).lightened(0.2)
		expected[["solar", "raider", "dynstrike1"].find(defid)].append(
			[at.x, at.y, color.r, color.g, color.b, (1 if making else 0) + (2 if chosen.has(id) else 0)])
	world.select(chosen)
	for pass_ in 2:  # the second pass with fewer units: no instance of the first one may remain visible
		await _redraw()
		var wrong := 0
		for rank in 3:
			var mesh: MultiMesh = view.icons.batches[rank]
			var data: PackedFloat32Array = view.icons.instances[rank]
			_check(mesh.visible_instance_count == expected[rank].size(), "rank %d: %d icons, expected %d" %
				[rank, mesh.visible_instance_count, expected[rank].size()])
			for i in mini(expected[rank].size(), data.size() / 12):
				var want: Array = expected[rank][i]
				var got := [data[i * 12 + 3], data[i * 12 + 7], data[i * 12 + 8], data[i * 12 + 9],
					data[i * 12 + 10], data[i * 12 + 11]]
				for k in 6:
					if absf(got[k] - want[k]) > (0.5 if k < 2 else 0.01):
						wrong += 1
		_check(wrong == 0, "instances: %d values differ (place, team colour, under construction, selection)" % wrong)
		if pass_ == 0:
			for rank in 3:
				var defid: String = ["solar", "raider", "dynstrike1"][rank]
				var same: Array = world.units.keys().filter(func(i): return world.units[i]["defid"] == defid)
				world.remove_unit(same.back())
				expected[rank].pop_back()
	_clear()

func _test() -> void:
	root.size = Vector2i(1280, 720)
	world = WorldState.new()
	view = WorldView.new()
	root.add_child(view)
	view.setup(world)
	view.icons.draw.connect(func(): drawn += 1)
	await process_frame
	world.set_map(SIZE, "Pruefkarte")
	world.catalog.load_catalog({"units": {"dynstrike1": {"mobile": true}, "raider": {"mobile": true},
		"solar": {"mobile": false}}, "weapons": {}})
	# Uebersicht am Nordrand mit Blick nach Norden: die Kameraebene schneidet den Boden mitten in der Karte.
	view.camera.place(Vector3(4096, 0, 1000), 3200.0, 0.0, 40.0)
	await process_frame
	var screen := view.icons.get_viewport_rect()
	var unit_px := screen.size.y / 720.0
	print("SYMBOLE Bild %s" % screen.size)

	# Ganze Karte voller Einheiten, wie in einer grossen Partie.
	for x in range(100, int(SIZE.x), 200):
		for z in range(100, int(SIZE.y), 50):
			var at := Vector3(x, 0, z)
			_unit(TYPES.keys()[next_id % 3], func(height: float): return at + Vector3(0, height, 0))
	world.select(world.units.keys())
	await _redraw()
	var placed := _placed()
	var inside := 0
	var missing := 0
	var stray := 0
	for id in world.units:
		var node: Node3D = view.views[id]
		var middle: Vector3 = node.position + Vector3(0, node.radius * 0.5, 0)
		if view.camera.is_position_behind(middle):
			continue
		var at := view.camera.unproject_position(middle)
		if screen.has_point(at):
			inside += 1
			missing += 0 if placed.has(id) else 1
		elif not screen.grow(FAR_OUT * unit_px).has_point(at):
			stray += 1 if placed.has(id) else 0
	_check(inside > 100 and missing == 0, "ganze Karte: %d im Bild, %d davon fehlen" % [inside, missing])
	_check(stray == 0, "ganze Karte: %d weit ausserhalb des Bilds gezeichnet" % stray)
	_clear()
	await _instances()

	# Knapp vor der Kameraebene: vor der Kamera, aber weit neben dem Bild.
	var near := view.camera.near
	var close: Array = []
	var farthest := 0.0
	for depth in [near * 1.01, near * 1.3, near * 2.0, near * 4.0]:
		for side in [-3000.0, -1100.0, -300.0, 300.0, 1100.0, 3000.0]:
			for defid in TYPES:
				var id := _unit(defid, _at_depth(depth, side))
				var node: Node3D = view.views[id]
				var middle: Vector3 = node.position + Vector3(0, node.radius * 0.5, 0)
				if view.camera.is_position_behind(middle):
					_check(false, "Aufbau: Einheit %d liegt hinter der Kamera" % id)
				farthest = maxf(farthest, view.camera.unproject_position(middle).length())
				close.append(id)
	_check(farthest > 35000.0, "Aufbau: Projektion bis %d Pixel neben dem Bild" % int(farthest))
	world.select(close)
	await _redraw()
	placed = _placed()
	_check(view.icons.has_method("placements") and placed.is_empty(),
		"knapp vor der Kameraebene: %d von %d gezeichnet" % [placed.size(), close.size()])
	_clear()

	# Bildrand: Mitte innen, auf dem Rand und so weit aussen, dass noch etwas vom Symbol zu sehen ist; dazu weit aussen.
	var keep := {}  # id -> Bildschirmpunkt
	var drop: Array = []
	for defid in TYPES:
		for corner in [Vector2(0, 0.5), Vector2(1, 0.5), Vector2(0.5, 0), Vector2(0.5, 1), Vector2(0, 0),
				Vector2(1, 0), Vector2(0, 1), Vector2(1, 1)]:
			var out: Vector2 = (corner - Vector2(0.5, 0.5)).sign()
			var edge: Vector2 = screen.size * corner
			for offset in [-2.0, 0.0, TYPES[defid]]:
				var at: Vector2 = edge + out * offset * unit_px
				keep[_unit(defid, _under(at))] = at
			drop.append(_unit(defid, _under(edge + out * FAR_OUT * unit_px)))
	world.select(world.units.keys())
	await _redraw()
	placed = _placed()
	var lost: Array = keep.keys().filter(func(id):
		return not placed.has(id) or placed[id].distance_to(keep[id]) > 0.5)
	_check(lost.is_empty(), "Bildrand: %d von %d sichtbaren Symbolen fehlen oder liegen falsch" % [lost.size(), keep.size()])
	var extra: Array = drop.filter(func(id): return placed.has(id))
	_check(extra.is_empty(), "Bildrand: %d von %d unsichtbaren Symbolen gezeichnet" % [extra.size(), drop.size()])

	# Reihenfolge: Commander zuletzt (obenauf), Gebaeude zuerst; Radarkontakte zeichnet health_bars.gd.
	var radar: int = keep.keys()[0]
	world.apply_unit(world.units[radar].merged({"visibility": "radar"}, true))
	view.views[radar].position = _under(screen.size / 2.0).call(0.0)
	var order: Array = []
	if view.icons.has_method("placements"):
		order = view.icons.placements().map(func(entry): return entry[0])
	var ranks: Array = order.map(func(id):
		return ["solar", "raider", "dynstrike1"].find(world.units[id]["defid"]))
	var sorted := ranks.duplicate()
	sorted.sort()
	_check(not ranks.is_empty() and ranks == sorted, "Reihenfolge: Gebaeude, bewegliche, Commander")
	_check(not radar in order, "Radarkontakt ohne Symbol")

	# Verlassen andere das Bild (Schwenken), tauschen die uebrigen nicht, wer obenauf liegt.
	var gone: Array = order.filter(func(id): return id % 3 == 0)
	for id in gone:
		view.views[id].position = _under(Vector2(-FAR_OUT * 2.0, -FAR_OUT * 2.0) * unit_px).call(0.0)
	var after: Array = []
	if view.icons.has_method("placements"):
		after = view.icons.placements().map(func(entry): return entry[0])
	var rest: Array = order.filter(func(id): return not id in gone)
	_check(not gone.is_empty() and not after.is_empty() and after == rest,
		"Reihenfolge bleibt, wenn %d Symbole das Bild verlassen" % gone.size())
	finished = true
