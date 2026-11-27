extends SceneTree
# Darstellung des Nebels (view/fog.gdshaderinc, view/fog_control.gd, tests/test_fog.py).
# --render (mit Grafik): rendert Gelaende, flachen Boden und Gestein senkrecht von oben und vergleicht je Zustand
#   denselben Bildpunkt mit dem Bild ohne Sichtdaten.
# --keys: startet main.tscn (ohne Bridge) und schaltet den Nebel mit echten Tastenereignissen.

const WorldState := preload("res://state/world_state.gd")
const Settings := preload("res://widgets/host/settings.gd")
const Keys := preload("res://widgets/host/keys.gd")
const FogControl := preload("res://view/fog_control.gd")
const ALPHABET := "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
# 20 x 8 Zellen zu 64 Elmos, je 4 Spalten: unbekannt, erkundet, in Sicht, nur Radar, eigener Stoersender.
# Radar reicht zusaetzlich in die rechte Haelfte des Sichtblocks (Radarkante innerhalb der Sicht).
const CELLS := Vector2i(20, 8)
const MAP := Vector2(1280, 512)
const IMAGE := Vector2i(640, 256)  # 2 Elmos je Bildpunkt
const AT := {"unbekannt": 128, "erkundet": 384, "sicht": 576, "radar": 896, "stoerer": 1152}  # x in Elmos

var checks := 0
var failed := false
var finished := false
var viewport: SubViewport

func _init() -> void:
	if "--keys" in OS.get_cmdline_user_args():
		_keys.call_deferred()
	else:
		_render.call_deferred()

func _check(ok: bool, text: String) -> void:
	checks += 1
	print("FOG %s: %s" % ["ok" if ok else "FAIL", text])
	failed = failed or not ok

func _done() -> void:
	_check(finished, "alle Teile durchgelaufen")
	if not failed:
		print("FOG OK: %d Pruefungen" % checks)
	quit(1 if failed else 0)

func _press(code: Key, ctrl: bool) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.ctrl_pressed = ctrl
		event.pressed = pressed
		root.push_input(event)
	await process_frame

# ---- Tasten im echten Client

func _keys() -> void:
	var main: Node = load("res://main.tscn").instantiate()
	root.add_child(main)
	for i in 3:
		await process_frame
	var sight: RefCounted = main.state.sight
	_check(sight.enabled, "Nebel ab Werk an")
	_check(main.host.keys.specs("togglelos") == ["Ctrl+L"], "togglelos auf Ctrl+L: %s" % [main.host.keys.specs("togglelos")])
	await _press(KEY_L, true)
	_check(not sight.enabled, "Ctrl+L schaltet den Nebel aus")
	await _press(KEY_L, false)
	_check(not sight.enabled, "L ohne Ctrl schaltet nicht")
	await _press(KEY_L, true)
	_check(sight.enabled, "Ctrl+L schaltet den Nebel wieder an")
	_check(main.host.errors.is_empty(), "Widgets ohne Ladefehler: %s" % [main.host.errors])
	main.queue_free()
	await process_frame
	finished = true
	_done()

# ---- Bild

# left: Zellwert der ersten 4 Spalten (0: unbekannt).
func _grid(first: bool, left := 0) -> Dictionary:
	var rows := []
	for row in CELLS.y:
		var text := ""
		for col in range(0, CELLS.x, 2):
			var pair := []
			for c in [col, col + 1]:
				var v := left if c < 4 else 0
				if c >= 4 and c < 8:
					v = 1 if first else 0  # erst gesehen, dann nur erkundet
				elif c >= 8 and c < 12:
					v = 3 if c >= 10 else 1
				elif c >= 12 and c < 16:
					v = 2
				elif c >= 16:
					v = 4
				pair.append(v)
			text += ALPHABET[8 * pair[0] + pair[1]]
		rows.append([row, text])
	return {"rows": rows, "full": first}

