extends RefCounted
# Erzeugt command- und select-Nachrichten (Vertrag v4) aus der Auswahl und merkt offene Ziele im Zustand.
# Jede Befehlsfunktion liefert die Befehls-id, leer wenn nichts gesendet wurde. Jede Auswahlaenderung
# geht als select an die Bridge (ADR 0011 W12), immer vor spaeteren Befehlen.

const WorldState := preload("res://state/world_state.gd")
const MAX_UNITS := 256
# Ratengrenzen der Bridge (zkg_bridge.lua): je Update hoechstens 32 Zeilen aus 8192 Byte Empfangspuffer.
const BURST_LINES := 32
const BURST_BYTES := 8000
const BURST_MS := 50
# Right click orders of Zero-K gadgets: context type -> action name of the command.
const GADGET_ACTIONS := {"beacon": "beaconqueue", "rearm": "rearm"}
const BEACONS := ["tele_beacon"]
const AIRPADS := ["staticrearm", "factoryplane", "shipcarrier"]  # LuaRules/Configs/airpad_defs.lua
# Befehlsart -> Aktionsname im Befehlskatalog (fuer Flaechenbefehle und vorn Einreihen ueber cmd).
const ACTIONS := {"move": "rawmove", "fight": "fight", "patrol": "patrol", "attack": "attack", "repair": "repair"}
const RANK_ACTION := "formation_rank"  # ZK "Custom Formations": 0 (vorn zuletzt) bis 3 (auf der Linie)
const DEFAULT_RANK := 2
const CMD_WANTED_SPEED := 38825  # ZK "Wanted Speed": caps the speed (group speed of a formation)
const CMD_UNLOAD_UNIT := 81      # engine: one unload per unit, offered through "unloadunits"
const MEX_REACH := 60.0  # Rechtsklick: groesster Abstand zum Metallpunkt (ZK)
const DOUBLE_MS := 200  # engine default of DoubleClickTime, for a bridge that reports none
const DOUBLE_SQ := 50.0  # ZK "toleranceDistSq"

var ground_builds := {}  # widget id -> Callable, see api_intents.ground_build
var state: WorldState
var send: Callable  # (Dictionary) -> bool, von aussen gesetzt (Verbindung)
var seq := 0
var outbox: Array = []  # [Nachricht] wartet auf das naechste Zeitfenster; Reihenfolge = seq
var burst_at := -BURST_MS
var burst_lines := 0
var burst_bytes := 0
var ranks := {}  # Einheit -> Formationsrang, wie ihn dieser Client zuletzt gesetzt hat
var paced := {}  # units this client has capped to a group speed
var _clicked := Vector3.INF  # point of the last movement order, for the double click
var _clicked_at := 0
var setting := Callable()  # (key) -> setting of input/controls.gd; unset: the ZK defaults
var shift_pressed := false  # a Shift key press no command has reported yet (ZK "Guard Remove" KeyPress)

func _init(world: WorldState) -> void:
	state = world
	state.selection_changed.connect(_mirror_selection)

# Auswahl an die Bridge; eine noch wartende aeltere Auswahl am Ende der Schlange wird ersetzt.
func _mirror_selection() -> void:
	if not send.is_valid() or state.spectator:
		return
	var msg := {"protocol_version": WorldState.PROTOCOL_VERSION, "msg": "select", "units": _mirrored()}
	if not outbox.is_empty() and outbox.back()["msg"] == "select":
		outbox[outbox.size() - 1] = msg
	else:
		outbox.append(msg)
	pump()

# Hoechstens MAX_UNITS Einheiten der Auswahl, in ihrer Reihenfolge: zuerst eine je Typ, damit command_descs
# die Befehle aller gewaehlten Typen nennt, dann der Reihe nach.
func _mirrored() -> Array:
	if state.selected.size() <= MAX_UNITS:
		return state.selected.duplicate()
	var chosen := {}
	var types := {}
	for id in state.selected:
		var def := _def(id)
		if chosen.size() < MAX_UNITS and not types.has(def):
			types[def] = true
			chosen[id] = true
	for id in state.selected:
		if chosen.size() >= MAX_UNITS:
			break
		chosen[id] = true
	return state.selected.filter(func(id): return chosen.has(id))

func _def(id: int) -> String:
	return str(state.units.get(id, {}).get("defid", ""))

