extends "res://play_test.gd"
# --couple-test=<Flaggendatei>: Kopplungstest gegen die echte Bridge (tests/couple_run.py) ueber dieselben
# Maus- und Tastaturereignisse wie play_test.gd. Je Punkt eine Zeile "KOPPLUNG PASS|FAIL|UNGEPRUEFT".
# Die Flaggendatei laesst das Test-Widget alle eigenen Einheiten sprengen (Spielende). Exit 0 ohne FAIL.

const FACTORY_DEF := "factoryshield"
const RAIDER_DEF := "shieldraid"
const SITE_DEF := "energyfusion"  # baut lange, grosse Grundflaeche

var tally := {"PASS": 0, "FAIL": 0, "UNGEPRUEFT": 0}
var flag := ""
var unknown := {}   # defid ohne Katalogeintrag -> Sichtbarkeit
var foreign := {}   # gemeldete gegnerische Typen
var frames_seen := 0
var com := -1
var start := Vector3.ZERO

# Die Basisklasse deutet das zweite Argument als Bilderordner und wuerde es als Ordner anlegen.
func setup(owner_node: Node, flag_path: String) -> void:
	flag = flag_path
	super.setup(owner_node, "")

func _check(ok: bool, text: String) -> bool:
	if not ok:
		_point("Bedienung", "FAIL", text)
	return ok

func _point(name: String, result: String, detail := "") -> void:
	tally[result] += 1
	print("KOPPLUNG %s %s: %s" % [result, name, detail])

func _verdict(name: String, ok: bool, detail := "") -> bool:
	_point(name, "PASS" if ok else "FAIL", detail)
	return ok

func _wait(condition: Callable, seconds: float) -> bool:
	var end := Time.get_ticks_msec() + int(seconds * 1000)
	while not condition.call():
		if Time.get_ticks_msec() > end:
			return false
		await get_tree().process_frame
	return true