func _shot() -> Image:
	for i in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	return viewport.get_texture().get_image()

# Mittlere Farbe um (x in Elmos, Bildmitte), Werte wie am Bildschirm (0..1).
func _color(image: Image, x: int) -> Vector3:
	var sum := Vector3.ZERO
	var center := Vector2i(x / 2, IMAGE.y / 2)
	for dy in range(-8, 8):
		for dx in range(-8, 8):
			var c := image.get_pixel(center.x + dx, center.y + dy)
			sum += Vector3(c.r, c.g, c.b)
	return sum / 256.0

static func _lum(c: Vector3) -> float:
	return c.dot(Vector3(0.299, 0.587, 0.114))

static func _saturation(c: Vector3) -> float:
	var high := maxf(c.x, maxf(c.y, c.z))
	return 0.0 if high <= 0.0 else (high - minf(c.x, minf(c.y, c.z))) / high

# Bildpunkt mit dem groessten Wert nahe einer Kante (je Bildzeile gesucht, ueber 16 Zeilen gemittelt).
func _edge(image: Image, x: int, value: Callable) -> Vector3:
	var sum := Vector3.ZERO
	for y in range(IMAGE.y / 2 - 8, IMAGE.y / 2 + 8):
		var best := Vector3.ZERO
		var score := -INF
		for px in range(x / 2 - 6, x / 2 + 7):
			var c := image.get_pixel(px, y)
			var v := Vector3(c.r, c.g, c.b)
			if value.call(v) > score:
				score = value.call(v)
				best = v
		sum += best
	return sum / 16.0

func _same(a: Image, b: Image) -> int:  # groesste Abweichung je Kanal in Stufen
	var left := a.get_data()
	var right := b.get_data()
	var most := 0
	for i in left.size():
		most = maxi(most, absi(left[i] - right[i]))
	return most

func _solid(color: Color) -> ImageTexture:
	var image := Image.create(4, 4, false, Image.FORMAT_RGBA8)
	image.fill(color)
	return ImageTexture.create_from_image(image)

func _plane(material: Material, height: float) -> MeshInstance3D:
	var mesh := PlaneMesh.new()
	mesh.size = MAP
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	node.position = Vector3(MAP.x / 2.0, height, MAP.y / 2.0)
	viewport.add_child(node)
	return node

func _scene() -> void:
	viewport = SubViewport.new()
	viewport.size = IMAGE
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = MAP.y
	camera.far = 4000.0
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color.BLACK
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color.WHITE
	environment.ambient_light_energy = 0.3
	camera.environment = environment
	viewport.add_child(camera)
	camera.position = Vector3(MAP.x / 2.0, 1000, MAP.y / 2.0)
	camera.rotation_degrees = Vector3(-90, 0, 0)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-70, 30, 0)
	viewport.add_child(light)

