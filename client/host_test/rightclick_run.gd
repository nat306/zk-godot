extends SceneTree
# Rechtsklick-Regeln wie Zero-K (state/commands.gd context) mit echtem Zustand, Weltbild, Eingabe und
# Minimap-Widget, ohne Bridge (tests/test_rightclick.py):
# godot --headless --path client --script res://host_test/rightclick_run.gd
# Maus-Ereignisse gehen durch das Fenster, gesendete Befehle werden aufgefangen. Quellen: Zero-K v1.14.10.3,
# LuaUI/Widgets.

const Host := preload("res://widgets/host/host.gd")
const WorldState := preload("res://state/world_state.gd")
const WorldView := preload("res://view/world_view.gd")
const Commands := preload("res://state/commands.gd")
const Controls := preload("res://input/controls.gd")
const GUARD := 25
const RECLAIM := 90
const SIZE := Vector2(6144, 4096)
# Metallpunkte; Hoehe 0 wie das flache Gelaende ohne Karte.
const SPOT := Vector2(3000, 2000)
const OTHER := Vector2(4200, 2000)
# Einheiten: id -> [Typ, Ort, Sicht, Felder]
const CON := 1        # Bauer mit Extraktor und Waffe
const RAIDER := 2
const FACTORY := 3    # unbeschaedigt
const CON_HURT := 4
const CON_NEW := 5    # unfertig
const HURT := 6       # beschaedigt, weder Bauer noch Fabrik
const FACTORY_ALLY := 7  # verbuendet, beschaedigt
const ENEMY := 8
const ENEMY_NEW := 9
const FACTORY_NEW := 10  # unfertig
const UNARMED := 11   # Bauer mit Extraktor ohne Waffe
const PLAIN := 12     # Bauer ohne Extraktor
const HEALTHY := 13   # unbeschaedigt, weder Bauer noch Fabrik
const LAMP := 14       # Teleport-Leuchtfeuer
const LAMP_ENEMY := 15
const PAD := 16
const PAD_ALLY := 17
const PAD_ENEMY := 18
const PLANE := 19      # Flugzeug ohne Baufaehigkeit
const AIRCON := 20     # fliegender Bauer
const WAIT_AT_BEACON := 35171
const REARM := 33410
const UNITS := {
	CON: ["con", Vector2(2500, 1500), "own", {}], RAIDER: ["raider", Vector2(2700, 1500), "own", {}],
	FACTORY: ["factory", Vector2(2900, 1500), "own", {}], CON_HURT: ["con", Vector2(3100, 1500), "own", {"hp": 0.5}],
	CON_NEW: ["con", Vector2(3300, 1500), "own", {"hp": 0.3, "build": 0.3}],
	HURT: ["raider", Vector2(3500, 1500), "own", {"hp": 0.5}],
	FACTORY_ALLY: ["factory", Vector2(3700, 1500), "ally", {"hp": 0.5}],
	ENEMY: ["raider", Vector2(2700, 2500), "enemy", {}],
	ENEMY_NEW: ["raider", Vector2(2900, 2500), "enemy", {"build": 0.4}],
	FACTORY_NEW: ["factory", Vector2(3900, 1500), "own", {"build": 0.6}],
	UNARMED: ["unarmed", Vector2(2300, 1500), "own", {}], PLAIN: ["plain", Vector2(2100, 1500), "own", {}],
	HEALTHY: ["raider", Vector2(3300, 2500), "own", {}],
	LAMP: ["tele_beacon", Vector2(2100, 2200), "own", {}],
	LAMP_ENEMY: ["tele_beacon", Vector2(2100, 2800), "enemy", {}],
	PAD: ["staticrearm", Vector2(3500, 2000), "own", {}],
	PAD_ALLY: ["staticrearm", Vector2(3700, 2200), "ally", {}],
	PAD_ENEMY: ["staticrearm", Vector2(3500, 2800), "enemy", {}],
	PLANE: ["plane", Vector2(3900, 2500), "own", {}], AIRCON: ["aircon", Vector2(4100, 2500), "own", {}],
}

var checks := 0
var failed := false
var finished := false  # ein Skriptfehler bricht ab, ohne dass eine Pruefung scheitert
var sent: Array = []
var world: WorldState
var view: WorldView
var controls: Controls
var commands: Commands
var widget: Node
var offered := true  # command_descs nennt Bewachen und Zurueckgewinnen

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, text: String) -> void:
	checks += 1
	print("RECHTS %s: %s" % ["ok" if ok else "FAIL", text])
	failed = failed or not ok

func _frames(count := 3) -> void:
	for i in count:
		await process_frame

