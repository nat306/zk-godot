extends SceneTree
# Range and aim previews (view/reach_overlay.gd, state/reach.gd, tests/test_reach.py): the real client headless
# without a bridge, messages injected. Argument --part=<name> runs one part.

const WorldState := preload("res://state/world_state.gd")
const Overlay := preload("res://view/reach_overlay.gd")

var checks := 0
var failed := false
var main: Node
var reach: Node3D

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, text: String) -> void:
	checks += 1
	print("REACH %s: %s" % ["ok" if ok else "FAIL", text])
	failed = failed or not ok

func _frames(n := 2) -> void:
	for i in n:
		await process_frame

# Long enough for both refresh intervals of the overlay.
func _settle() -> void:
	reach.update(1.0)
	await _frames()

func _send(kind: String, fields: Dictionary) -> void:
	var msg := fields.merged({"protocol_version": WorldState.PROTOCOL_VERSION, "msg": kind})
	main.state.handle(JSON.parse_string(JSON.stringify(msg)))

func _type(over := {}, mobile := false) -> Dictionary:
	return {"human": "x", "mobile": mobile, "builder": false, "footprint": [32, 32], "build_options": [],
		"orders": ["move", "attack", "stop"], "metal": 100}.merged(over, true)

func _unit(id: int, def: String, x: float, z: float, over := {}) -> Dictionary:
	return {"id": id, "defid": def, "team": 0, "pos": [x, 0, z], "visibility": "own"}.merged(over, true)

func _enemy(id: int, def: String, x: float, z: float, over := {}) -> Dictionary:
	return _unit(id, def, x, z, {"visibility": "enemy", "team": 1}.merged(over, true))

# sight: cells in line of sight as [column, row] of the 8x8 grid; the rest is dark.
func _snap(units: Array, sight := []) -> void:
	var alphabet := "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
	var rows := []
	for row in 8:
		var text := ""
		for pair in 4:
			var west := 8 if [pair * 2, row] in sight else 0
			var east := 1 if [pair * 2 + 1, row] in sight else 0
			text += alphabet[west + east]
		rows.append([row, text])
	main.state.set_frame(main.state.frame + 1)
	# As the bridge: one full grid per connection, then rows only (a second full grid means another alliance).
	_send("snapshot", {"frame": main.state.frame, "units": units,
		"sight": {"full": not main.state.sight.known, "rows": rows}})

# Rings of a layer as [x, z, radius].
func _plain(layer: String) -> Array:
	var out: Array = reach.rings[layer].map(func(r): return [r[0], r[1], r[2]])
	out.sort()
	return out

func _mesh_ok(layer: String) -> bool:
	var mesh: ArrayMesh = reach.mesh_of(layer)
	var wanted := 0
	for r in reach.rings[layer]:
		wanted += 2 * (Overlay.segments(r[2]) + 1)
	if wanted == 0:
		return mesh.get_surface_count() == 0
	return mesh.get_surface_count() == 1 and mesh.surface_get_array_len(0) == wanted