# Pruefungen je Boden; base: Bild desselben Bodens ohne Sichtdaten.
func _states(name: String, base: Image, image: Image, edges: bool) -> void:
	var was := {}
	var now := {}
	var ratio := {}
	for key in AT:
		was[key] = _color(base, AT[key])
		now[key] = _color(image, AT[key])
		ratio[key] = _lum(now[key]) / maxf(_lum(was[key]), 0.001)
	print("FOG wert %s: Helligkeit zum Bild ohne Sichtdaten %s" % [name, ratio])
	_check(now["sicht"].distance_to(was["sicht"]) < 0.012, "%s: in Sicht unveraendert (%s / %s)" % [name, now["sicht"], was["sicht"]])
	_check(ratio["erkundet"] > 0.4 and ratio["erkundet"] < 0.75, "%s: erkundet dunkler" % name)
	_check(ratio["unbekannt"] > 0.15 and ratio["unbekannt"] < ratio["erkundet"] - 0.1, "%s: unbekannt am dunkelsten, lesbar" % name)
	_check(_saturation(now["erkundet"]) < _saturation(was["erkundet"]) - 0.05, "%s: erkundet entsaettigt" % name)
	var blue := func(c: Vector3): return c.z / maxf(c.x, 0.001)
	_check(blue.call(now["unbekannt"]) > blue.call(now["erkundet"]) * 1.15, "%s: unbekannt blaugrau" % name)
	var green := func(c: Vector3): return c.y / maxf(c.x, 0.001)
	_check(green.call(now["radar"]) > green.call(now["unbekannt"]) * 1.15, "%s: Radar ohne Sicht gruenlich" % name)
	var red := func(c: Vector3): return c.x / maxf(c.y + c.z, 0.001)
	_check(red.call(now["stoerer"]) > red.call(now["unbekannt"]) * 1.15, "%s: Stoersender rot" % name)
	if not edges:
		return
	# Sichtkante rechts des Sichtblocks (x 768), Radarkante innerhalb der Sicht (x 640) und zum Stoerer (x 1024).
	var near := _edge(image, 768, func(c: Vector3): return _lum(c))
	_check(_lum(near) > _lum(now["sicht"]) + 0.04, "%s: helle Sichtkante (%.3f > %.3f)" % [name, _lum(near), _lum(now["sicht"])])
	var bluest := func(c: Vector3): return c.z - c.x
	var far := _edge(image, 1024, bluest)
	_check(far.z > far.x + 0.2 and far.z > now["radar"].z + 0.2, "%s: blaue Radarkante (%s)" % [name, far])
	var inner := _edge(image, 640, bluest)
	_check(bluest.call(inner) > bluest.call(now["sicht"]) + 0.03, "%s: Radarkante in Sicht schwaecher sichtbar (%s)" % [name, inner])
	_check(bluest.call(inner) < bluest.call(far), "%s: Radarkante in Sicht schwaecher als ausserhalb" % name)
	var none := _edge(image, 128, func(c: Vector3): return _lum(c))
	_check(_lum(none) < _lum(now["unbekannt"]) * 1.25, "%s: ohne Grenze keine Linie" % name)

# Ganz nah (32 Bildpunkte je Elmo) bleibt eine schraege Sichtkante geschlossen: je Bildzeile genau ein schmaler Strich.
# Sicht in Zeile r westlich von Spalte 8 + r; die Treppe ist punktsymmetrisch, ihre Kante geht durch (704, 224).
func _close_line(sight: RefCounted, plane: MeshInstance3D, material: Material) -> void:
	var rows := []
	for row in CELLS.y:
		var text := ""
		for col in range(0, CELLS.x, 2):
			text += ALPHABET[8 * int(col < 8 + row) + int(col + 1 < 8 + row)]
		rows.append([row, text])
	sight.apply({"rows": rows, "full": false}, 15)
	sight.tick(1.0)
	plane.material_override = material
	var camera := viewport.get_camera_3d()
	var whole := camera.size
	var from := camera.position
	camera.size = IMAGE.y / 32.0
	camera.position = Vector3(704, from.y, 224)
	var image := await _shot()
	camera.size = whole
	camera.position = from
	var bad := []
	var widths := {}
	for y in IMAGE.y:
		var runs := 0
		var width := 0
		var inside := false
		for x in IMAGE.x:
			var on := image.get_pixel(x, y).b > 0.45  # Boden hoechstens 0.35, Linie rund 0.6 bis 0.7
			if on:
				width += 1
				if not inside:
					runs += 1
			inside = on
		widths[width] = true
		if runs != 1 or width > 6:
			bad.append([y, runs, width])
	_check(bad.is_empty(), "ganz nah: Sichtkante geschlossen und schmal (Breiten %s, %d Zeilen falsch, [Zeile, Striche, Breite] %s)"
		% [widths.keys(), bad.size(), bad.slice(0, 4)])