func _run() -> void:
	for name in ["keys.cfg", "widgets.cfg"]:
		DirAccess.remove_absolute("user://" + name)
	create_timer(90.0).timeout.connect(func(): quit(1))  # nach einem Skriptfehler nicht haengen
	await _test()
	_check(finished, "alle Teile durchgelaufen")
	if not failed:
		print("RECHTS OK: %d Pruefungen" % checks)
	quit(1 if failed else 0)

func _unit(id: int, defid: String, at: Vector2, visibility: String, extra := {}) -> void:
	var unit := {"id": id, "defid": defid, "team": 1 if visibility == "enemy" else 0,
		"pos": Vector3(at.x, 0, at.y), "dir": 0.0, "visibility": visibility}
	unit.merge(extra)
	world.apply_unit(unit)

func _setup() -> Node:
	world = WorldState.new()
	view = WorldView.new()
	controls = Controls.new()
	commands = Commands.new(world)
	commands.send = func(msg):
		if msg["msg"] == "command":
			sent.append(msg)
		return true
	var host := Host.new()
	var hud := CanvasLayer.new()
	controls.keys = host.keys
	for node in [view, controls, host, hud]:
		root.add_child(node)
	view.setup(world)
	controls.setup(world, view, commands)
	host.setup({"state": world, "controls": controls, "commands": commands, "hud": hud, "view": view, "pictures": null})
	host.load_all()
	_check(host.errors.is_empty() and host.widget("minimap") != null, "Widget geladen: %s" % [host.errors])
	widget = host.widget("minimap")
	host.stop("build_menu")  # braucht Einheitenbilder, die dieser Lauf nicht hat
	for node in [hud, controls, view]:
		host.tree_exited.connect(node.queue_free)
	return host

# Auswahl samt Befehlsliste der Bridge: Bewachen alle (ZK verbirgt es, cmd_areaguard.lua), Zurueckgewinnen Bauer.
func _select(ids: Array) -> void:
	world.select(ids)
	var list := []
	if offered:
		list = [{"id": GUARD, "name": "Guard", "action": "guard", "type": "icon_unit", "hidden": true, "units": ids},
			{"id": WAIT_AT_BEACON, "name": "Beacon Queue", "action": "beaconqueue", "type": "icon_unit", "hidden": true,
				"units": ids.filter(func(id): return UNITS[id][0] != "tele_beacon")},
			{"id": REARM, "name": "Rearm", "action": "rearm", "type": "icon_unit", "hidden": true,
				"units": ids.filter(func(id): return UNITS[id][0] in ["plane", "aircon"])},
			{"id": RECLAIM, "name": "Reclaim", "action": "reclaim", "type": "icon_unit_feature_or_area",
				"units": ids.filter(func(id): return UNITS[id][0] in ["con", "unarmed", "plain"])}]
	world.catalog.load_command_descs({"units": ids, "commands": list})

func _mouse(at: Vector2, button: int, down: bool, shift := false, meta := false) -> void:
	var e := InputEventMouseButton.new()
	e.position = at
	e.global_position = at
	e.button_index = button
	e.button_mask = (1 << (button - 1)) if down else 0
	e.shift_pressed = shift
	e.meta_pressed = meta
	e.pressed = down
	root.push_input(e, true)

func _motion(at: Vector2, mask := 0) -> void:
	var e := InputEventMouseMotion.new()
	e.position = at
	e.global_position = at
	e.button_mask = mask
	root.push_input(e, true)

func _look(at: Vector2) -> void:
	controls.follow_start = false
	view.camera.place(view.ground(Vector3(at.x, 0, at.y)), 900.0, 0.0, 55.0)
	await _frames()

func _on_unit(id: int) -> Vector2:
	var v: Node3D = view.views[id]
	return view.camera.unproject_position(v.position + Vector3(0, v.radius * 0.5, 0))

func _on_ground(at: Vector2) -> Vector2:
	return view.camera.unproject_position(view.ground(Vector3(at.x, 0, at.y)))

# Rechtsklick in der Welt auf eine Einheit (int) oder einen Bodenpunkt; liefert die gesendeten Befehle.
func _click(target, shift := false, meta := false) -> Array:
	await _look(UNITS[target][1] if target is int else target)
	var at := _on_unit(target) if target is int else _on_ground(target)
	sent.clear()
	commands.burst_at = -Commands.BURST_MS
	_motion(at)
	_mouse(at, MOUSE_BUTTON_RIGHT, true, shift, meta)
	_mouse(at, MOUSE_BUTTON_RIGHT, false, shift, meta)
	await _frames(8)
	return sent.duplicate()

