extends RefCounted
# Lesende Sicht auf das Zustandsmodell (ADR 0011 W2): Felder, Abfragen und dieselben Signale. Woerterbuecher und
# Listen sind Kopien; je Abfrage nur das Gefragte, damit viele Einheiten je Bild nichts kosten.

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
signal events_received(events: Array)
signal units_damaged(hits: Array)
signal order_sent(build: bool)
signal selection_changed
signal orders_changed(unit: int)
signal command_answered(command: String, accepted: bool, code: String)
signal commanders_changed
signal startbox_changed
signal commands_changed
signal chat_changed
signal unit_killed(id: int)  # reported destroyed, also if no longer listed
signal unit_morphed(old_name: String, new_name: String)
signal players_changed
signal points_received(points: Array)

var _world: RefCounted
var _links: Array = []  # [Signalname, Weiterleitung]

var map_name: String:
	get: return _world.map_name
var map_size: Vector2:
	get: return _world.map_size
var frame: int:
	get: return _world.frame
var phase: String:
	get: return _world.phase
var result: String:
	get: return _world.result
var paused: bool:
	get: return _world.paused
var nuke_warning: bool:
	get: return _world.nuke_warning
var double_click_ms: int:  # engine DoubleClickTime of the player, -1: not reported
	get: return _world.double_click_ms
var geos: Array:  # copy: geothermal spots (Vector3)
	get: return _world.catalog.geos.duplicate()
var missiles: Array:  # copy: allied missiles in flight (state/world_marks.gd)
	get: return _world.missiles.duplicate(true)
var sudden_death: Dictionary:  # copy: empty in a game without sudden death
	get: return _world.sudden_death.duplicate()
var spectator: bool:
	get: return _world.spectator
var chat: Array:
	get: return _world.chat.duplicate(true)
var players: Array:  # copy: rows of state/players.gd
	get: return _world.players.duplicate(true)
var modoptions: Dictionary:  # copy of hello.modoptions (state/mod_options.gd), empty: none
	get: return _world.modoptions.duplicate(true)
var my_ally_team: int:
	get: return _world.my_ally_team
var ally_starts: Dictionary:  # copy: ally_team -> opt. "origin", "area", "start_box" (state/ally_starts.gd)
	get: return _world.ally_starts.duplicate(true)
var start_phase: Dictionary:  # copy: "stage", "countdown", "waiting" (state/start_phase.gd); empty: nothing
	get: return _world.start_phase.duplicate(true)
var snapshot_at: int:  # Ankunft des letzten Snapshots (Millisekunden seit Start), 0: keiner
	get: return _world.snapshot_at
var economy: Dictionary:
	get: return _world.economy.duplicate(true)
var selected: Array:
	get: return _world.selected.duplicate()

func _init(world: RefCounted) -> void:
	_world = world
	_link("map_changed", func(): map_changed.emit())
	_link("frame_changed", func(frame): frame_changed.emit(frame))
	_link("catalog_changed", func(): catalog_changed.emit())
	_link("spots_changed", func(): spots_changed.emit())
	_link("game_changed", func(): game_changed.emit())
	_link("economy_changed", func(): economy_changed.emit())
	_link("unit_added", func(id): unit_added.emit(id))
	_link("unit_changed", func(id): unit_changed.emit(id))
	_link("unit_removed", func(id): unit_removed.emit(id))
	_link("unit_destroyed", func(position): unit_destroyed.emit(position))
	_link("events_received", func(events): events_received.emit(events.duplicate(true)))
	_link("units_damaged", func(hits): units_damaged.emit(hits.duplicate(true)))
	_link("order_sent", func(build): order_sent.emit(build))
	_link("selection_changed", func(): selection_changed.emit())
	_link("orders_changed", func(unit): orders_changed.emit(unit))
	_link("command_answered", func(command,  accepted,  code): command_answered.emit(command,  accepted,  code))
	_link("commanders_changed", func(): commanders_changed.emit())
	_link("startbox_changed", func(): startbox_changed.emit())
	_link("commands_changed", func(): commands_changed.emit())
	_link("chat_changed", func(): chat_changed.emit())
	_link("unit_killed", func(id): unit_killed.emit(id))
	_link("unit_morphed", func(old_name, new_name): unit_morphed.emit(old_name, new_name))
	_link("players_changed", func(): players_changed.emit())
	_link("points_received", func(points): points_received.emit(points.duplicate(true)))