func _run() -> void:
	root.size = Vector2i(1280, 720)
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await _frames(3)
	main.view.icons.world = null
	reach = main.view.reach
	_send("hello", {"map": "m", "map_size": [8192, 8192], "my_team": 0, "my_ally_team": 0, "spectator": false,
		"sight_grid": {"cell": 1024, "size": [8, 8]},
		"teams": [{"id": 0, "ally_team": 0, "color": [0, 0, 1], "name": "a", "ai": false}]})
	_send("catalog", {"units": {
		"turretlaser": _type({"weapon_ranges": [430]}), "turretmissile": _type({"weapon_ranges": [610]}),
		"staticantinuke": _type({"weapon_ranges": [3000], "coverage": 2500}),
		"staticshield": _type({"coverage": 350}),
		"staticradar": _type({"sensors": {"radar": 2100}}),
		"staticmissilesilo": _type(), "tacnuke": _type({"weapon_ranges": [3500]}),
		"raider": _type({"weapon_ranges": [300, 120], "aim": {"kind": "direct", "aoe": 40, "scatter": 0.1,
			"range": 300}}, true),
		"arty": _type({"metal": 1000, "weapon_ranges": [900], "aim": {"kind": "wobble", "aoe": 96,
			"scatter": 20, "range_scatter": 0.2, "range": 900}}, true),
		"comm": _type({}, true), "con": _type({"builder": true, "build_options": ["energyfusion", "solar"]}, true),
		"energyfusion": _type({"blast": [380]}), "solar": _type({"blast": [60, 200]}),
		"bad": _type({"weapon_ranges": [-1, "x"], "blast": "x", "coverage": -5,
			"aim": {"kind": 3, "aoe": 1, "scatter": 1}}),
		}, "weapons": {}, "menu": {}})
	_send("game", {"phase": "running", "frame": 1})
	var part := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--part="):
			part = a.substr(7)
	await call("_part_" + part)
	if not failed:
		print("REACH PART OK %s: %d checks" % [part, checks])
	quit(1 if failed else 0)

func _part_defence() -> void:
	var seen := [[1, 1], [3, 1]]  # cells of the first two enemy positions
	var units := [_enemy(1, "turretlaser", 1500, 1500), _enemy(2, "turretmissile", 3500, 1500),
		_enemy(3, "staticradar", 5000, 5000), _enemy(4, "staticmissilesilo", 6000, 6000),
		_enemy(5, "tacnuke", 6000, 6500), _enemy(6, "staticshield", 7000, 7000),
		_unit(7, "turretlaser", 2000, 5000), _unit(8, "staticantinuke", 4000, 6000),
		_unit(9, "turretlaser", 2000, 7000, {"visibility": "ally"})]
	_snap(units, seen)
	await _settle()
	_check(_plain("defence") == [[1500.0, 1500.0, 430.0], [3500.0, 1500.0, 610.0], [3500.0, 1500.0, 613.0],
		[4000.0, 6000.0, 2500.0], [6000.0, 6000.0, 3500.0], [7000.0, 7000.0, 350.0]],
		"enemy ground, mixed, silo and shield rings, own antinuke only: %s" % [_plain("defence")])
	var colours := {}
	for r in reach.rings["defence"]:
		colours[r[2]] = Color(r[3], 1.0)
	_check(colours.get(430.0) == Color(1, 0, 0) and colours.get(613.0) == Color(0, 1, 0)
		and colours.get(2500.0) == Color(1, 1, 1) and colours.get(350.0) == Color(1, 0, 1)
		and colours.get(3500.0) == Color(1, 0.4, 0), "colours of gui_defenserange: %s" % [colours])
	_check(_mesh_ok("defence"), "one surface with all rings")
	var builds: int = reach.builds["defence"]
	_snap(units, seen)
	await _settle()
	_check(reach.builds["defence"] == builds, "unchanged rings are not rebuilt")
	# Turret 1 leaves sight, turret 2 becomes an untyped radar contact.
	var rest := units.slice(2)
	rest.append(_enemy(2, "", 3500, 1500, {"visibility": "radar", "team": -1}))
	_snap(rest, [])
	await _settle()
	_check([1500.0, 1500.0, 430.0] in _plain("defence"), "enemy defence out of sight is remembered")
	_check([3500.0, 1500.0, 610.0] in _plain("defence"), "untyped radar contact keeps the known ring")
	_watch(rest, _around(1, 1), 8)
	_check(not [1500.0, 1500.0, 430.0] in _plain("defence"), "gone once its place is seen without it")
	_snap(units.filter(func(u): return u["id"] != 8), seen)
	await _settle()
	_check(not [4000.0, 6000.0, 2500.0] in _plain("defence"), "own defence gone with the unit")
	main.state.clear()
	await _settle()
	_check(_plain("defence").is_empty() and reach.known.is_empty() and _mesh_ok("defence"),
		"connection lost: nothing remembered")

