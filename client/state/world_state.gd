extends RefCounted
# Zustandsmodell ohne Szenenknoten: deutet alle Nachrichten der Bridge (Vertrag v8), haelt Spiel, Katalog,
# Einheiten, Auswahl und offene Ziele. Befehle erzeugt commands.gd. Positionen in Protokollkoordinaten.

signal map_changed
signal frame_changed(frame: int)
signal catalog_changed
signal spots_changed
signal game_changed
signal economy_changed
signal unit_added(id: int)
signal unit_changed(id: int)
signal unit_removed(id: int)
signal unit_destroyed(position: Vector3)
signal units_damaged(hits: Array)  # own units: {"unit", "def", "pos": Vector3, "damage", opt. "hp"}
signal order_sent(build: bool)  # a command of this player went out; build: a construction or factory order
signal unit_killed(id: int)  # reported destroyed, also if no longer listed
signal events_received(events: Array)  # {"k": "muzzle"|"impact", "pos": Vector3, "weapon": String}
signal selection_changed
signal commands_changed  # neuer Befehlskatalog in catalog.commands
signal commanders_changed  # Commanderwahl in commanders
signal startbox_changed    # Wahl der Startposition in start_box
signal orders_changed(unit: int)
signal command_answered(command: String, accepted: bool, code: String)  # command "-": ohne Bezug
signal players_changed  # new player list (players.gd), or emptied
signal chat_changed  # new line in chat, or emptied
signal points_received(points: Array)  # map points of allies: {"pos": Vector3, "color": Color, "label": String}
signal unit_morphed(old_name: String, new_name: String)  # own unit, snapshot.morphs

const Catalog := preload("res://state/catalog.gd")
const Reach := preload("res://state/reach.gd")
const Sight := preload("res://state/sight.gd")
const Features := preload("res://state/features.gd")
const Commanders := preload("res://state/commanders.gd")
const StartBox := preload("res://state/start_box.gd")
const StartPhase := preload("res://state/start_phase.gd")
const MapPoints := preload("res://state/map_points.gd")
const ModOptions := preload("res://state/mod_options.gd")
const AllyStarts := preload("res://state/ally_starts.gd")
const Havens := preload("res://state/havens.gd")
const WidgetOrders := preload("res://state/widget_orders.gd")
const PROTOCOL_VERSION := 8
const Players := preload("res://state/players.gd")
const Marks := preload("res://state/world_marks.gd")
const SHARE_MAX := 10000000  # metal or energy of one gift (bridge Share.MAX_AMOUNT)
const SHARE_UNITS := 256     # units of one gift (bridge MAX_UNITS)
const CHAT_KINDS := ["all", "allies", "spectators", "private", "host", "game", "console"]
const CHAT_CHANNELS := ["all", "allies"]
const CHAT_HISTORY := 60
const CHAT_TEXT := 256  # characters of one received line
const CHAT_INPUT := 127  # bytes of one sent line (UTF-8), the engine cuts there
const CHAT_JOINER_BYTES := 3  # U+200B of the bridge inside "//" (bridge Chat.JOIN)
const ARRIVED := 40.0
# A jump order of a unit that reports its queued jump targets (unit field jumps) ends with the engine's command:
# JUMP_MATCH is the horizontal tolerance between both targets, JUMP_QUEUED the game frames after the accepted
# command after which a target the engine never queued counts as refused.
const JUMP_MATCH := 8.0
const JUMP_QUEUED := 90
const STALL_TIME := 4.0
const BUILD_TIMEOUT := 20.0  # Spielregeln koennen einen Bauauftrag nach accepted still verwerfen
const SITE := 8.0            # Elmos: Einheit steht auf dem Bauplatz
const MAX_EVENTS := 256
const MAX_DAMAGED := 64
const MAX_ID := 9007199254740992.0  # 2^53
const MAX_COORD := 1.0e6
const VISIBILITY := ["own", "ally", "enemy", "radar"]