# Rechtsklick auf der Minimap an einem Kartenpunkt.
func _map_click(at: Vector2) -> Array:
	var screen: Vector2 = widget.map.get_global_transform_with_canvas() * widget.to_map(at)
	sent.clear()
	commands.burst_at = -Commands.BURST_MS
	_mouse(screen, MOUSE_BUTTON_RIGHT, true)
	_mouse(screen, MOUSE_BUTTON_RIGHT, false)
	await _frames(8)
	return sent.duplicate()

func _is_cmd(list: Array, command: int, target: int, units: Array, queue := false, meta := false) -> bool:
	return list.size() == 1 and list[0]["type"] == "cmd" and list[0]["cmd"] == command \
		and list[0]["params"] == [target] and list[0]["units"] == units and list[0].get("right") == true \
		and list[0].get("queue", false) == queue and list[0].get("meta", false) == meta

func _is_order(list: Array, type: String, units: Array, target := -1) -> bool:
	return list.size() == 1 and list[0]["type"] == type and list[0]["units"] == units \
		and list[0].get("target_unit", -1) == target

func _is_mex(list: Array, spot: Vector2, units: Array, queue := false) -> bool:
	return list.size() == 1 and list[0]["type"] == "build" and list[0]["def"] == "staticmex" \
		and list[0]["units"] == units and list[0]["target"] == [spot.x, 0.0, spot.y] and list[0]["facing"] == 0 \
		and list[0].get("queue", false) == queue and not list[0].has("right")

func _test() -> void:
	var host := _setup()
	if widget == null:
		return
	await _frames()
	world.set_map(SIZE, "Pruefkarte")
	var builder := ["move", "fight", "patrol", "stop", "repair"]
	world.catalog.load_catalog({"units": {
		"con": {"mobile": true, "builder": true, "build_options": ["solar", "staticmex"],
			"orders": builder + ["attack"]},
		"unarmed": {"mobile": true, "builder": true, "build_options": ["staticmex"], "orders": builder},
		"plain": {"mobile": true, "builder": true, "build_options": ["solar"], "orders": builder},
		"raider": {"mobile": true, "orders": ["move", "fight", "patrol", "attack", "stop"]},
		"factory": {"builder": true, "factory": true, "build_options": ["con"], "footprint": [112, 144],
			"orders": builder},
		"plane": {"mobile": true, "orders": ["move", "fight", "patrol", "attack", "stop"]},
		"aircon": {"mobile": true, "builder": true, "build_options": ["solar"], "orders": builder},
		"tele_beacon": {"footprint": [48, 48]}, "staticrearm": {"footprint": [64, 64]},
		"staticmex": {"extractor": true, "footprint": [48, 48]},
		"solar": {"footprint": [80, 80]}}})
	world.catalog.load_spots({"spots": [[SPOT.x, 0.0, SPOT.y, 2.0], [OTHER.x, 0.0, OTHER.y, 2.0]]})
	for id in UNITS:
		_unit(id, UNITS[id][0], UNITS[id][1], UNITS[id][2], UNITS[id][3])
	world.phase = "running"
	world.game_changed.emit()
	await _frames(8)
	await _guard_checks()
	await _reclaim_checks()
	await _gadget_checks()
	await _mex_checks()
	await _drag_checks()
	await _minimap_checks()
	host.free()
	await _frames()
	finished = true