# The four cells whose centres surround a place just west and north of the centre of cell [column, row].
func _around(column: int, row: int) -> Array:
	return [[column - 1, row - 1], [column, row - 1], [column - 1, row], [column, row]]

# One snapshot and one look of the overlay per step of 0.5 s.
func _watch(units: Array, sight: Array, steps: int) -> void:
	for i in steps:
		_snap(units, sight)
		reach.update(0.5)

func _part_memory() -> void:
	var turret := _enemy(1, "turretlaser", 1500, 1500)
	var ring := [1500.0, 1500.0, 430.0]
	var near := _around(1, 1)
	_watch([turret], near, 1)
	# The spotter dies: the unit is gone at once, the grid still says "in sight" for a moment.
	_watch([], near, 3)
	_watch([], [], 12)
	_check(ring in _plain("defence"), "remembered although unit and sight were lost one after the other")
	# Edge of sight: the centre of the own cell is seen, the place of the defence may not be.
	_watch([], [[1, 1]], 12)
	_check(ring in _plain("defence"), "remembered at the edge of sight")
	for missing in near:
		_watch([], near.filter(func(c): return c != missing), 12)
		_check(ring in _plain("defence"), "remembered while cell %s is dark" % [missing])
	_watch([], near, 4)
	_watch([], [], 1)
	_watch([], near, 4)
	_check(ring in _plain("defence"), "interrupted sight does not add up")
	_watch([turret], near, 1)
	_watch([], near, 4)
	_check(ring in _plain("defence"), "seen again: the confirmation starts anew")
	_watch([], [], 1)
	_snap([], near)
	reach.update(0.5)
	for i in 12:
		reach.update(0.5)  # no new frame
	_check(ring in _plain("defence"), "no confirmation without new data")
	_watch([], [], 1)
	_watch([], near, 1)
	_snap([], near)
	reach.update(60.0)
	_check(ring in _plain("defence"), "one hitch does not confirm")
	_watch([], near, 6)
	_check(not ring in _plain("defence") and reach.known.is_empty(), "gone after lasting sight without it")
	# Reported destroyed: gone at once, also when the snapshot dropped it before.
	for listed in [true, false]:
		_watch([turret], near, 1)
		_check(ring in _plain("defence"), "ring before the destruction")
		if not listed:
			_watch([], [], 1)
		_send("unit_removed", {"frame": main.state.frame, "id": 1, "reason": "destroyed"})
		await _settle()
		_check(not ring in _plain("defence"), "destroyed, listed %s: gone" % listed)
	_watch([turret], near, 1)
	_send("unit_removed", {"frame": main.state.frame, "id": 1})
	await _settle()
	_check(ring in _plain("defence"), "removed without reason: remembered")
	# A spectator changes alliance: a second full grid, nothing of the old side stays.
	_watch([], [], 1)
	_check(ring in _plain("defence"), "still remembered before the change")
	var rows := range(8).map(func(r): return [r, "AAAA"])
	_send("snapshot", {"frame": main.state.frame + 1, "units": [], "sight": {"full": true, "rows": rows}})
	await _settle()
	_check(_plain("defence").is_empty() and reach.known.is_empty(), "other alliance: memory dropped")

