extends SceneTree
# Baustellen (Nanoframes), zwei Betriebsarten:
# Test ohne Netz: godot --headless --path client -s res://nanoframe_test.gd [-- --assets=<Ordner>|--no-assets]
#   Zustandsmodell und Darstellung bekommen Snapshots direkt; Ausgabe "NANO OK", Exit 0.
# Bilder: godot --path client -s res://nanoframe_test.gd -- --nano-shots=<Ordner>
#   Echter Client (main.tscn) gegen tests/nanoframe_scene.py; der Mock verbindet zum Port des Clients.

# Name, Blickpunkt, Abstand, Drehung, Neigung
const VIEWS := [
	["1-reihe", Vector3(1020, 90, 3300), 520.0, 0.0, 32.0],
	["2-nah", Vector3(890, 90, 3300), 270.0, 25.0, 28.0],
	["3-gesamt", Vector3(1010, 80, 3270), 950.0, 0.0, 45.0],
	["4-weit", Vector3(1010, 80, 3270), 2600.0, 0.0, -1.0],
]

func _initialize() -> void:
	var folder := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--nano-shots="):
			folder = a.substr(13)
	if folder != "":
		_shots.call_deferred(folder)
	else:
		_test.call_deferred()

var failed := 0
var checks := 0

func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failed += 1
		print("NANO FAIL: ", what)

func _snapshot(state: RefCounted, units: Array) -> void:
	state.handle({"protocol_version": state.PROTOCOL_VERSION, "msg": "snapshot", "frame": 100, "units": units})

func _unit(id: int, defid: String, build = null, x := 1000.0, visibility := "own") -> Dictionary:
	var u := {"id": id, "defid": defid, "team": 0 if visibility == "own" else 1, "pos": [x, 0.0, 1000.0],
		"dir": 0.5, "visibility": visibility, "hp": 1.0}
	if build != null:
		u["build"] = build
	return u

func _parts(view: Node3D) -> Array:
	return view.model.find_children("*", "MeshInstance3D", true, false)

# [Netz-Material, Schattenmodus] je Teil
func _look(view: Node3D) -> Array:
	return _parts(view).map(func(p): return [p.material_override, p.cast_shadow])

func _levels(view: Node3D) -> Array:
	return _parts(view).map(func(p): return p.get_instance_shader_parameter("level"))