var catalog := Catalog.new()
var sight := Sight.new()  # Sichtraster der eigenen Allianz
var features := Features.new()  # visible wrecks and debris
var commanders := Commanders.new()
var start_box := StartBox.new()
var map_name := ""
var map_size := Vector2(8192, 8192)
var frame := 0
var phase := ""      # "", pregame, running, over
var result := ""     # won, lost, draw (nur bei over, opt.)
var start_phase := {}  # game.start before the match (start_phase.gd), empty: nothing reported
var paused := false
var nuke_warning := false  # game.nuke_warning: Zero-K "recentNukeLaunch"
var spectator := false
var missiles: Array = []     # snapshot.missiles (state/world_marks.gd)
var sudden_death := {}       # snapshot.sudden_death, empty: none
var players: Array = []  # rows of the message "players"
var chat: Array = []  # newest last: {"kind", "text", "name" (empty: no sender), "spectator", "at" (ms)}; foreign text is data
var modoptions := {}    # hello.modoptions: {"changed": [{"name", "value", "desc"}], opt. "notes"}; empty: none
var ignored := {}  # player name -> true (set_ignored)
var my_ally_team := -1  # -1: unknown
var ally_starts := {}   # hello.ally_starts (ally_starts.gd), empty: not reported
var my_team := -1       # -1: none (spectator) or unknown
var double_click_ms := -1  # hello.double_click_ms (engine setting DoubleClickTime), -1: not reported
var teams := {}         # hello.teams: id -> {"ally_team", "name"}
var havens: Array = []  # game.havens: retreat zones (havens.gd)
var ferry := {}  # game.ferry (state/widget_orders.gd)
var firezones := {}  # game.firezones
var economy := {}    # "metal"/"energy" -> {"current", "storage", "income", "expense"}
var units := {}      # id -> {"id", "defid", "team", "pos", "dir", "visibility", opt. "hp", "build", "queue", "producing", bei eigenen und verbuendeten "sensors" (Laufzeitwerte)}
var _sites := {}  # defid -> {grid cell: [[position in "units", id]]}, built on demand (unit_at_site)
var orders := {}     # id -> [{"command", "type", "target", opt. "target_unit", "def", "facing", "age", "still", "last"}]
var selected: Array = []  # eigene Einheiten-IDs
var snapshot_at := 0          # Ankunft des letzten Snapshots (Millisekunden seit Start), 0: keiner
var snapshot_interval := 0.1  # geglaetteter Abstand der Snapshots in Sekunden (Dauer der weichen Bewegung)

# ---- Nachrichten (einziger Ort, der sie deutet)