func _part_selection() -> void:
	var settings: RefCounted = main.host.settings
	_check(settings.value("reach", "weapons") == false, "weapon ranges off by default as in Zero-K")
	_snap([_unit(1, "raider", 1000, 1000), _unit(2, "comm", 3000, 1000, {"weapon_ranges": [275]}),
		_unit(3, "bad", 5000, 1000), _enemy(4, "raider", 6000, 1000, {"cloak": {"on": true, "radius": 75},
		"weapon_ranges": [50]}), _unit(5, "raider", 1001, 1001)])
	main.state.select([1, 2, 3, 5])
	await _settle()
	_check(_plain("selection").is_empty(), "no weapon ring while off: %s" % [_plain("selection")])
	settings.set_value("reach", "weapons", true)
	await _settle()
	_check(_plain("selection") == [[1000.0, 1000.0, 120.0], [1000.0, 1000.0, 300.0], [3000.0, 1000.0, 275.0]],
		"every weapon, commander by unit, stacked units once, invalid values ignored: %s" % [_plain("selection")])
	_check(_mesh_ok("selection"), "selection mesh")
	_check(not main.state.units[4].has("cloak") and not main.state.units[4].has("weapon_ranges"),
		"reach fields of enemies are ignored")
	main.state.select([])
	await _settle()
	_check(_plain("selection").is_empty() and _mesh_ok("selection"), "deselected: no rings")

func _part_decloak() -> void:
	var units := [_unit(1, "raider", 1000, 1000, {"cloak": {"on": true, "radius": 75}}),
		_unit(2, "raider", 3000, 1000, {"cloak": {"on": false, "radius": 140}}), _unit(3, "raider", 5000, 1000),
		_unit(4, "raider", 6000, 1000, {"cloak": {"on": true, "radius": 90}})]
	_snap(units)
	main.state.select([1, 2, 3])
	await _settle()
	_check(_plain("selection") == [[1000.0, 1000.0, 75.0], [3000.0, 1000.0, 140.0]],
		"selected units that are cloaked or want to: %s" % [_plain("selection")])
	var colours: Array = reach.rings["selection"].map(func(r): return Color(r[3], 1.0))
	_check(colours == [Color(0.4, 0.4, 0.9), Color(0.9, 0.5, 0.3)], "blue cloaked, orange waiting: %s" % [colours])
	units[0].erase("cloak")
	_snap(units)
	await _settle()
	_check(_plain("selection") == [[3000.0, 1000.0, 140.0]], "ring ends with the cloak")

func _look(x: float, z: float) -> Vector2:
	var camera: Camera3D = main.view.camera
	camera.focus = Vector3(x, 0, z)
	camera.focus_goal = camera.focus
	await _frames(3)
	return camera.unproject_position(Vector3(x, 0, z))