# Spiel anhalten oder weiterlaufen lassen, ohne Befehls-id; false: nichts gesendet.
func pause(on: bool) -> bool:
	return _direct(state.pause_message(on))

# Startposition vor Spielbeginn an der Kartenstelle (x, z); false: nichts gesendet.
func start_at(at: Vector2) -> bool:
	return _direct(state.startpos_message(at))

# Chat line to "all" or "allies"; false: nothing sent.
func say(channel: String, text: String) -> bool:
	return _direct(state.chat_message(channel, text))

# Give units, metal or energy to an ally or change the squad (state.share_message).
func share(action: String, team: int, player: int, amount := 0, ids := []) -> bool:
	return _direct(state.share_message(action, team, player, amount, ids))

func _direct(msg: Dictionary) -> bool:
	return not msg.is_empty() and send.is_valid() and send.call(msg)

# Kontrollgruppe der Engine setzen (number 0..9, add: dazu) oder die Einheiten aus ihren Gruppen nehmen (-1).
# Mehr als MAX_UNITS Einheiten gehen in mehreren Nachrichten; ab der zweiten wird angehaengt.
func group(ids: Array, number: int, add := false) -> void:
	var replace := number >= 0 and not add
	if state.spectator or ids.is_empty() and not replace:
		return
	var list := ids.duplicate()
	for from in range(0, maxi(list.size(), 1), MAX_UNITS):
		outbox.append({"protocol_version": WorldState.PROTOCOL_VERSION, "msg": "group",
			"units": list.slice(from, from + MAX_UNITS), "group": number, "add": add or from > 0})
	state.set_group(list, number, add)
	pump()

# Neue oder verlorene Verbindung.
func reset() -> void:
	_clicked = Vector3.INF
	seq = 0
	ranks.clear()
	paced.clear()
	shift_pressed = false
	outbox.clear()
	burst_at = -BURST_MS
	burst_lines = 0
	burst_bytes = 0

# Wartende Befehle senden, soweit das Zeitfenster reicht (je Bild von main.gd aufgerufen).
func pump(now := Time.get_ticks_msec()) -> void:
	while not outbox.is_empty():
		var msg: Dictionary = outbox[0]
		if msg["msg"] in ["select", "group"]:
			if not _take(msg, now):
				return
			outbox.pop_front()
			send.call(msg)  # ohne Verbindung hinfaellig: die neue beginnt mit leerer Auswahl
			_sent()
			continue
		if not state.can_command():
			outbox.pop_front()
			state.fail_command(msg["id"])
			continue
		if not _take(msg, now):
			return
		outbox.pop_front()
		if not send.call(msg):
			state.fail_command(msg["id"])
		_sent()

# Das Zeitfenster zaehlt ab der letzten wirklich gesendeten Zeile, nicht ab Beginn des pump: unter Last liegt
# das Senden spaeter, und zwei Fenster rueckten sonst naeher als BURST_MS zusammen.
func _sent() -> void:
	burst_at = maxi(burst_at, Time.get_ticks_msec())

# Platz im laufenden Zeitfenster belegen.
func _take(msg: Dictionary, now: int) -> bool:
	if now - burst_at >= BURST_MS:
		burst_at = now
		burst_lines = 0
		burst_bytes = 0
	var size := JSON.stringify(msg).to_utf8_buffer().size() + 1
	if burst_lines >= BURST_LINES or (burst_lines > 0 and burst_bytes + size > BURST_BYTES):
		return false
	burst_lines += 1
	burst_bytes += size
	return true

# Ausgewaehlte eigene Einheiten, deren Typ den Befehl annimmt.
func able(type: String) -> Array:
	return state.selected.filter(func(id): return type in state.catalog.orders_of(state.units[id]["defid"]))

# Ausgewaehlte Einheiten, die def bauen koennen (factory: Fabriken, sonst mobile Bauer).
func builders(def: String, factory: bool) -> Array:
	return state.selected.filter(func(id):
		var t: Dictionary = state.catalog.info(state.units[id]["defid"])
		return not t.is_empty() and t["factory"] == factory and def in t["build_options"])

# Befehl mit Bodenziel: move, fight, patrol, attack.
# right: aus einem Rechtsklick auf die Karte (ZK-Widgets werten das aus).
func ground(type: String, point: Vector3, queue := false, right := false) -> String:
	return _send(type, able(type), _right({"target": _list(point)}, right), queue, {"target": point})