func handle(msg: Dictionary) -> void:
	var version = msg.get("protocol_version")
	if not _is_number(version) or float(version) != PROTOCOL_VERSION:
		push_warning("Andere protocol_version")
		return
	match msg.get("msg"):
		"hello":
			print("hello: %s / %s / %s" % [_text(msg.get("engine")), _text(msg.get("game")), _text(msg.get("map"))])
			_hello(msg)
		"catalog":
			catalog.load_catalog(msg)
			catalog_changed.emit()
		"mex_spots":
			catalog.load_spots(msg)
			spots_changed.emit()
		"command_descs":
			catalog.load_command_descs(msg)
			commands_changed.emit()
		"commanders":
			commanders.read(msg)
			commanders_changed.emit()
		"startbox":
			start_box.read(msg)
			startbox_changed.emit()
		"game":
			phase = _text(msg.get("phase"))
			sight.game_phase(phase)
			paused = msg.get("paused") == true
			result = _text(msg.get("result"))
			start_phase = StartPhase.read(msg.get("start")) if phase == "pregame" else {}
			havens = Havens.read(msg.get("havens"), teams, my_team, my_ally_team, map_size)
			if _is_integer(msg.get("frame")):
				set_frame(int(msg["frame"]))
			ferry = WidgetOrders.ferry(msg.get("ferry"), map_size)
			firezones = WidgetOrders.firezones(msg.get("firezones"), map_size)
			nuke_warning = msg.get("nuke_warning") is bool and msg["nuke_warning"]
			game_changed.emit()
		"status":
			if msg.has("command_id"):
				print("status: %s: %s" % [_text(msg.get("command_id")), _text(msg.get("text"))])
				accept_command(_text(msg.get("command_id")), msg)
				command_answered.emit(_text(msg.get("command_id")), true, "")
			elif _is_integer(msg.get("frame")):
				set_frame(int(msg["frame"]))
		"error":
			var command := _text(msg.get("command_id"), "-")
			var code := _text(msg.get("code"), "?")
			print("error: Fehler %s: %s command_id=%s" % [code, _text(msg.get("text")), command])
			fail_command(command)
			command_answered.emit(command, false, code)
		"snapshot":
			note_snapshot(Time.get_ticks_msec())
			if _is_integer(msg.get("frame")):
				set_frame(int(msg["frame"]))
			sight.apply(msg.get("sight"), frame)
			features.apply(msg.get("features"))
			missiles = Marks.missiles(msg.get("missiles"))
			sudden_death = Marks.sudden_death(msg.get("sudden_death"))
			_economy(msg.get("economy"))
			var list = msg.get("units")
			if list is Array:
				var clean := []
				for u in list:
					var unit := parse_unit(u)
					if not unit.is_empty():
						clean.append(unit)
				apply_snapshot(clean)
			_morphs(msg.get("morphs"))
		"unit_created":
			var unit := parse_unit(msg.get("unit"))
			if not unit.is_empty():
				apply_unit(unit)
		"unit_removed":
			if _is_integer(msg.get("id")):
				var id := int(msg["id"])
				if units.has(id) and msg.get("reason") == "destroyed":
					unit_destroyed.emit(position_of(id))
				if msg.get("reason") == "destroyed":
					unit_killed.emit(id)
				remove_unit(id)
		"events":
			_events(msg.get("events"))
			_damaged(msg.get("damaged"))
			var points := MapPoints.read(msg.get("points"))
			if not points.is_empty():
				points_received.emit(points)
		"chat":
			_chat(msg)
		"players":
			players = Players.read(msg.get("players"))
			players_changed.emit()

# Abstand zum vorigen Snapshot messen. Buendel nach einem Haenger und Pausen zaehlen nicht.
func note_snapshot(now_ms: int) -> void:
	var gap := (now_ms - snapshot_at) / 1000.0
	if snapshot_at > 0 and gap >= 0.04 and gap <= 0.5:
		snapshot_interval = lerpf(snapshot_interval, gap, 0.25)
	snapshot_at = now_ms

func _hello(msg: Dictionary) -> void:
	map_name = _text(msg.get("map"))
	spectator = msg.get("spectator") == true
	var size = msg.get("map_size")
	if size is Array and size.size() == 2 and _is_number(size[0]) and _is_number(size[1]) \
			and size[0] > 0 and size[1] > 0 and size[0] <= MAX_COORD and size[1] <= MAX_COORD:
		map_size = Vector2(size[0], size[1])
	var ally = msg.get("my_ally_team")
	my_ally_team = int(ally) if _is_integer(ally) and ally >= 0 else -1
	ally_starts = AllyStarts.read(msg.get("ally_starts"), map_size)
	var own = msg.get("my_team")
	my_team = int(own) if _is_integer(own) and own >= 0 else -1
	teams = Havens.teams(msg.get("teams"))
	modoptions = ModOptions.read(msg.get("modoptions"))
	var click = msg.get("double_click_ms")
	double_click_ms = int(click) if _is_integer(click) and click >= 0 else -1
	havens = []
	ferry = {}
	firezones = {}
	missiles = []
	sudden_death = {}
	sight.hello(msg)
	features.clear()
	map_changed.emit()

func _chat(msg: Dictionary) -> void:
	var kind := _text(msg.get("kind"))
	var text := plain_line(_text(msg.get("text")), CHAT_TEXT)
	var name := plain_line(_text(msg.get("name")), CHAT_TEXT)
	if not kind in CHAT_KINDS or text.strip_edges().is_empty() or _is_ignored(kind, name, text):
		return
	_append_line(kind, text, name, msg.get("spectator") == true)

# A line of a widget of this client, shown with the game messages.
func local_line(text: String) -> void:
	var line := plain_line(text, CHAT_TEXT)
	if not line.strip_edges().is_empty():
		_append_line("game", line, "", false)