func close() -> void:
	for link in _links:
		_world.disconnect(link[0], link[1])
	_links.clear()

func _link(name: String, forward: Callable) -> void:
	_world.connect(name, forward)
	_links.append([name, forward])

# Zero-K's default channel of a plain Enter.
func chat_to_allies() -> bool:
	return _world.chat_to_allies()

# ---- Einheiten

# Metal and energy of the visible map features closer than radius to center (map x, z): {"metal", "energy"}.
func reclaim_sum(center: Vector2, radius: float) -> Dictionary:
	return _world.features.sum_in(center, radius)

# Grows whenever the visible map features or their resources change.
var features_revision: int:
	get: return _world.features.revision

func has_unit(id: int) -> bool:
	return _world.units.has(id)

func unit_ids() -> Array:
	return _world.units.keys()

# Kopie einer Einheit, leer ohne.
func unit(id: int) -> Dictionary:
	return _world.units.get(id, {}).duplicate(true)

# Schlanke Liste fuer Uebersichten, ohne tiefe Kopien: je Einheit "id", "defid", "team", "pos", "visibility".
func marks() -> Array:
	return _world.units.values().map(func(u): return {"id": u["id"], "defid": u.get("defid", ""),
		"team": u.get("team", -1), "pos": u["pos"], "visibility": u["visibility"]})

# Units under construction or with a stockpile in progress, without deep copies: per unit "id", "defid",
# "visibility", "pos", "build" (1 when finished) and "stockpile" (-1: none reported).
func progress() -> Array:
	var out := []
	for u in _world.units.values():
		if u.get("build", 1.0) < 1.0 or u.has("stockpile"):
			out.append({"id": u["id"], "defid": u.get("defid", ""), "visibility": u["visibility"],
				"pos": u["pos"], "build": u.get("build", 1.0), "stockpile": u.get("stockpile", -1.0)})
	return out

# One whole-number field of a unit ("rank", "firestate", "movestate") without a copy; -1: not reported.
func number_of(id: int, key: String) -> int:
	var value = _world.units.get(id, {}).get(key)
	return value if value is int else -1

# Offene Ziele einer Einheit (Kopie).
func orders(id: int) -> Array:
	return _world.orders.get(id, []).duplicate(true)

func own_units() -> Array:
	return _world.own_units()

func selected_defs() -> Array:
	return _world.selected_defs()

func position_of(id: int) -> Vector3:
	return _world.position_of(id)

func is_own(id: int) -> bool:
	return _world.is_own(id)

func can_command() -> bool:
	return _world.can_command()

# ---- Commanderwahl

# Kopie: "open", "options" ({"id", "name", "def", "chassis"}), "default", "chosen" (leer: keine).
func commanders() -> Dictionary:
	return _world.commanders.copy()

# ---- Retreat zones

# Copy, per zone {"team", "pos", "radius", "visibility", "name"}; changes with game_changed.
func havens() -> Array:
	return _world.havens.duplicate(true)

# ---- Ferry routes and Newton firezones

# Copies (state/widget_orders.gd); change with game_changed.
func ferry() -> Dictionary:
	return _world.ferry.duplicate(true)

func firezones() -> Dictionary:
	return _world.firezones.duplicate(true)

# ---- Startposition

# Kopie: "open", "boxes" ([PackedVector2Array]), "points" ([Vector2]), "chosen" (Vector2 oder null).
func startbox() -> Dictionary:
	return _world.start_box.copy()

# ---- Katalog

func info(defid: String) -> Dictionary:
	return _world.catalog.info(defid).duplicate(true)

func known_defs() -> Array:
	return _world.catalog.units.keys()

func human(defid: String) -> String:
	return _world.catalog.human(defid)

# Befehlsknoepfe der Auswahl laut Bridge (command_descs), Kopie; Felder siehe protocol/PROTOCOL.md.
func command_list() -> Array:
	return _world.catalog.commands.duplicate(true)

func common_orders(defids: Array) -> Array:
	return _world.catalog.common_orders(defids).duplicate()

func build_menu(defids: Array) -> Dictionary:
	return _world.catalog.build_menu(defids).duplicate(true)