# Befehl mit Zieleinheit: attack (Gegner), repair (eigene oder verbuendete).
func on_unit(type: String, target: int, queue := false, right := false) -> String:
	if not state.units.has(target):
		return ""
	var units := able(type).filter(func(id): return id != target)
	return _send(type, units, _right({"target_unit": target}, right), queue,
		{"target": state.position_of(target), "target_unit": target})

func stop() -> String:
	return _send("stop", able("stop"), {}, false, {})

# extra: optional fields "height" (terraform to this height first) and "start_only" (PROTOCOL.md).
func build(def: String, point: Vector3, facing: int, queue := false, extra := {}) -> String:
	return _send("build", builders(def, false),
		{"def": def, "target": _list(point), "facing": facing}.merged(extra), queue,
		{"target": point, "def": def, "facing": facing})

# Fabrikauftrag. behind (Alt wie ZK): hinter den laufenden Bau; die Bridge entscheidet nach dem
# Dauerauftrag. Entfernen geht Alt vor (ZK).
func factory(def: String, count: int, remove := false, behind := false) -> String:
	var extra := {"def": def, "count": clampi(count, 1, 100)}
	if remove:
		extra["remove"] = true
	elif behind:
		extra["behind"] = true
	return _send("factory", builders(def, true), extra, false, {})

# Selected units that take a line order: a common order (move, fight, patrol, attack) or a map target
# command of the catalog (action name, e.g. "jump" or "manualfire").
func line_units(type: String) -> Array:
	if ACTIONS.has(type):
		return able(type)
	var entry := state.catalog.command(type)
	if entry.is_empty() or entry["disabled"]:
		return []
	return _takers(state.selected, entry["units"])

# One command per unit from a dragged line: pairs [[id, target], ...]. Further targets of a unit are
# appended. meta (insert at the front): the first target goes as cmd with meta; with several units without
# queue (ZK inserts at position 0 per unit). Returns the number of commands.
func formation(type: String, pairs: Array, queue := false, right := false, meta := false) -> int:
	var able_now := {}
	for id in line_units(type):
		able_now[id] = true
	var path := pairs.size() > 1 and pairs.all(func(pair): return pair[0] == pairs[0][0])
	var seen := {}
	var count := 0
	# ZK gives line orders per unit, past CommandNotify: they do not report the Shift press.
	var pressed := shift_pressed
	shift_pressed = false
	for pair in pairs:
		var id: int = pair[0]
		if not able_now.has(id):
			continue
		var front_now: bool = meta and not seen.has(id)
		var sent := _line_order(type, [id], pair[1],
			queue and path if front_now else queue or seen.has(id), front_now, right)
		if sent != "":
			seen[id] = true
			count += 1
		elif front_now:
			continue  # without the first target no further ones
	shift_pressed = pressed
	return count

# Movement click or first waypoint of a path. With Ctrl it goes as cmd "rawmove" with ctrl, which ZK "Raw Move
# Issue" turns into one target per unit that keeps the formation; units without that command move as without
# Ctrl. meta: insert at the front.
func move(point: Vector3, queue := false, meta := false, right := false, ctrl := false) -> String:
	if _second_click(point) and _setting("double_click_fight", false) and not able("fight").is_empty():
		return front("fight", point, queue, right) if meta else ground("fight", point, queue, right)
	var entry := state.catalog.command(ACTIONS["move"])
	if not ctrl or entry.is_empty() or entry["disabled"]:
		return front("move", point, queue, right) if meta else ground("move", point, queue, right)
	var keeping := _takers(state.selected if meta else able("move"), entry["units"])
	var extra := {"cmd": entry["id"], "params": _list(point), "ctrl": true}
	if meta:
		extra["meta"] = true
	var pressed := shift_pressed
	var id := _send("cmd", keeping, _right(extra, right), queue, {} if meta else {"formation": point})
	var rest := able("move").filter(func(unit): return not unit in keeping)
	if meta or rest.is_empty():
		return id
	# In ZK one CommandNotify covers the whole selection, so "Guard Remove" acts on these units too.
	shift_pressed = pressed
	var other := _send("move", rest, _right({"target": _list(point)}, right), queue, {"target": point})
	return other if id == "" else id