# unit_default_commands.lua:38-73
func _guard_checks() -> void:
	_select([CON])
	var got: Array = await _click(CON_HURT)
	_check(_is_cmd(got, GUARD, CON_HURT, [CON]), "beschaedigter Bauer: bewachen statt reparieren %s" % [got])
	got = await _click(FACTORY, true)
	_check(_is_cmd(got, GUARD, FACTORY, [CON], true), "unbeschaedigte Fabrik, Shift: bewachen %s" % [got])
	got = await _click(FACTORY_ALLY)
	_check(_is_cmd(got, GUARD, FACTORY_ALLY, [CON]), "verbuendete beschaedigte Fabrik: bewachen %s" % [got])
	got = await _click(CON_NEW)
	_check(_is_order(got, "repair", [CON], CON_NEW), "unfertiger Bauer: weiterbauen %s" % [got])
	got = await _click(FACTORY_NEW)
	_check(_is_order(got, "repair", [CON], FACTORY_NEW), "unfertige Fabrik: weiterbauen %s" % [got])
	got = await _click(HURT)
	_check(_is_order(got, "repair", [CON], HURT), "beschaedigte Kampfeinheit: reparieren %s" % [got])
	got = await _click(HEALTHY)
	_check(_is_order(got, "move", [CON]), "unbeschaedigte Kampfeinheit: fahren %s" % [got])
	got = await _click(FACTORY, false, true)
	_check(_is_cmd(got, GUARD, FACTORY, [CON], false, true), "Meta: bewachen vorn einreihen %s" % [got])
	_select([CON, CON_HURT])
	got = await _click(CON_HURT)
	_check(_is_cmd(got, GUARD, CON_HURT, [CON]), "Ziel in der Auswahl bewacht sich nicht selbst %s" % [got])
	_select([CON_HURT])
	got = await _click(CON_HURT)
	_check(_is_order(got, "move", [CON_HURT]), "nur das Ziel gewaehlt: wie bisher fahren %s" % [got])
	_select([RAIDER])
	got = await _click(FACTORY)
	_check(_is_cmd(got, GUARD, FACTORY, [RAIDER]), "Kampfeinheit auf Fabrik: bewachen %s" % [got])
	offered = false
	_select([CON])
	got = await _click(CON_HURT)
	_check(_is_order(got, "repair", [CON], CON_HURT), "Bewachen nicht angeboten: reparieren %s" % [got])
	got = await _click(FACTORY)
	_check(_is_order(got, "move", [CON]), "Bewachen nicht angeboten: fahren %s" % [got])
	offered = true

# unit_teleporter.lua and unit_bomber_command.lua, gadget:DefaultCommand
func _gadget_checks() -> void:
	_select([RAIDER, CON])
	var got: Array = await _click(LAMP)
	_check(_is_cmd(got, WAIT_AT_BEACON, LAMP, [CON, RAIDER]), "allied beacon: wait there %s" % [got])
	got = await _click(LAMP, true)
	_check(_is_cmd(got, WAIT_AT_BEACON, LAMP, [CON, RAIDER], true), "beacon with Shift: queued %s" % [got])
	got = await _click(LAMP, false, true)
	_check(_is_cmd(got, WAIT_AT_BEACON, LAMP, [CON, RAIDER], false, true), "beacon with Meta: at the front %s" % [got])
	got = await _click(LAMP, true, true)
	_check(_is_cmd(got, WAIT_AT_BEACON, LAMP, [CON, RAIDER], true, true), "beacon with Shift and Meta %s" % [got])
	got = await _click(LAMP_ENEMY)
	_check(got.size() == 1 and got[0]["type"] != "cmd", "enemy beacon: no wait order %s" % [got])
	_select([PLANE, AIRCON])
	got = await _click(PAD)
	_check(_is_cmd(got, REARM, PAD, [PLANE, AIRCON]), "own airpad with an aircraft: rearm %s" % [got])
	got = await _click(PAD_ALLY)
	_check(_is_cmd(got, REARM, PAD_ALLY, [PLANE, AIRCON]), "allied airpad: rearm %s" % [got])
	got = await _click(PAD, false, true)
	_check(_is_cmd(got, REARM, PAD, [PLANE, AIRCON], false, true), "airpad with Meta: rearm at the front %s" % [got])
	got = await _click(PAD_ENEMY)
	_check(got.size() == 1 and got[0]["type"] != "cmd", "enemy airpad: no rearm %s" % [got])
	_select([AIRCON])
	got = await _click(PAD)
	_check(_is_order(got, "move", [AIRCON]), "only a building aircraft: no rearm %s" % [got])
	_select([RAIDER])
	got = await _click(PAD)
	_check(_is_order(got, "move", [RAIDER]), "ground unit on an airpad: no rearm %s" % [got])
	offered = false
	_select([RAIDER])
	got = await _click(LAMP)
	_check(_is_order(got, "move", [RAIDER]), "wait at beacon not offered: move %s" % [got])
	offered = true

# unit_default_commands.lua:47-54
func _reclaim_checks() -> void:
	_select([UNARMED])
	var got: Array = await _click(ENEMY)
	_check(_is_order(got, "move", [UNARMED]), "fertiger Gegner ohne Waffe: fahren statt zurueckgewinnen %s" % [got])
	got = await _click(ENEMY_NEW)
	_check(_is_cmd(got, RECLAIM, ENEMY_NEW, [UNARMED]), "unfertiger Gegner ohne Waffe: zurueckgewinnen %s" % [got])
	_select([CON])
	got = await _click(ENEMY_NEW)
	_check(_is_order(got, "attack", [CON], ENEMY_NEW), "mit Waffe: angreifen %s" % [got])
	_select([RAIDER])
	got = await _click(ENEMY)
	_check(_is_order(got, "attack", [RAIDER], ENEMY), "Angriff unveraendert %s" % [got])