func _sleep(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout

func _of(visibility: Array, defid := "", built := false) -> Array:
	var list: Array = state.units.keys().filter(func(id):
		var u: Dictionary = state.units[id]
		return u["visibility"] in visibility and (defid == "" or u["defid"] == defid) \
			and (not built or not u.has("build")))
	list.sort()
	return list

func _dist(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()

func _note(id: int) -> void:
	var u: Dictionary = state.units.get(id, {})
	if not u.is_empty() and u["visibility"] == "enemy":
		foreign[u["defid"]] = true
	if not u.is_empty() and u["defid"] != "" and not state.catalog.units.is_empty() \
			and not state.catalog.units.has(u["defid"]):
		unknown[u["defid"]] = u["visibility"]

# Letzter Befehl seit before mit diesem Typ, leer wenn keiner.
func _sent_since(before: int, type: String) -> Dictionary:
	for i in range(sent.size() - 1, before - 1, -1):
		if sent[i]["type"] == type:
			return sent[i]
	return {}

func _answered(command: Dictionary) -> bool:
	if command.is_empty():
		return false
	var count := rejected.size()
	await _wait(func(): return accepted.has(command["id"]) or rejected.size() > count, 10.0)
	return accepted.has(command["id"])

func _select_click(id: int) -> bool:
	if not state.units.has(id):
		return false
	state.select([])
	await _look(state.position_of(id), 700.0)
	await _sleep(0.4)
	if not state.units.has(id):
		return false
	await _click(_screen(id))
	return state.selected == [id]

func _run() -> void:
	state.unit_added.connect(_note)
	state.unit_changed.connect(_note)
	state.frame_changed.connect(func(_f): frames_seen += 1)
	if not _verdict("verbindung", await _wait(func(): return main.link.is_open(), 240.0), "Bridge am Client"):
		return _done()
	if not _verdict("spiel_laeuft", await _wait(func(): return state.phase == "running" and state.map_name != "", 150.0),
			"phase=%s Karte=%s %s Zuschauer=%s" % [state.phase, state.map_name, state.map_size, state.spectator]):
		return _done()
	_verdict("karte", state.map_name == "Red Comet" and state.map_size == Vector2(6144, 4096), str(state.map_size))
	await _wait(func(): return not state.catalog.units.is_empty() and not state.catalog.spots.is_empty(), 30.0)
	var types: Dictionary = state.catalog.units
	_verdict("katalog", types.has(FACTORY_DEF) and types.has("staticmex") and not state.catalog.menu.is_empty(),
		"%d Typen, %d Waffen, %d Menueplaetze" % [types.size(), state.catalog.weapons.size(), state.catalog.menu.size()])
	_verdict("mex_spots", not state.catalog.spots.is_empty(), "%d Punkte" % state.catalog.spots.size())
	var commanders := func(): return _of(["own"]).filter(func(id): return state.units[id]["defid"].begins_with("dyn"))
	if not _verdict("commander", await _wait(func(): return state.frame > 60 and not commanders.call().is_empty(), 90.0),
			str(_of(["own"]).map(func(id): return state.units[id]["defid"]))):
		return _done()
	com = commanders.call()[0]
	start = state.position_of(com)
	var def: String = state.units[com]["defid"]
	await _frames(5)
	_verdict("commander_darstellung", view.views.has(com), "defid=%s im Katalog=%s" % [def, types.has(def)])
	var before_frames := frames_seen
	var first: int = state.frame
	await _sleep(5.0)
	var rate := (frames_seen - before_frames) / 5.0
	_verdict("snapshots", rate >= 3.0 and state.frame > first and state.snapshot_at > 0,
		"%.1f Frame-Meldungen/s, %.1f Spielframes/s, Abstand %.3f s" % [rate, (state.frame - first) / 5.0,
		state.snapshot_interval])
	var eco: Dictionary = state.economy.duplicate(true)
	var bar: Control = main.host.widget("economy").panel
	_verdict("ressourcen_anzeige", eco.has("metal") and eco.has("energy") and bar.visible, str(eco))
	await _move()
	await _ground_attack()
	await _resume()
	var factory := await _build(FACTORY_DEF, "factory", _ring(start + Vector3(0, 0, 160 if start.z < 2048 else -160)))
	await _mex()
	await _build("energysolar", "economy", _ring(start + Vector3(-220, 0, 0)))
	var later: Dictionary = state.economy.duplicate(true)
	_verdict("ressourcen_aendern", not later.is_empty() and later != eco,
		"vorher %s nachher %s" % [eco, later])
	if factory >= 0:
		await _production(factory)
	else:
		_point("fabrik", "UNGEPRUEFT", "keine Fabrik")
	await _attack()
	await _game_end()
	_done()

func _done() -> void:
	var without: Array = state.units.keys().filter(func(id): return not view.views.has(id))
	_verdict("darstellung_aller_einheiten", without.is_empty(), "ohne Ansicht: %s" % [without])
	print("KOPPLUNG INFO unbekannte defid: %s" % [unknown])
	print("KOPPLUNG INFO Gegnertypen in Sicht: %s" % [foreign.keys()])
	print("KOPPLUNG INFO Ablehnungen: %s, Befehle: %d, angenommen: %d" % [rejected, sent.size(), accepted.size()])
	print("KOPPLUNG INFO Effekte: %s" % [view.effects.spawned])
	print("KOPPLUNG ERGEBNIS %s" % [tally])
	get_tree().quit(1 if tally["FAIL"] > 0 else 0)

func _move() -> void:
	if not _verdict("auswahl_klick", await _select_click(com), str(state.selected)):
		state.select([com])
		await _frames()
	var side := 1.0 if start.x < state.map_size.x / 2 else -1.0
	var goal := start + Vector3(300 * side, 0, 0)
	await _look(goal, 900.0)
	var before := sent.size()
	await _click(_screen_of(goal), MOUSE_BUTTON_RIGHT)
	var command := _sent_since(before, "move")
	var ok := await _answered(command)
	var arrived := await _wait(func(): return _near(com, goal, 90.0), 40.0)
	_verdict("bewegen", ok and arrived, "angenommen=%s Abstand=%.0f" % [ok, _dist(state.position_of(com), goal)])
	before = sent.size()
	await _key(KEY_S)
	_verdict("halt", await _answered(_sent_since(before, "stop")), "Taste S")

func _ground_attack() -> void:
	if panel.tiles.is_empty():
		state.select([com])
		await _frames(5)
	var point: Vector3 = state.position_of(com) + Vector3(130, 0, -60)
	await _look(point, 800.0)
	var muzzle: int = view.effects.spawned["muzzle"]
	var impact: int = view.effects.spawned["impact"]
	await _tile(panel.tiles, "attack")
	var before := sent.size()
	await _click(_screen_of(point))
	var ok := await _answered(_sent_since(before, "attack"))
	await _wait(func(): return view.effects.spawned["muzzle"] > muzzle and view.effects.spawned["impact"] > impact, 25.0)
	_verdict("angriff_boden", ok, "angenommen=%s" % ok)
	_verdict("effekt_muendung", view.effects.spawned["muzzle"] > muzzle, str(view.effects.spawned))
	if view.effects.spawned["impact"] > impact:
		_point("effekt_einschlag", "PASS", str(view.effects.spawned))
	else:
		_point("effekt_einschlag", "UNGEPRUEFT", "kein Einschlag gemeldet (Waffe ohne Einschlageffekt moeglich)")
	await _key(KEY_S)

func _ring(center: Vector3) -> Array:
	var out := [center]
	for r in [80.0, 160.0, 240.0, 320.0]:
		for k in 8:
			out.append(center + Vector3(r * cos(k * PI / 4), 0, r * sin(k * PI / 4)))
	return out

# Baut ueber Baumenue und Klick; liefert die fertige Einheit oder -1.
func _build(def: String, tab: String, spots: Array) -> int:
	var name := "bauen_" + def
	if not state.units.has(com):
		_point(name, "UNGEPRUEFT", "Commander fehlt")
		return -1
	state.select([com])
	await _frames(5)
	if not menu.tab_tiles.has(tab):
		_point(name, "FAIL", "Reiter %s fehlt: %s" % [tab, menu.tab_tiles.keys()])
		return -1
	var old := _of(["own"], def)
	var command := {}
	var tries := 0
	for spot in spots:
		if spot.x < 64 or spot.z < 64 or spot.x > state.map_size.x - 64 or spot.z > state.map_size.y - 64:
			continue
		if not controls.placement.active() and not await _pick(tab, def):
			break
		await _look(spot, 900.0)
		_motion(_screen_of(spot))
		await _frames()
		if not controls.placement.valid:
			continue
		var before := sent.size()
		await _click(_screen_of(spot))
		command = _sent_since(before, "build")
		tries += 1
		if await _answered(command) or tries >= 8:
			break
	controls.cancel_mode()
	tabs.show_tab("")  # sonst gehen die Rastertasten den Befehlstasten vor
	if command.is_empty() or not accepted.has(command["id"]):
		_point(name, "FAIL", "kein Bauauftrag angenommen (%d Versuche, %s)" % [tries, rejected])
		return -1
	var fresh := func(): return _of(["own"], def).filter(func(id): return not id in old)
	var seen := await _wait(func(): return not fresh.call().is_empty(), 60.0)
	var done := seen and await _wait(func(): return not fresh.call().is_empty() \
		and not state.units[fresh.call()[0]].has("build"), 150.0)
	_verdict(name, done, "angenommen nach %d Versuch(en), Baustelle=%s fertig=%s offene Ziele=%s" % [tries, seen, done,
		state.orders.get(com, []).size()])
	return fresh.call()[0] if done else -1

# Reiter oeffnen (nach jeder Platzierung zeigt das Menue wieder die Befehle) und den Bauknopf klicken.
func _pick(tab: String, def: String) -> bool:
	if tabs.tab != tab and menu.tab_tiles.has(tab):
		await _tile(menu.tab_tiles, tab)
		await _frames(5)
	if not menu.build_tiles.has(def):
		return false
	await _tile(menu.build_tiles, def)
	return true

# Abgebrochene Baustelle (Nutzertest 26.11.): Rechtsklick und Reparieren-Befehl muessen den Bau fortsetzen,
# wo immer der Klick die Grundflaeche trifft, auch an der Kante zum Bauer.
func _resume() -> void:
	var away := Vector3(0, 0, -300 if start.z < 2048 else 300)
	state.select([com])
	await _frames(5)
	var old := _of(["own"], SITE_DEF)
	var fresh := func(): return _of(["own"], SITE_DEF).filter(func(id): return not id in old)
	for spot in _ring(start + away):
		if not controls.placement.active() and not await _pick("economy", SITE_DEF):
			break
		await _look(spot, 900.0)
		_motion(_screen_of(spot))
		await _frames()
		if not controls.placement.valid:
			continue
		var before := sent.size()
		await _click(_screen_of(spot))
		if await _answered(_sent_since(before, "build")):
			break
	controls.cancel_mode()
	tabs.show_tab("")
	var growing := await _wait(func(): return not fresh.call().is_empty() \
		and state.units[fresh.call()[0]].get("build", 0.0) >= 0.03, 90.0)
	if not _verdict("baustelle_begonnen", growing, "%s %s" % [fresh.call(), rejected]):
		return
	var site: int = fresh.call()[0]
	await _halt(site)
	var half: Vector2 = state.catalog.info(SITE_DEF)["footprint"] * 0.5
	var center: Vector3 = state.position_of(site)
	var toward: Vector3 = state.position_of(com) - center
	var edge := Vector3(clampf(toward.x, -half.x * 0.85, half.x * 0.85), 0,
		clampf(toward.z, -half.y * 0.85, half.y * 0.85))
	var points := {"mitte": Vector3.ZERO, "kante_zum_bauer": edge,
		"ecke_1": Vector3(-half.x, 0, -half.y), "ecke_2": Vector3(half.x, 0, -half.y),
		"ecke_3": Vector3(half.x, 0, half.y), "ecke_4": Vector3(-half.x, 0, half.y)}
	for key in points:
		if key.begins_with("ecke"):
			points[key] *= 0.85
	print("KOPPLUNG INFO Baustelle %d bei %s, Grundflaeche %s, Bauer bei %s" % [site, center, half * 2,
		state.position_of(com)])
	for mode in ["rechtsklick", "reparieren"]:
		for key in points:
			state.select([com])
			await _frames(3)
			await _look(center, 900.0)
			if mode == "reparieren":
				await _tile(panel.tiles, "repair")
			var before := sent.size()
			var at := _screen_of(center + points[key])
			await _click(at, MOUSE_BUTTON_RIGHT if mode == "rechtsklick" else MOUSE_BUTTON_LEFT)
			var made: Array = sent.slice(before)
			var good: bool = made.size() == 1 and made[0]["type"] == "repair" and made[0].get("target_unit") == site
			_verdict("baustelle_%s_%s" % [mode, key], good, "gesendet=%s getroffen=%d" % [
				made.map(func(m): return [m["type"], m.get("target_unit")]), view.pick(at)])
			controls.cancel_mode()
			if good and key == "mitte":
				var ok := await _answered(made[0])
				var from: float = state.units.get(site, {}).get("build", 1.0)
				var grew := await _wait(func(): return state.units.get(site, {}).get("build", 1.0) >= from + 0.03, 40.0)
				_verdict("baustelle_%s_baut_weiter" % mode, ok and grew,
					"angenommen=%s %.3f -> %.3f" % [ok, from, state.units.get(site, {}).get("build", 1.0)])
			await _halt(site)

# Bauer anhalten; der Baufortschritt steht danach.
func _halt(site: int) -> void:
	state.select([com])
	await _frames(3)
	var before := sent.size()
	await _key(KEY_S)
	_check(await _answered(_sent_since(before, "stop")), "Baustelle %d: Halt sendet angenommenes stop (Taste S)" % site)
	await _sleep(1.0)
	var from: float = state.units.get(site, {}).get("build", 1.0)
	await _sleep(1.5)
	_check(state.units.get(site, {}).get("build", 1.0) <= from, "Baustelle %d steht nach Halt" % site)

func _mex() -> void:
	var list: Array = state.catalog.spots.duplicate()
	var here: Vector3 = state.position_of(com) if state.units.has(com) else start
	list.sort_custom(func(a, b): return _dist(Vector3(a.x, 0, a.z), here) < _dist(Vector3(b.x, 0, b.z), here))
	# Klick 20 Elmos neben dem Punkt: der Client soll einrasten.
	await _build("staticmex", "economy", list.slice(0, 4).map(func(s): return Vector3(s.x + 20, s.y, s.z + 12)))

func _production(factory: int) -> void:
	if not _verdict("fabrik_auswahl", await _select_click(factory), str(state.selected)):
		state.select([factory])
	await _frames(5)
	if not menu.build_tiles.has(RAIDER_DEF):
		_point("fabrik", "FAIL", "Kachel fehlt: %s" % [menu.build_tiles.keys()])
		return
	var before := sent.size()
	await _tile(menu.build_tiles, RAIDER_DEF, MOUSE_BUTTON_LEFT, {"shift": true})
	var ok := await _answered(_sent_since(before, "factory"))
	var shown := await _wait(func(): return menu.build_tiles.has(RAIDER_DEF) \
		and menu.build_tiles[RAIDER_DEF].count >= 4, 10.0)
	_verdict("fabrik_warteschlange", ok and shown, "angenommen=%s queue=%s" % [ok, state.units[factory].get("queue")])
	before = sent.size()
	await _tile(menu.build_tiles, RAIDER_DEF, MOUSE_BUTTON_RIGHT)
	_verdict("fabrik_entfernen", await _answered(_sent_since(before, "factory")), "Rechtsklick")
	# Alt wie ZK: hinter den laufenden Bau, nicht davor und nicht ans Ende; die Engine meldet die Schlange.
	var defs := func(): return state.units[factory].get("queue", []).map(func(e): return e["def"])
	before = sent.size()
	await _tile(menu.build_tiles, "shieldcon", MOUSE_BUTTON_LEFT, {"alt": true})
	ok = await _answered(_sent_since(before, "factory"))
	var behind := await _wait(func(): return defs.call() == [RAIDER_DEF, "shieldcon", RAIDER_DEF], 8.0)
	_verdict("fabrik_alt_dahinter", ok and behind, "angenommen=%s queue=%s" % [ok, state.units[factory].get("queue")])
	await _tile(menu.build_tiles, "shieldcon", MOUSE_BUTTON_RIGHT)
	await _wait(func(): return defs.call() == [RAIDER_DEF], 8.0)
	var rally: Vector3 = state.position_of(factory) + Vector3(0, 0, 260 if start.z < 2048 else -260)
	await _look(state.position_of(factory), 900.0)
	before = sent.size()
	await _click(_screen_of(rally), MOUSE_BUTTON_RIGHT)
	_verdict("fabrik_sammelpunkt", await _answered(_sent_since(before, "move")), "")
	_verdict("fabrik_fortschritt", await _wait(func(): return state.units.has(factory) \
		and state.units[factory].get("producing", {}).get("build", 0.0) > 0.0, 20.0),
		str(state.units.get(factory, {}).get("producing")))
	_verdict("fabrik_produziert", await _wait(func(): return _of(["own"], RAIDER_DEF, true).size() >= 3, 150.0),
		"fertige %s: %d" % [RAIDER_DEF, _of(["own"], RAIDER_DEF, true).size()])

func _attack() -> void:
	var army := _of(["own"], RAIDER_DEF, true)
	if army.is_empty():
		_point("angriff_einheit", "UNGEPRUEFT", "keine eigene Kampfeinheit")
		return
	state.select(army)
	await _frames(5)
	var enemy_start := Vector3(state.map_size.x - start.x, start.y, state.map_size.y - start.z)
	await _look(enemy_start, 1200.0)
	await _tile(panel.tiles, "fight")
	var before := sent.size()
	await _click(_screen_of(enemy_start))
	_verdict("kampfmarsch", await _answered(_sent_since(before, "fight")), "%d Einheiten" % army.size())
	var foes := func(): return _of(["enemy", "radar"])
	if not await _wait(func(): return not foes.call().is_empty(), 150.0):
		_point("angriff_einheit", "UNGEPRUEFT", "kein Gegner gesehen")
		return
	var muzzle: int = view.effects.spawned["muzzle"]
	var destroyed: int = view.effects.spawned["destroyed"]
	var attack := {}
	var target := -1
	for attempt in 5:
		army = army.filter(func(id): return state.units.has(id))
		if army.is_empty() or not await _wait(func(): return not foes.call().is_empty(), 20.0):
			break
		var seen: Array = _of(["enemy"])
		target = seen[0] if not seen.is_empty() else foes.call()[0]
		state.select(army)
		await _look(state.position_of(target), 700.0)
		if not state.units.has(target):
			continue
		before = sent.size()
		await _click(_screen(target), MOUSE_BUTTON_RIGHT)
		attack = _sent_since(before, "attack")
		if await _answered(attack):
			break
	var ok: bool = not attack.is_empty() and accepted.has(attack["id"])
	_verdict("angriff_einheit", ok, "Ziel %d %s" % [target, state.units.get(target, {}).get("defid", "weg")])
	await _wait(func(): return view.effects.spawned["destroyed"] > destroyed, 60.0)
	_verdict("gefecht_effekte", view.effects.spawned["muzzle"] > muzzle, str(view.effects.spawned))
	if view.effects.spawned["destroyed"] > destroyed:
		_point("zerstoerung_effekt", "PASS", str(view.effects.spawned))
	else:
		_point("zerstoerung_effekt", "UNGEPRUEFT", "keine Zerstoerung in Sicht")

func _game_end() -> void:
	if flag != "":
		var file := FileAccess.open(flag, FileAccess.WRITE)
		if file == null:
			_point("spielende", "FAIL", "Flaggendatei nicht schreibbar")
			return
		file.close()
	if not _verdict("spielende", await _wait(func(): return state.phase == "over", 60.0), "ausgeloest durch Selbstzerstoerung"):
		return
	await _frames(10)
	var ending: Control = main.host.widget("game_end").panel
	_verdict("spielende_anzeige", ending.visible and not panel.visible and not menu.visible,
		"result=%s Titel=%s" % [state.result, ending.title])
	var before := sent.size()
	await _click(Vector2(700, 200), MOUSE_BUTTON_RIGHT)
	await _key(KEY_S)
	_verdict("nach_spielende_keine_befehle", sent.size() == before, "")
	await _sleep(3.0)