# ZK "Double-Click Attack-Move" (cmd_doubleclick_attackmove.lua): a movement order within the engine's double click
# time and less than DOUBLE_SQ (squared elmos) from the last one. Every movement order counts as the last one,
# whatever the setting.
func _second_click(point: Vector3, now := Time.get_ticks_msec()) -> bool:
	var limit: int = state.double_click_ms if state.double_click_ms >= 0 else DOUBLE_MS
	var second := now - _clicked_at <= limit \
		and Vector2(point.x - _clicked.x, point.z - _clicked.z).length_squared() < DOUBLE_SQ
	_clicked = point
	_clicked_at = now
	return second

func _setting(key: String, fallback: Variant) -> Variant:
	return setting.call(key) if setting.is_valid() else fallback

# The same point for all selected units that take the order (path mode, ZK "Alt path").
func waypoint(type: String, point: Vector3, queue := false, meta := false, right := false) -> bool:
	return _line_order(type, line_units(type), point, queue, meta, right) != ""

func _line_order(type: String, units: Array, point: Vector3, queue: bool, meta: bool, right: bool) -> String:
	if ACTIONS.has(type):
		if meta:
			return _front(type, units, point, queue, right)
		return _send(type, units, _right({"target": _list(point)}, right), queue, {"target": point})
	var entry := state.catalog.command(type)
	if entry.is_empty():
		return ""
	# ZK turns "unload units" into single unloads when dragged.
	var wire: int = CMD_UNLOAD_UNIT if type == "unloadunits" else entry["id"]
	var extra := {"cmd": wire, "params": _list(point)}
	if meta:
		extra["meta"] = true
	return _send("cmd", units, _right(extra, right), queue, {})

# ZK "SendSetWantedMaxSpeed" after a formation order: with Ctrl the bridge caps all selected units to the
# slowest of them; without Ctrl the cap is cleared, only for units this client capped before. More than
# MAX_UNITS units go in several messages marked "more", which the bridge evaluates together.
func group_speed(on: bool) -> void:
	var units: Array = state.selected.filter(func(id): return on or paced.has(id))
	for from in range(0, units.size(), MAX_UNITS):
		var extra := {"cmd": CMD_WANTED_SPEED, "params": []}
		if on:
			extra["ctrl"] = true
		if from + MAX_UNITS < units.size():
			extra["more"] = true
		_message("cmd", units.slice(from, from + MAX_UNITS), extra, false, {})
	for id in units:
		if on:
			paced[id] = true
		else:
			paced.erase(id)

# Vorn einreihen (Zero-K "CommandInsert", Meta = Leertaste): cmd mit meta; target ist Bodenpunkt oder
# Einheit. Mit queue waehlt das ZK-Widget die Stelle mit dem kleinsten Umweg. Ohne Katalogeintrag wird
# nichts gesendet (nie ersatzweise ein Befehl, der die Warteschlange ersetzt).
func front(type: String, target, queue := false, right := false) -> String:
	return _front(type, state.selected, target, queue, right)

func _front(type: String, units: Array, target, queue: bool, right: bool) -> String:
	var entry := state.catalog.command(ACTIONS.get(type, type))
	if entry.is_empty():
		print("Vorn einreihen: Befehl %s nicht im Katalog, nichts gesendet" % type)
		return ""
	var params: Array = [target] if target is int else _list(target)
	var allowed := units.filter(func(id): return not (target is int and id == target))
	return _cmd(entry["id"], allowed, params, queue, {"meta": true, "right": right})

# Halt mit gehaltener Leertaste/Meta wie ZK: Stop vorn einreihen, die Warteschlange bleibt. Wie front ohne
# Katalogeintrag nichts senden.
func front_stop() -> String:
	var entry := state.catalog.command("stop")
	if entry.is_empty():
		print("Vorn einreihen: Befehl stop nicht im Katalog, nichts gesendet")
		return ""
	return cmd(entry["id"], [], false, {"meta": true})

# Flaechenbefehl (gezogener Kreis): cmd mit [x, y, z, Radius].
func area(type: String, center: Vector3, radius: float, queue := false, options := {}) -> String:
	var entry := state.catalog.command(ACTIONS.get(type, type))
	if entry.is_empty():
		print("Flaechenbefehl: %s nicht im Katalog, nichts gesendet" % type)
		return ""
	return cmd(entry["id"], _list(center) + [snappedf(radius, 0.1)], queue, options)