func _test() -> void:
	var Nanoframe: GDScript = load("res://view/nanoframe.gd")
	var args := OS.get_cmdline_user_args()
	var path := ""
	for a in args:
		if a.begins_with("--assets="):
			path = a.substr(9)
	var state: RefCounted = load("res://state/world_state.gd").new()
	var view: Node3D = load("res://view/world_view.gd").new()
	view.assets = load("res://view/external_assets.gd").open(path, "--no-assets" in args)
	root.add_child(view)
	view.setup(state)
	await process_frame
	var defs := ["energysolar", "factoryshield", "staticmex", "shieldraid", "shieldshield", "unbekannt"]
	var done := []
	for i in defs.size():
		done.append(_unit(10 + i, defs[i], null, 1000.0 + 200.0 * i))
	_snapshot(state, done)
	await process_frame
	var original := {}
	for id in view.views:
		original[id] = _look(view.views[id])
		_check(_parts(view.views[id]).size() > 0, "%d hat Netze" % id)

	# Neue Baustelle neben fertiger Einheit gleichen Typs: nur die Baustelle wird zum Nanoframe.
	_snapshot(state, done + [_unit(30, "energysolar", 0.0, 3000.0)])
	await process_frame
	var site: Node3D = view.views[30]
	var shared: Material = Nanoframe.material(site.team)
	_check(_parts(site).all(func(p): return p.material_override == shared), "Baustelle traegt den Nanoframe")
	_check(_parts(site).all(func(p): return p.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF),
		"Baustelle wirft keinen Schatten")
	_check(_look(view.views[10]) == original[10], "fertige Einheit bleibt unveraendert")
	_check(site.tall > 5.0 and site.tall < 400.0, "Modellhoehe plausibel: %s" % site.tall)
	var bottom: Array = _levels(site)
	_check(bottom.all(func(v): return v != null and is_equal_approx(v, site.position.y)), "Baustand 0: Bauhoehe am Boden")

	# Alle Einheiten (zurueck) in den Bau: waechst mit dem Fortschritt.
	var before := -INF
	for step in [0.25, 0.5, 0.9]:
		_snapshot(state, range(defs.size()).map(
			func(i): return _unit(10 + i, defs[i], step, 1000.0 + 200.0 * i)))
		await process_frame
		for id in view.views:
			var v: Node3D = view.views[id]
			var expected: float = v.position.y + v.tall * step
			_check(_levels(v).all(func(l): return l != null and is_equal_approx(l, expected)), "%d Bauhoehe bei %s" % [id, step])
			_check(_parts(v).all(func(p): return p.material_override == Nanoframe.material(v.team)), "%d Nanoframe" % id)
			_check(_parts(v).all(func(p): return is_equal_approx(p.get_instance_shader_parameter("progress"), step)),
				"%d Fortschritt %s" % [id, step])
			if v.shield != null:
				_check(not v.shield.visible, "%d Schild im Bau aus" % id)
		var level: float = _levels(view.views[11])[0]
		_check(level > before, "Bauhoehe waechst")
		before = level
	_check(view.views[14].shield != null, "Aspis hat einen Schild")
	_check(Nanoframe.materials.size() == 1, "ein Material je Teamfarbe: %d" % Nanoframe.materials.size())

	# Teile ruhen im Bau (Windrad, Pumpe, Beine).
	var pose := func(v): return v.model.find_children("*", "Node3D", true, false).map(func(n): return n.transform)
	var still: Array = pose.call(view.views[12])
	for i in 10:
		view.update(0.1)
	_check(pose.call(view.views[12]) == still, "Teile im Bau ruhen")

	# Fertig: alle Materialien und Schatten wie vorher, Schild wieder an.
	_snapshot(state, done)
	await process_frame
	for id in original:
		_check(_look(view.views[id]) == original[id], "%d nach Fertigstellung wie vorher" % id)
		_check(view.views[id].build < 0.0 and view.views[id].frame.is_empty(), "%d kein Baurest" % id)
	_check(view.views[14].shield.visible, "Schild nach Fertigstellung an")

	# Gegner im Bau: eigene Farbe, zweites Material; als Radarkontakt ohne Nanoframe.
	_snapshot(state, done + [_unit(40, "energysolar", 0.5, 3200.0, "enemy")])
	await process_frame
	_check(view.views[40].build == 0.5 and Nanoframe.materials.size() == 2, "Gegnerbaustelle mit eigener Farbe")
	_snapshot(state, done + [_unit(40, "", null, 3200.0, "radar")])
	await process_frame
	_check(view.views[40].build < 0.0 and view.views[40].frame.is_empty(), "Radarkontakt ohne Nanoframe")

	view.assets = null
	view.queue_free()
	await process_frame
	load("res://view/shapes.gd").cache.clear()
	load("res://view/unit_model.gd").release()
	_check(Nanoframe.materials.is_empty(), "release() gibt die Materialien frei")
	if failed == 0:
		print("NANO OK: %d Pruefungen" % checks)
	quit(1 if failed > 0 else 0)

func _shots(folder: String) -> void:
	var main: Node = load("res://main.tscn").instantiate()
	root.add_child(main)
	var waited := 0.0
	while main.state.units.size() < 13 and waited < 90.0:
		await create_timer(0.2).timeout
		waited += 0.2
	if main.state.units.size() < 13:
		print("NANO FAIL: keine Szene")
		quit(1)
		return
	# Software-Renderer sparsam: Kantenglaettung 2x, kleine Schattenkarte.
	root.msaa_3d = Viewport.MSAA_2X
	RenderingServer.directional_shadow_atlas_set_size(2048, true)
	main.controls.set_process(false)
	main.controls.set_process_unhandled_input(false)
	for v in VIEWS:
		main.view.camera.place(v[1], v[2], v[3], v[4])
		for i in 3:
			await RenderingServer.frame_post_draw
		var path: String = folder.path_join(v[0] + ".png")
		root.get_texture().get_image().save_png(path)
		print("NANO SHOT %s draw_calls=%d objects=%d primitives=%d" % [path,
			Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
			Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),
			Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)])
	quit(0)