func _hover(at: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = at
	main.controls._input(motion)
	main.controls._process(0.0)

func _space(down: bool) -> void:
	var key := InputEventKey.new()
	key.keycode = KEY_SPACE
	key.physical_keycode = KEY_SPACE
	key.pressed = down
	main.controls._input(key)
	main.controls._process(0.0)

func _part_blast() -> void:
	_snap([_unit(1, "con", 2000, 2000)])
	main.state.select([1])
	main.controls.follow_start = false
	var at := await _look(4096, 4096)
	main.controls.start_build("energyfusion")
	_hover(at)
	var site: Vector3 = main.controls.placement.position
	_check(_plain("cursor") == [[site.x, site.z, 380.0]] and absf(site.x - 4096) < 64,
		"fusion shows its blast at the build site: %s %s" % [_plain("cursor"), site])
	_check(_mesh_ok("cursor"), "cursor mesh")
	main.controls.start_build("solar")
	_hover(at)
	_check(_plain("cursor").is_empty(), "other buildings only with Space")
	_space(true)
	site = main.controls.placement.position
	_check(_plain("cursor") == [[site.x, site.z, 60.0], [site.x, site.z, 200.0]],
		"Space: own and upgraded blast: %s" % [_plain("cursor")])
	_space(false)
	_check(_plain("cursor").is_empty(), "released: gone")
	main.controls.start_build("energyfusion")
	_hover(at)
	main.controls.cancel_mode()
	main.controls._process(0.0)
	_check(_plain("cursor").is_empty(), "placement cancelled: gone")

func _part_aim() -> void:
	_snap([_unit(1, "raider", 4000, 4096), _unit(2, "raider", 3900, 4096), _unit(3, "arty", 3500, 4096)])
	main.controls.follow_start = false
	var at := await _look(4200, 4096)
	main.state.select([1, 2])
	_hover(at)
	_check(_plain("cursor").is_empty(), "no preview without attack order")
	main.controls.start_order("attack")
	_hover(at)
	var rings: Array = reach.rings["cursor"]
	_check(rings.size() == 2 and rings[0][2] == 40.0 and absf(rings[0][0] - 4200) < 4
		and Color(rings[0][3], 1.0) == Color(1, 0, 0) and absf(rings[1][2] - 30.0) < 1.0,
		"direct weapon: area and spread at the pointer: %s" % [rings])
	_check(_mesh_ok("cursor"), "cursor mesh")
	main.state.select([1, 2, 3])
	main.controls.start_order("attack")
	_hover(at)
	rings = reach.rings["cursor"]
	_check(rings.size() == 2 and rings[0][2] == 96.0 and absf(rings[1][2] - (0.2 * 700 + 20)) < 2,
		"the most valuable type aims, wobble spread: %s" % [rings])
	_check(Overlay.spread_radius({"kind": "direct", "scatter": 0.1, "range": 300.0}, 301.0) == 0.0
		and absf(Overlay.spread_radius({"kind": "direct", "scatter": 0.1, "range": 300.0}, 299.0) - 29.9) < 0.001,
		"no spread beyond the range")
	_check(Overlay.spread_radius({"kind": "orbital", "scatter": 50.0}, 9000.0) == 50.0
		and Overlay.spread_radius({"kind": "tracking", "scatter": 1.0}, 100.0) == 0.0, "orbital and tracking")
	main.controls.cancel_mode()
	main.controls._process(0.0)
	_check(_plain("cursor").is_empty(), "order ended: gone")

# Cost of the defence layer with many rings (printed, no threshold on time).
func _part_cost() -> void:
	var units := []
	for i in 200:
		units.append(_enemy(i + 1, "turretlaser", 200 + (i % 20) * 380, 200 + (i / 20) * 700))
	_snap(units)
	var start := Time.get_ticks_usec()
	var list: Array = reach.defence_rings()
	var looked := Time.get_ticks_usec() - start
	start = Time.get_ticks_usec()
	reach._show("defence", list)
	var built := Time.get_ticks_usec() - start
	start = Time.get_ticks_usec()
	reach._show("defence", reach.defence_rings())
	var again := Time.get_ticks_usec() - start
	print("REACH COST 200 rings: collect %d us, mesh %d us, unchanged round %d us" % [looked, built, again])
	_check(list.size() == 200 and reach.mesh_of("defence").get_surface_count() == 1, "200 rings, one draw call")

# With graphics: the ring shader draws a thin line of the ring colour where the ring lies, nothing inside it.
func _part_render() -> void:
	_snap([_enemy(1, "turretlaser", 4096, 4096)])
	main.controls.follow_start = false
	await _look(4096, 4096)
	await _settle()
	main.hud.visible = false
	await _frames(4)
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var shots := OS.get_environment("ZKG_RANGE_SHOTS")
	if shots != "":
		image.save_png(shots.path_join("reach.png"))
	var camera: Camera3D = main.view.camera
	var red := func(world_x: float) -> int:  # reddest columns around a point of the ground
		var at := camera.unproject_position(Vector3(world_x, Overlay.LIFT, 4096))
		var hits := 0
		for dx in range(-6, 7):
			var c := image.get_pixelv(Vector2i(at) + Vector2i(dx, 0))
			if c.r > c.g + 0.12 and c.r > c.b + 0.12:
				hits += 1
		return hits
	var line: int = red.call(4096.0 + 430.0)
	_check(line >= 1 and line <= 5, "thin red line on the ring: %d pixels" % line)
	_check(red.call(4096.0 + 215.0) == 0, "no colour inside the ring")
	main.queue_free()  # releases the textures of the sight grid before the renderer shuts down
	main = null
	await _frames(3)