# Names whose chat lines are dropped on arrival (widget ignore).
func set_ignored(names: Array) -> void:
	ignored = {}
	for n in names:
		ignored[str(n)] = true

# Like ZK cawidgets.lua: lines of an ignored player, and host lines relaying one ("<name> ...").
func _is_ignored(kind: String, name: String, text: String) -> bool:
	if ignored.has(name):
		return true
	return kind == "host" and text.begins_with("<") and text.contains(">") \
		and ignored.has(text.substr(1, text.find(">") - 1))

# Each entry is reported once by the bridge: nothing is kept here.
func _morphs(list) -> void:
	if spectator or not list is Array:
		return
	for entry in list:
		if not entry is Dictionary:
			continue
		var old_name := plain_line(_text(entry.get("old")), CHAT_TEXT).strip_edges()
		var new_name := plain_line(_text(entry.get("new")), CHAT_TEXT).strip_edges()
		if not old_name.is_empty() and not new_name.is_empty():
			unit_morphed.emit(old_name, new_name)

func _append_line(kind: String, text: String, name: String, by_spectator: bool) -> void:
	chat.append({"kind": kind, "text": text, "name": name, "spectator": by_spectator, "at": Time.get_ticks_msec()})
	if chat.size() > CHAT_HISTORY:
		chat = chat.slice(chat.size() - CHAT_HISTORY)
	chat_changed.emit()

# One line without control characters and without line or direction overrides, at most limit characters.
static func plain_line(text: String, limit: int) -> String:
	var out := ""
	for i in mini(text.length(), limit):
		var c := text.unicode_at(i)
		var hidden: bool = c < 32 or c >= 127 and c < 160 or c >= 0x2028 and c <= 0x202e or c >= 0x2066 and c <= 0x2069
		out += " " if hidden else text[i]
	return out

# Message sending a chat line to all or to the allies; empty: not connected, unknown channel, nothing to say or
# a line with "//" which does not fit with the joiners of the bridge (it stays in the input instead of being cut).
# The bridge cleans the text again before the engine sees it.
func chat_message(channel: String, text: String) -> Dictionary:
	var line := plain_line(text, CHAT_INPUT).strip_edges()
	while line.to_utf8_buffer().size() > CHAT_INPUT:
		line = line.left(-1).strip_edges()
	if phase.is_empty() or not channel in CHAT_CHANNELS or line.is_empty() or _wire_bytes(line) > CHAT_INPUT:
		return {}
	return {"protocol_version": PROTOCOL_VERSION, "msg": "say", "channel": channel, "text": line}

# Bytes of the line as the engine gets it: the bridge drops leading "/" and spaces and puts CHAT_JOINER_BYTES
# between two adjacent slashes.
static func _wire_bytes(line: String) -> int:
	var sent := line.lstrip("/ ")
	var size := sent.to_utf8_buffer().size()
	for i in range(1, sent.length()):
		if sent[i] == "/" and sent[i - 1] == "/":
			size += CHAT_JOINER_BYTES
	return size

# Zero-K's rule for a plain Enter (gui_chili_proconsole_test.lua, default "auto"): spectators and players
# without an ally team write to the allies channel, players only with more than one team on their side.
func chat_to_allies() -> bool:
	if spectator or my_ally_team < 0:
		return true
	return teams.values().filter(func(t): return t.get("ally_team", -1) == my_ally_team).size() > 1

func _economy(v) -> void:
	var fresh := {}
	if v is Dictionary:
		for key in ["metal", "energy"]:
			var r = v.get(key)
			if r is Dictionary and ["current", "storage", "income", "expense"].all(func(k): return _is_number(r.get(k))):
				fresh[key] = r
	economy = fresh
	economy_changed.emit()

func _events(v) -> void:
	if not v is Array:
		return
	var clean := []
	for e in v.slice(0, MAX_EVENTS):
		if e is Dictionary and e.get("k") in ["muzzle", "impact"]:
			var p = parse_pos(e.get("pos"))
			if p != null:
				clean.append({"k": e["k"], "pos": p, "weapon": _text(e.get("weapon"))})
	if not clean.is_empty():
		events_received.emit(clean)