# Formationsrang einer Einheit. Das Protokoll liefert ihn nicht je Einheit; ohne eigene Eingabe gilt 2.
func rank(unit: int) -> int:
	return ranks.get(unit, DEFAULT_RANK)

# What a widget builds by a right click at the ground point: {"def", "pos"} or empty.
func _widget_site(point: Vector3) -> Dictionary:
	for site in ground_builds.values():
		var found: Dictionary = site.call(Vector2(point.x, point.z)) if site.is_valid() else {}
		# Without a builder of it in the selection the click stays a movement.
		if not found.is_empty() and not builders(found["def"], false).is_empty():
			return found
	return {}

# Befehl eines Rechtsklicks wie Zero-K auf target (-1: Boden bei point): "attack", "reclaim", "guard",
# "repair", "mex" oder "move". Quellen (Zero-K v1.14.10.3, LuaUI/Widgets):
# unit_default_commands.lua:47-73: Zurueckgewinnen wird Fahren, ausser bei unfertigem Ziel; Reparieren wird
# bei fertigen mobilen Bauern und Fabriken Bewachen (guard_cons, guard_facs, :13-34). Unbeschaedigt bewacht
# sie schon die Engine. cmd_mex_placement.lua:1392-1397: Metallextraktor auf freiem Metallpunkt.
# Die Bridge wendet diese DefaultCommand-Regeln nicht an, nur CommandNotify.
# Gadget DefaultCommand (unit_teleporter.lua, unit_bomber_command.lua): on an allied beacon units that can wait
# there queue up ("beacon"), on an allied airpad aircraft that build nothing rearm ("rearm"); both go before guard.
func context_type(target: int, point = null) -> String:
	if state.units.has(target):
		var u: Dictionary = state.units[target]
		if u["visibility"] in ["enemy", "radar"]:
			if not able("attack").is_empty():
				return "attack"
			if u.has("build") and not _offered("reclaim", target).is_empty():
				return "reclaim"
		elif u["visibility"] in ["own", "ally"]:
			if u["defid"] in BEACONS and not _offered("beaconqueue", target).is_empty():
				return "beacon"
			if u["defid"] in AIRPADS and _offered("rearm", target).any(
					func(id): return not state.catalog.info(_def(id)).get("builder", false)):
				return "rearm"
			if _guardable(u) and not _offered("guard", target).is_empty():
				return "guard"
			if (u.has("build") or u.get("hp", 1.0) < 0.999) \
					and not able("repair").filter(func(id): return id != target).is_empty():
				return "repair"
	elif target == -1 and point != null and not _mex_site(point).is_empty():
		return "mex"
	elif target == -1 and point != null and not _widget_site(point).is_empty():
		return "build"
	return "move"

# Rechtsklick wie Zero-K (context_type), sonst fahren. Bewachen und Zurueckgewinnen gehen als cmd.
# ctrl: a movement keeps the formation (move).
func context(target: int, point, queue := false, meta := false, ctrl := false) -> String:
	var type := context_type(target, point)
	if type == "build":
		if meta:
			print("Vorn einreihen: Bauen nicht im Protokoll, nichts gesendet")
			return ""
		var found := _widget_site(point)
		return build(found["def"], found["pos"], 0, queue)
	if type == "mex":
		var site := _mex_site(point)
		if site["frame"] < 0:
			if meta:  # build kennt kein meta; nie ersatzweise die Warteschlange ersetzen
				print("Vorn einreihen: Bauen nicht im Protokoll, nichts gesendet")
				return ""
			return build(site["def"], site["pos"], 0, queue)
		type = "repair"  # unfertiger Extraktor auf dem Punkt: weiterbauen
		target = site["frame"]
	if type != "move":
		var action: String = GADGET_ACTIONS.get(type, type)
		if meta:
			return front(action, target, queue, true)
		if type in ["guard", "reclaim", "beacon", "rearm"]:
			return _cmd(state.catalog.command(action)["id"], state.selected.filter(func(id): return id != target),
				[target], queue, {"right": true})
		return on_unit(type, target, queue, true)
	if point == null and state.units.has(target):
		point = state.units[target]["pos"]
	if point == null:
		return ""
	return move(point, queue, meta, true, ctrl)

# Fertige Fabrik oder fertiger mobiler Bauer (unit_default_commands.lua:38-45, 55-69).
func _guardable(u: Dictionary) -> bool:
	var t: Dictionary = state.catalog.info(u["defid"])
	return not u.has("build") and not t.is_empty() and (t["factory"] or t["mobile"] and t["builder"])