# cmd_mex_placement.lua:357-374, 1322-1347, 1392-1397; api_shared_functions.lua:290-316
func _mex_checks() -> void:
	_select([CON])
	var got: Array = await _click(SPOT + Vector2(36, 36))  # 51 Elmos
	_check(_is_mex(got, SPOT, [CON]), "freier Metallpunkt, 51 Elmos daneben: Extraktor %s" % [got])
	got = await _click(SPOT + Vector2(48, 48))  # 68 Elmos
	_check(_is_order(got, "move", [CON]), "68 Elmos daneben: fahren %s" % [got])
	_select([CON, UNARMED])
	got = await _click(SPOT, true)
	_check(_is_mex(got, SPOT, [CON, UNARMED], true), "zwei Bauer, Shift: Extraktor angehaengt %s" % [got])
	for other in [RAIDER, PLAIN, FACTORY]:
		_select([CON, other])
		got = await _click(SPOT)
		_check(got.size() >= 1 and got.all(func(m): return m["type"] == "move"),
			"Auswahl nicht nur Extraktorbauer (%s): fahren %s" % [UNITS[other][0], got])
	_select([CON])
	got = await _click(SPOT, false, true)
	_check(got.is_empty(), "Meta auf freiem Punkt: nichts senden %s" % [got])
	_unit(20, "raider", SPOT, "own")
	await _frames()
	await _look(SPOT)
	_check(commands.context_type(-1, Vector3(SPOT.x, 0, SPOT.y)) == "mex", "bewegliche Einheit belegt den Punkt nicht")
	world.remove_unit(20)
	for case in [["staticmex", "own", {}], ["staticmex", "enemy", {}], ["staticmex", "enemy", {"build": 0.5}],
			["solar", "own", {"build": 0.5}]]:
		_unit(20, case[0], SPOT, case[1], case[2])
		await _frames()
		_check(commands.context_type(-1, Vector3(SPOT.x, 0, SPOT.y)) == "move", "Punkt belegt: %s" % [case])
		world.remove_unit(20)
	for visibility in ["own", "ally"]:
		_unit(20, "staticmex", SPOT, visibility, {"build": 0.5})
		await _frames()
		sent.clear()  # direkt, damit nicht der Klick die Einheit trifft
		commands.burst_at = -Commands.BURST_MS
		commands.context(-1, Vector3(SPOT.x + 36, 0, SPOT.y + 36))
		_check(_is_order(sent, "repair", [CON], 20), "unfertiger Extraktor (%s): weiterbauen %s" % [visibility, sent])
		world.remove_unit(20)
	await _frames()
	_select([])
	got = await _click(SPOT)
	_check(got.is_empty(), "ohne Auswahl nichts %s" % [got])

# cmd_customformations2.lua:95-109, 182-184, 692-717: Ziehen faehrt, ein Klick bewacht.
func _drag_checks() -> void:
	_select([CON])
	await _look(UNITS[FACTORY][1])
	var from := _on_unit(FACTORY)
	var to := _on_ground(UNITS[FACTORY][1] + Vector2(0, 300))
	sent.clear()
	commands.burst_at = -Commands.BURST_MS
	_motion(from)
	_mouse(from, MOUSE_BUTTON_RIGHT, true)
	_check(sent.is_empty(), "Druck auf Bewachenswertes sendet noch nichts")
	_motion(from.lerp(to, 0.5), MOUSE_BUTTON_MASK_RIGHT)
	_motion(to, MOUSE_BUTTON_MASK_RIGHT)
	_mouse(to, MOUSE_BUTTON_RIGHT, false)
	await _frames(8)
	# One unit over a guardable one: no path mode (ZK), one move to the middle of the line.
	_check(sent.size() == 1 and sent[0]["type"] == "move" \
		and absf(sent[0]["target"][2] - (UNITS[FACTORY][1].y + 150.0)) < 20.0, "Zug von der Fabrik weg: fahren %s" % [sent])

func _minimap_checks() -> void:
	_select([CON])
	var got: Array = await _map_click(UNITS[CON_HURT][1])
	_check(_is_cmd(got, GUARD, CON_HURT, [CON]), "Minimap: bewachen %s" % [got])
	got = await _map_click(SPOT)
	_check(_is_mex(got, SPOT, [CON]), "Minimap: Extraktor %s" % [got])
	got = await _map_click(UNITS[HURT][1])
	_check(_is_order(got, "repair", [CON], HURT), "Minimap: reparieren %s" % [got])