# Genau halb ueberblendet steht eine Flaeche, die erscheint oder verschwindet, ueberall bei 0.5: dort darf keine
# Linienfarbe aufleuchten, das Bild liegt zwischen Anfang und Ende.
func _halfway(sight: RefCounted, plane: MeshInstance3D, materials: Dictionary) -> void:
	# [Name, x in Elmos (Mitte eines Blocks), Raster davor, Raster danach]
	var cases := [
		["Sicht erscheint", AT["erkundet"], _grid(false), _grid(true)],
		["Sicht verschwindet", AT["erkundet"], _grid(true), _grid(false)],
		["Radar erscheint", AT["unbekannt"], _grid(false), _grid(false, 2)],
		["Radar verschwindet", AT["unbekannt"], _grid(false, 2), _grid(false)],
	]
	var frame := 20
	for name in ["Gelaende", "Boden"]:
		plane.material_override = materials[name]
		for case in cases:
			var shots := []
			for grid: Dictionary in [case[2], case[3]]:
				grid["full"] = false
				frame += 1
				sight.apply(grid, frame)
				if shots.is_empty():
					sight.tick(1.0)
					shots.append(_color(await _shot(), case[1]))
			sight.tick(sight.BLEND_TIME / 2.0)
			_check(sight.blend == 0.5, "%s, %s: genau halb ueberblendet (%s)" % [name, case[0], sight.blend])
			var half := _color(await _shot(), case[1])
			sight.tick(1.0)
			shots.append(_color(await _shot(), case[1]))
			var low: Vector3 = shots[0].min(shots[1]) - Vector3.ONE * 0.03
			var high: Vector3 = shots[0].max(shots[1]) + Vector3.ONE * 0.03
			_check(shots[0].distance_to(shots[1]) > 0.02 and half == half.clamp(low, high),
				"%s, %s: halb ohne Linienflaeche (%s, davor %s, danach %s)" % [name, case[0], half, shots[0], shots[1]])