# Gewaehlte Einheiten ausser target, denen der Befehlskatalog den Befehl action anbietet.
func _offered(action: String, target: int) -> Array:
	var entry := state.catalog.command(action)
	if entry.is_empty() or entry["disabled"]:
		return []
	return _takers(state.selected.filter(func(id): return id != target), entry["units"])

# Freier Metallpunkt am Bodenpunkt: {"def", "pos", "frame"}, sonst leer. frame: unfertiger eigener oder
# verbuendeter Extraktor darauf (sonst -1). Alle Gewaehlten muessen Extraktoren bauen koennen
# (api_shared_functions.lua:290-316), der Punkt hoechstens MEX_REACH entfernt sein
# (cmd_mex_placement.lua:1322-1347) und frei oder im Bau der eigenen Allianz (:357-374).
func _mex_site(point: Vector3) -> Dictionary:
	var def := ""
	for id in state.selected:
		var t: Dictionary = state.catalog.info(_def(id))
		if t.is_empty() or t["factory"]:
			return {}
		var extractors: Array = t["build_options"].filter(
			func(option): return state.catalog.info(option).get("extractor", false))
		if extractors.is_empty():
			return {}
		if def == "":
			def = "staticmex" if "staticmex" in extractors else extractors[0]
	if def == "":
		return {}
	var best := Vector4.ZERO
	var distance := INF
	for s in state.catalog.spots:
		var d := Vector2(s.x - point.x, s.z - point.z).length()
		if d < distance:
			best = s
			distance = d
	if distance > MEX_REACH:
		return {}
	var size: Vector2 = state.catalog.info(def)["footprint"]
	var area := Rect2(Vector2(best.x, best.z) - size * 0.5, size)
	var frame := -1
	for id in state.units:
		var u: Dictionary = state.units[id]
		var t: Dictionary = state.catalog.info(u["defid"])
		if u["visibility"] == "radar" or t.is_empty() or t["mobile"]:
			continue
		var other: Vector2 = t["footprint"]
		if area.intersects(Rect2(Vector2(u["pos"].x, u["pos"].z) - other * 0.5, other)):
			if not (t["extractor"] and u["visibility"] in ["own", "ally"] and u.has("build")):
				return {}
			frame = id
	return {"def": def, "pos": Vector3(best.x, best.y, best.z), "frame": frame}

# Befehl aus dem Befehlskatalog (cmd mit ZK-ID) fuer die gewaehlten Einheiten, die ihn anbieten.
# options: "alt", "ctrl", "meta", "right" (bool).
func cmd(command: int, params := [], queue := false, options := {}) -> String:
	return _cmd(command, state.selected, params, queue, options)

func _cmd(command: int, selection: Array, params: Array, queue: bool, options: Dictionary) -> String:
	var entry := state.catalog.command(command)
	if entry.is_empty() or entry["disabled"]:
		return ""
	var units := _takers(selection, entry["units"])
	var extra := {"cmd": command, "params": params}
	for name in ["alt", "ctrl", "meta", "right"]:
		if options.get(name) == true:
			extra[name] = true
	var id := _send("cmd", units, extra, queue, {})
	if id != "" and entry["action"] == RANK_ACTION and params.size() == 1:
		# Wie das ZK-Widget: gilt fuer die ganze Auswahl, Rechtsklick schaltet rueckwaerts.
		for unit in state.selected:
			ranks[unit] = posmod(int(params[0]) + (2 if options.get("right") == true else 0), 4)
	return id

# Einheiten aus selection, die den Befehl bekommen. offering (command_descs) gilt nur fuer die gespiegelten
# Einheiten: Bei groesserer Auswahl zaehlt fuer die uebrigen ihr Typ; ist von ihm keine gespiegelt,
# entscheidet die Bridge (skipped bzw. not_capable).
func _takers(selection: Array, offering: Array) -> Array:
	var offers := {}
	for id in offering:
		offers[id] = true
	if state.selected.size() <= MAX_UNITS:
		return selection.filter(func(id): return offers.has(id))
	var types := {}  # Typ -> bietet eine gespiegelte Einheit den Befehl an?
	for id in state.catalog.covered:
		var def := _def(id)
		types[def] = types.get(def, false) or offers.has(id)
	return selection.filter(func(id):
		return offers.has(id) if state.catalog.covered.has(id) else types.get(_def(id), true))