func _damaged(v) -> void:
	if not v is Array or spectator:
		return
	var clean := []
	for e in v.slice(0, MAX_DAMAGED):
		if not e is Dictionary or not _is_integer(e.get("unit")) or e["unit"] < 0 or e["unit"] > MAX_ID \
				or not _is_number(e.get("damage")) or not e["damage"] > 0:
			continue
		var p = parse_pos(e.get("pos"))
		if p == null:
			continue
		var hit := {"unit": int(e["unit"]), "def": _text(e.get("def")), "pos": p, "damage": float(e["damage"])}
		if _is_number(e.get("hp")):
			hit["hp"] = clampf(e["hp"], 0.0, 1.0)
		clean.append(hit)
	if not clean.is_empty():
		units_damaged.emit(clean)

static func parse_pos(p):
	if not p is Array or p.size() != 3:
		return null
	for c in p:
		if not _is_number(c) or absf(c) > MAX_COORD:
			return null
	return Vector3(p[0], p[1], p[2])

const BADGE_RANGES := {"rank": [1, 10], "firestate": [0, 2], "movestate": [0, 2]}

# Einheit aus dem Protokoll in festen Typen; leer, wenn ungueltig.
static func parse_unit(u) -> Dictionary:
	if not u is Dictionary or not _is_integer(u.get("id")) or u["id"] < 0 or u["id"] > MAX_ID:
		return {}
	var p = parse_pos(u.get("pos"))
	var visibility = u.get("visibility")
	if p == null or not visibility in VISIBILITY:
		return {}
	var out := {"id": int(u["id"]), "defid": _text(u.get("defid")),
		"team": int(u["team"]) if _is_integer(u.get("team")) else -1,
		"pos": p,
		"dir": float(u["dir"]) if _is_number(u.get("dir")) else 0.0,
		"visibility": visibility}
	# Optionale Felder: fehlt eines, ist der Wert unbekannt.
	for key in ["hp", "build"]:
		if _is_number(u.get(key)):
			out[key] = clampf(u[key], 0.0, 1.0)
	# Progress of the missile being stockpiled, only reported while one is wanted (own and allied units).
	if _is_number(u.get("stockpile")) and visibility in ["own", "ally"]:
		out["stockpile"] = clampf(u["stockpile"], 0.0, 1.0)
	# Experience rank and fire and movement state, own and allied units only.
	if visibility in ["own", "ally"]:
		for key in BADGE_RANGES:
			var value = u.get(key)
			if _is_integer(value) and value >= BADGE_RANGES[key][0] and value <= BADGE_RANGES[key][1]:
				out[key] = int(value)
	if u.get("jumps") is Array and visibility == "own":
		var jumps: Array = u["jumps"].filter(func(j):
			return j is Array and j.size() == 2 and _is_number(j[0]) and _is_number(j[1]))
		if jumps.size() == u["jumps"].size():
			out["jumps"] = jumps.map(func(j): return Vector2(j[0], j[1]))
	if u.get("queue") is Array:
		var queue := []
		for e in u["queue"]:
			if e is Dictionary and e.get("def") is String and _is_integer(e.get("count")) and e["count"] > 0:
				queue.append({"def": e["def"], "count": int(e["count"])})
		out["queue"] = queue
	var group = u.get("group")
	if _is_integer(group) and group >= 0 and group <= 9:
		out["group"] = int(group)
	if u.get("idle") == true:
		out["idle"] = true
	var making = u.get("producing")
	if making is Dictionary and making.get("def") is String and _is_number(making.get("build")):
		out["producing"] = {"def": making["def"], "build": clampf(making["build"], 0.0, 1.0)}
	# Laufzeitwerte der Sensoren gelten nur fuer eigene und verbuendete Einheiten.
	if u.get("sensors") is Dictionary and visibility in ["own", "ally"]:
		out["sensors"] = Catalog.parse_sensors(u["sensors"])
	if visibility == "own":
		Reach.fields(u, out)
	return out

static func _is_number(v) -> bool:
	return (v is float or v is int) and is_finite(float(v))

static func _is_integer(v) -> bool:
	return _is_number(v) and float(v) == floorf(float(v)) and absf(float(v)) <= MAX_ID

static func _text(v, fallback := "") -> String:
	return v if v is String else fallback