func _render() -> void:
	_scene()
	var state := WorldState.new()
	var store := Settings.new()
	store.path = "user://fog_test.cfg"
	var bindings := Keys.new()
	var control := FogControl.new()
	root.add_child(control)
	control.setup(state.sight, store, bindings)

	var terrain := ShaderMaterial.new()
	terrain.shader = load("res://view/terrain.gdshader")
	terrain.set_shader_parameter("color_tex", _solid(Color(0.72, 0.42, 0.28)))
	terrain.set_shader_parameter("normal_tex", _solid(Color(0.5, 1.0, 0.5)))
	terrain.set_shader_parameter("map_size", MAP)
	terrain.set_shader_parameter("detail", 0.0)
	for key in ["crack_h", "pebble_h", "grain_h"]:
		terrain.set_shader_parameter(key, _solid(Color(0.5, 0.5, 0.5)))
	var ground := ShaderMaterial.new()
	ground.shader = load("res://view/ground.gdshader")
	ground.set_shader_parameter("map_size", MAP)
	var rock := ShaderMaterial.new()
	rock.shader = load("res://view/rock.gdshader")
	rock.set_shader_parameter("color_tex", _solid(Color(0.8, 0.5, 0.35)))
	rock.set_shader_parameter("map_size", MAP)

	var plane := _plane(terrain, 0.0)
	var bases := {}
	var materials := {"Gelaende": terrain, "Boden": ground, "Gestein": rock}
	for name in materials:  # noch kein Sichtraster
		plane.material_override = materials[name]
		bases[name] = await _shot()
		_check(_lum(_color(bases[name], AT["unbekannt"])) > 0.08, "%s: ohne Sichtdaten nicht dunkel (%s)" % [name, _color(bases[name], AT["unbekannt"])])

	var hello := {"map": "m", "map_size": [MAP.x, MAP.y], "sight_grid": {"cell": 64.0, "size": [20.0, 8.0]}}
	plane.material_override = terrain
	state.sight.hello(hello)
	_check(_same(await _shot(), bases["Gelaende"]) == 0, "Raster angekuendigt, noch keine Daten: Bild gleich")
	state.sight.apply(_grid(true), 10)
	state.sight.apply(_grid(false), 11)
	state.sight.tick(1.0)

	var fogged := {}
	for name in materials:
		plane.material_override = materials[name]
		fogged[name] = await _shot()
		_states(name, bases[name], fogged[name], name != "Gestein")
		if OS.get_environment("ZKG_FOG_SHOTS") != "":
			fogged[name].save_png(OS.get_environment("ZKG_FOG_SHOTS").path_join("raster-%s.png" % name))
	rock.set_shader_parameter("space", true)
	plane.material_override = rock
	var spaced := await _shot()
	state.sight.enabled = false
	_check(_same(spaced, await _shot()) == 0, "Brocken im All bleiben ohne Nebel")
	state.sight.enabled = true

	plane.material_override = terrain
	var unknown := _lum(_color(fogged["Gelaende"], AT["unbekannt"]))
	var explored := _lum(_color(fogged["Gelaende"], AT["erkundet"]))
	await _press(KEY_L, true)
	_check(not state.sight.enabled and _same(await _shot(), bases["Gelaende"]) == 0, "Ctrl+L aus: Bild wie ohne Sichtdaten")
	await _press(KEY_L, true)
	_check(state.sight.enabled and _same(await _shot(), fogged["Gelaende"]) == 0, "Ctrl+L an: Nebel wie zuvor")

	_check(store.set_value("fog", "helligkeit", 1.4) == "", "Helligkeit setzen")
	var image := await _shot()
	_check(_lum(_color(image, AT["unbekannt"])) > unknown + 0.03 and _lum(_color(image, AT["erkundet"])) > explored + 0.03,
		"Helligkeit 1.4: Nebel heller")
	_check(_color(image, AT["sicht"]).distance_to(_color(fogged["Gelaende"], AT["sicht"])) < 0.005, "Helligkeit: Sicht unveraendert")
	_check(store.set_value("fog", "helligkeit", 0.7) == "", "Helligkeit 0.7")
	_check(_lum(_color(await _shot(), AT["unbekannt"])) < unknown - 0.02, "Helligkeit 0.7: Nebel dunkler")
	_check(store.set_value("fog", "helligkeit", 3.0) != "", "Helligkeit ausserhalb des Bereichs abgewiesen")
	store.set_value("fog", "helligkeit", 1.0)
	_check(store.set_value("fog", "erkundet", false) == "", "erkundet abschalten")
	image = await _shot()
	_check(_color(image, AT["erkundet"]).distance_to(_color(image, AT["unbekannt"])) < 0.008, "ohne erkundet wie unbekannt")

	# Gespeicherte Werte gelten beim naechsten Start.
	store.set_value("fog", "helligkeit", 1.4)
	RenderingServer.global_shader_parameter_set(&"zkg_fog_gain", 1.0)
	RenderingServer.global_shader_parameter_set(&"zkg_fog_explored", true)
	var again := Settings.new()
	again.path = store.path
	again.load_user()
	var second := FogControl.new()
	second.setup(state.sight, again, Keys.new())
	image = await _shot()
	_check(_lum(_color(image, AT["unbekannt"])) > unknown + 0.03
		and _color(image, AT["erkundet"]).distance_to(_color(image, AT["unbekannt"])) < 0.008, "gespeicherte Einstellungen gelten")
	second.free()
	store.set_value("fog", "helligkeit", 1.0)
	store.set_value("fog", "erkundet", true)

	await _close_line(state.sight, plane, terrain)
	await _halfway(state.sight, plane, materials)
	plane.material_override = terrain
	state.sight.disconnect_bridge()
	_check(_same(await _shot(), bases["Gelaende"]) == 0, "Verbindung verloren: nichts dunkel")
	control.queue_free()
	viewport.queue_free()
	state = null
	await process_frame
	finished = true
	_done()