# Zustandsknopf auf einen absoluten Wert setzen (key: Befehls-ID oder Aktionsname).
func set_state(key, value: int) -> String:
	var entry := state.catalog.command(key)
	if not entry.has("states") or value < 0 or value >= entry["states"].size():
		return ""
	return cmd(entry["id"], [value])

# Mehr als MAX_UNITS Einheiten: mehrere Nachrichten gleichen Inhalts. Liefert die id der ersten.
func _send(type: String, units: Array, extra: Dictionary, queue: bool, order: Dictionary) -> String:
	var first := ""
	# One CommandNotify covers the whole selection in ZK, so all messages of one order report the Shift press
	# (move repeats it for its second message). With ZK "shiftRemovesGuard" switched off the press is not
	# reported, so the bridge's "Guard Remove" never arms.
	var report: bool = shift_pressed and _setting("shift_removes_guard", true)
	var fields := extra.merged({"shift_press": true}) if report else extra
	for from in range(0, units.size(), MAX_UNITS):
		var id := _message(type, units.slice(from, from + MAX_UNITS), fields, queue, order)
		if first == "":
			first = id
	if first != "":
		shift_pressed = false
	return first

func _message(type: String, units: Array, extra: Dictionary, queue: bool, order: Dictionary) -> String:
	if not state.can_command() or not send.is_valid():
		return ""
	seq += 1
	# Zeitanteil haelt die id ueber Neustarts des Clients eindeutig.
	var id := "g%d-%d" % [int(Time.get_unix_time_from_system()), seq]
	var msg := {"protocol_version": WorldState.PROTOCOL_VERSION, "msg": "command", "id": id, "seq": seq,
		"type": type, "units": units}
	msg.merge(extra)
	if queue:
		msg["queue"] = true
	if outbox.is_empty() and _take(msg, Time.get_ticks_msec()):
		var delivered: bool = send.call(msg)
		_sent()
		if not delivered:
			return ""
	else:
		outbox.append(msg)
	print("%s gesendet: id=%s units=%s %s" % [type, id, units, JSON.stringify(extra)])
	# The group speed is set by a widget after an order, not by the player.
	if not (type == "cmd" and extra["cmd"] == CMD_WANTED_SPEED):
		state.order_sent.emit(type in ["build", "factory"] or type == "cmd" and extra["cmd"] < 0)
	if type == "stop":
		state.clear_orders(units)
	elif type == "cmd":
		# Ziele aus dem Befehlskatalog zeigt der Client nicht (Ausnahme Sprung); ein Zustand oder vorn
		# Eingereihtes (meta) laesst offene Ziele stehen.
		var entry := state.catalog.command(extra["cmd"])
		if not queue and not extra.has("meta") and extra["cmd"] != CMD_WANTED_SPEED and not entry.has("states"):
			state.clear_orders(units)
		# Jump targets are kept: a queued jump arc starts at the last one (ZK gui_jumpjets.lua).
		var at: Array = extra["params"]
		if entry.get("action") == "jump" and not extra.has("meta") and at.size() == 3:
			for unit in units:
				state.add_order(unit, {"command": id, "type": "jump", "target": Vector3(at[0], at[1], at[2])}, queue)
		if order.has("formation"):
			_formation_orders(id, units, order["formation"], queue)
	elif type != "factory":
		for unit in units:
			var entry := order.duplicate()
			entry.merge({"command": id, "type": type})
			state.add_order(unit, entry, queue)
	return id

# Open targets of a Ctrl movement click: every unit keeps its offset from the middle of the units of the message
# (ZK cmd_raw_move_issue.lua).
func _formation_orders(id: String, units: Array, point: Vector3, queue: bool) -> void:
	var middle := Vector3.ZERO
	for unit in units:
		middle += state.position_of(unit) / units.size()
	for unit in units:
		var offset := state.position_of(unit) - middle
		state.add_order(unit, {"command": id, "type": "move",
			"target": point + Vector3(offset.x, 0, offset.z)}, queue)

static func _right(extra: Dictionary, right: bool) -> Dictionary:
	if right:
		extra["right"] = true
	return extra

static func _list(p: Vector3) -> Array:
	return [snappedf(p.x, 0.1), snappedf(p.y, 0.1), snappedf(p.z, 0.1)]