# ---- Modell

func set_map(size: Vector2, name := "") -> void:
	map_size = size
	map_name = name
	map_changed.emit()

func set_frame(value: int) -> void:
	frame = value
	frame_changed.emit(value)

func can_command() -> bool:
	return phase == "running" and not spectator

func position_of(id: int) -> Vector3:
	return units[id]["pos"]

func is_own(id: int) -> bool:
	return units.has(id) and units[id]["visibility"] == "own"

func own_units() -> Array:
	var own := units.keys().filter(is_own)
	own.sort()
	return own

# Vollstaendiger Sichtstand: was fehlt, ist nicht mehr sichtbar.
func apply_snapshot(list: Array) -> void:
	var seen := {}
	for u in list:
		seen[apply_unit(u)] = true
	for id in units.keys():
		if not seen.has(id):
			remove_unit(id)

func apply_unit(u: Dictionary) -> int:
	var id: int = u["id"]
	var added := not units.has(id)
	if not _sites.is_empty():
		_forget_sites(units.get(id), u)
	units[id] = u
	if added:
		unit_added.emit(id)
	else:
		unit_changed.emit(id)
	if not is_own(id):
		clear_orders([id])
		if id in selected:
			select(selected.filter(func(i): return i != id))
	elif u.has("jumps") and orders.has(id):
		_follow_jumps(id, u["jumps"])
	return id

func remove_unit(id: int) -> void:
	if not units.has(id):
		return
	clear_orders([id])
	var was := id in selected
	selected.erase(id)
	_sites.erase(units[id].get("defid", ""))
	units.erase(id)
	if was:
		selection_changed.emit()
	unit_removed.emit(id)

# Verbindung verloren: alles Spielbezogene vergessen.
func clear() -> void:
	select([])  # einmal; je entfernter Einheit ginge sonst ein select in die Warteschlange
	for id in units.keys():
		remove_unit(id)
	catalog.clear()
	sight.disconnect_bridge()  # "erkundet" bleibt: gilt je Spiel
	features.clear()
	commanders.clear()
	start_box.clear()
	economy = {}
	phase = ""
	result = ""
	start_phase = {}
	paused = false
	nuke_warning = false
	spectator = false
	chat = []
	players = []
	modoptions = {}
	my_ally_team = -1
	ally_starts = {}
	my_team = -1
	missiles = []
	sudden_death = {}
	double_click_ms = -1
	teams = {}
	havens = []
	ferry = {}
	firezones = {}
	snapshot_at = 0
	snapshot_interval = 0.1
	set_frame(0)
	chat_changed.emit()
	players_changed.emit()
	catalog_changed.emit()
	commands_changed.emit()
	commanders_changed.emit()
	startbox_changed.emit()
	spots_changed.emit()
	economy_changed.emit()
	game_changed.emit()

# ---- Commanderwahl

# Nachricht fuer die Wahl des eigenen Commanders; leer: Zuschauer, Wahl geschlossen oder nicht angeboten.
func commander_message(id: String) -> Dictionary:
	if spectator or not commanders.open or not commanders.offers(id):
		return {}
	return {"protocol_version": PROTOCOL_VERSION, "msg": "commander", "commander": id}

# ---- Startposition und Pause

# Nachricht fuer die Startposition an der Kartenstelle (x, z); leer: Zuschauer, keine Wahl offen oder
# Stelle ausserhalb der Karte. Ob die Stelle gilt, entscheiden die Spielregeln (start_box.chosen).
func startpos_message(at: Vector2) -> Dictionary:
	if spectator or not start_box.open or at.x < 0 or at.y < 0 or at.x > map_size.x or at.y > map_size.y:
		return {}
	return {"protocol_version": PROTOCOL_VERSION, "msg": "startpos", "target": [at.x, 0, at.y]}

# Nachricht, die das Spiel anhaelt (true) oder weiterlaufen laesst; leer: Zuschauer oder keine laufende
# Partie. Es gilt erst, was die Bridge in game.paused meldet.
func pause_message(on: bool) -> Dictionary:
	if spectator or phase != "running":
		return {}
	return {"protocol_version": PROTOCOL_VERSION, "msg": "pause", "paused": on}

# ---- Sharing

# Message doing action with the row of this team and player. "metal" and "energy" take amount, "units" the given
# units (all own). Empty: spectator, no running match, the row does not offer the action, or wrong values.
func share_message(action: String, team: int, player: int, amount := 0, ids := []) -> Dictionary:
	if spectator or phase != "running" or not action in Players.find(players, team, player).get("actions", []):
		return {}
	var msg := {"protocol_version": PROTOCOL_VERSION, "msg": "share", "action": action, "team": team, "player": player}
	if action in ["metal", "energy"]:
		if amount < 1 or amount > SHARE_MAX:
			return {}
		msg["amount"] = amount
	elif action == "units":
		if ids.is_empty() or ids.size() > SHARE_UNITS or not ids.all(func(id): return is_own(id)):
			return {}
		msg["units"] = ids.duplicate()
	return msg

# ---- Auswahl

func select(ids: Array) -> void:
	var fresh := []
	for id in ids:
		if is_own(id) and not id in fresh:
			fresh.append(id)
	fresh.sort()
	if fresh == selected:
		return
	selected = fresh
	if not selected.is_empty():
		print("Auswahl: ", selected)
	selection_changed.emit()

func toggle(id: int) -> void:
	select(selected.filter(func(i): return i != id) if id in selected else selected + [id])

# Kontrollgruppe vorab setzen (number -1: loesen; ohne add verlassen die bisherigen Mitglieder die Gruppe);
# massgeblich bleibt der naechste Snapshot.
func set_group(ids: Array, number: int, add: bool) -> void:
	if number >= 0 and not add:
		for id in units:
			if units[id].get("group", -1) == number:
				units[id].erase("group")
	for id in ids:
		if not is_own(id):
			continue
		if number < 0:
			units[id].erase("group")
		else:
			units[id]["group"] = number

func selected_defs() -> Array:
	var defs := []
	for id in selected:
		if not units[id]["defid"] in defs:
			defs.append(units[id]["defid"])
	return defs

# ---- Offene Ziele

func add_order(unit: int, order: Dictionary, queue: bool) -> void:
	if not units.has(unit):
		return
	if not queue or not orders.has(unit):
		orders[unit] = []
	order.merge({"age": 0.0, "still": 0.0, "last": position_of(unit)})
	orders[unit].append(order)
	orders_changed.emit(unit)

func clear_orders(list: Array) -> void:
	for unit in list:
		if orders.erase(unit):
			orders_changed.emit(unit)

func _drop(unit: int, keep: Callable) -> void:
	var left: Array = orders[unit].filter(keep)
	if left.size() == orders[unit].size():
		return
	if left.is_empty():
		orders.erase(unit)
	else:
		orders[unit] = left
	orders_changed.emit(unit)

func fail_command(command: String) -> void:
	for unit in orders.keys():
		_drop(unit, func(o): return o["command"] != command)

# accepted: uebergangene Einheiten verlieren das Ziel, build uebernimmt die eingerastete Position.
func accept_command(command: String, msg: Dictionary) -> void:
	var skipped = msg.get("skipped")
	if skipped is Array:
		for id in skipped:
			if _is_integer(id) and orders.has(int(id)):
				_drop(int(id), func(o): return o["command"] != command)
	if _is_integer(msg.get("frame")):
		for unit in orders:
			for o in orders[unit]:
				if o["command"] == command:
					o["accepted"] = int(msg["frame"])
	var pos = parse_pos(msg.get("pos"))
	if pos != null:
		for unit in orders.keys():
			for o in orders[unit]:
				if o["command"] == command:
					o["target"] = pos
					orders_changed.emit(unit)

# Jump orders against the jump targets in the engine's command queue. A target seen there once ends as soon as it is
# gone (landed, however far off, or removed); one that never shows up ends JUMP_QUEUED frames after the command was
# accepted (refused by the game rules). Newest orders claim first, those seen before ahead of the others.
func _follow_jumps(unit: int, queued: Array) -> void:
	var free := queued.duplicate()
	var list: Array = orders[unit]
	var found := []
	for seen in [true, false]:
		for i in range(list.size() - 1, -1, -1):
			var o: Dictionary = list[i]
			if o["type"] != "jump" or o.get("seen", false) != seen:
				continue
			var at := Vector2(o["target"].x, o["target"].z)
			for k in range(free.size() - 1, -1, -1):
				if free[k].distance_to(at) <= JUMP_MATCH:
					free.remove_at(k)
					found.append(o)
					break
	for o in found:
		o["seen"] = true
	var first: Dictionary = list[0]
	_drop(unit, func(o): return o["type"] != "jump" or found.any(func(f): return is_same(f, o)) \
		or not o.get("seen", false) and (not o.has("accepted") or frame < o["accepted"] + JUMP_QUEUED))
	if orders.has(unit) and not is_same(orders[unit][0], first):
		orders[unit][0].merge({"age": 0.0, "still": 0.0}, true)

# The unit of that type on the building site, or -1; of several the first in "units".
func unit_at_site(def: String, point: Vector3) -> int:
	var cells = _sites.get(def)
	if cells == null:
		cells = _index_sites(def)
	var middle := _cell(point)
	var found := -1
	var first := 0
	for x in range(middle.x - 1, middle.x + 2):
		for z in range(middle.y - 1, middle.y + 2):
			for entry in cells.get(Vector2i(x, z), []):
				var at: Vector3 = units[entry[1]]["pos"]
				if (found < 0 or entry[0] < first) and Vector2(at.x - point.x, at.z - point.z).length() <= SITE:
					first = entry[0]
					found = entry[1]
	return found

static func _cell(at: Vector3) -> Vector2i:
	return Vector2i(floori(at.x / SITE), floori(at.z / SITE))

func _index_sites(def: String) -> Dictionary:
	var cells := {}
	var order := 0
	for id in units:
		var u: Dictionary = units[id]
		if u["defid"] == def:
			var key := _cell(u["pos"])
			if not cells.has(key):
				cells[key] = []
			cells[key].append([order, id])
			order += 1
	_sites[def] = cells
	return cells

# A unit appeared, moved or changed its type: its types are indexed again on the next question.
func _forget_sites(old, new: Dictionary) -> void:
	if old != null and old.get("defid") == new.get("defid") and old.get("pos") == new.get("pos"):
		return
	if old != null:
		_sites.erase(old.get("defid", ""))
	_sites.erase(new.get("defid", ""))

# Erstes Ziel je Einheit pruefen und erledigte entfernen. In der Pause steht das Spiel: Ziele altern nicht.
func tick(delta: float) -> void:
	sight.tick(delta)
	if paused:
		return
	for unit in orders.keys():
		var order: Dictionary = orders[unit][0]
		var pos := position_of(unit)
		order["age"] += delta
		order["still"] = order["still"] + delta if pos.distance_to(order["last"]) < 0.5 else 0.0
		order["last"] = pos
		var stalled: bool = order["age"] > STALL_TIME and order["still"] > STALL_TIME
		var done := false
		if order["type"] == "jump" and units[unit].has("jumps"):
			continue  # ends with the engine's command (_follow_jumps)
		match order["type"]:
			"move", "fight", "jump":
				var target: Vector3 = order["target"]
				# A jump waits standing until the jets are loaded: standing still does not end it.
				done = stalled and order["type"] != "jump" \
					or Vector2(pos.x - target.x, pos.z - target.z).length() <= ARRIVED
			"attack", "repair":
				if order.has("target_unit"):
					var other: Dictionary = units.get(order["target_unit"], {})
					if other.is_empty():
						done = true
					else:
						order["target"] = other["pos"]
						done = order["type"] == "repair" and order["age"] > 0.5 and not other.has("build") \
							and other.get("hp", 1.0) >= 0.999
			"build":
				var site := unit_at_site(order["def"], order["target"])
				done = not units[site].has("build") if site >= 0 else order["age"] > BUILD_TIMEOUT and stalled
		if done:
			orders[unit].pop_front()
			if orders[unit].is_empty():
				orders.erase(unit)
			else:
				orders[unit][0].merge({"age": 0.0, "still": 0.0}, true)
			orders_changed.emit(unit)
