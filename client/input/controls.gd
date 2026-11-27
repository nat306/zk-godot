extends Node
# Eingabe (Maus, Trackpad, Tastatur): Kamera, Auswahl (Klick, Rahmen, Doppelklick mit Zusatztasten wie ZK,
# Auswahltasten, Kontrollgruppen; Regeln in input/selection.gd und input/groups.gd), Befehle per Rechtsklick,
# Zielwahl, Platzierung. Kamera: mittlere Taste, zwei Finger, Bildschirmrand
# und die Kameratasten. Welche Taste was tut, steht in widgets/host/keys.gd (ZK-Standard).
# Ziehen wie Zero-K: Befehlslinie (rechts; mit gewaehltem move/fight/patrol auch links; attack mit Alt),
# Flaechenbefehl als Kreis (Zielwahl attack, repair, reclaim und andere Flaechenbefehle des Katalogs, links)
# und Bauen (links: Shift Reihe, Shift+Alt Rechteck, Shift+Alt+Ctrl Rand; ohne Shift ein Gebaeude).
# Meta (Leertaste) reiht vorn ein. Bauabstand: Z/X oder Shift+Mausrad.
# Waehrend des Ziehens gedrueckt = Geste "drag"; was sie war, entscheidet sich beim Loslassen.

signal mode_changed

const WorldState := preload("res://state/world_state.gd")
const Commands := preload("res://state/commands.gd")
const WorldView := preload("res://view/world_view.gd")
const Placement := preload("res://input/placement.gd")
const Formation := preload("res://input/formation.gd")
const SelectionBox := preload("res://input/selection_box.gd")
const Keys := preload("res://widgets/host/keys.gd")
const Selection := preload("res://input/selection.gd")
const Groups := preload("res://input/groups.gd")
const GroupMarks := preload("res://input/group_marks.gd")
const MacCtrl := preload("res://input/mac_ctrl.gd")
const ZOOM_STEP := 1.15
const PAN_SPEED := 0.9  # Anteil des Kameraabstands je Sekunde
const TURN_SPEED := 1.6  # Bogenmass je Sekunde
const ZOOM_RATE := 8.0  # Zoomstufen je Sekunde bei gehaltener Taste
const EDGE_PX := 4.0    # Streifen am Fensterrand, der die Kamera schiebt
const DRAG_PX := 6.0
# gui_selection_modkeys.lua "leeway_time"/"leeway_distance": ein kurzer Zug ab einer Einheit ist ein Klick.
const LEEWAY_MS := 150
const LEEWAY_PX := 150.0
const LINE_ORDERS := ["move", "fight", "patrol"]
const CIRCLE_PX := 25.0  # ZK "circleDragThreshold": mehr Mausweg zieht einen Kreis (breite Bilder doppelt)
const WIDE_PX := 3000.0
# Engine ZeroRadiusAllowed: nur diese Flaechenbefehle ohne eigenes Ziel wirken beim Klick auf den Boden.
const NO_ZERO_RADIUS := ["restore"]
# Aktion (ZK-Name) -> Befehl
const ORDER_ACTIONS := {"rawmove": "move", "fight": "fight", "patrol": "patrol", "attack": "attack",
	"repair": "repair", "stop": "stop"}

var state: WorldState
var view: WorldView
var commands: Commands
var keys: Keys           # vom Widget-Host; vor setup() setzen
var placement: Placement
var order := ""          # Zielmodus: naechster Linksklick sendet diesen Befehl
var follow_start := true  # erste eigene Einheit anfahren, solange niemand die Kamera bewegt
var panning := false
var pressed := false     # linke Taste auf der Welt gedrueckt
var press_at := Vector2.ZERO
var boxing := false
var press_unit := -1     # eigene Einheit unter dem Druck, sonst -1
var press_ms := 0
var groups := Groups.new()
var comm_next := 0       # naechster Commander bzw. untaetiger Bauer der Auswahltasten
var con_next := 0
var mac := MacCtrl.new()
var marks: GroupMarks = null
var mouse := Vector2.ZERO
var hovering := false    # Zeiger wurde im Fenster bewegt und hat es nicht verlassen
var box: SelectionBox = null  # Anzeige des Auswahlrahmens, ohne add_box() keine
# Laufende Geste, leer: keine. {"button" (gedrueckte Taste), "right" (zaehlt als Rechtsklick), "type"
# (move, fight, patrol, attack, build oder "area"), "order" (Flaechenbefehl), "at" (Bildschirm), "point"
# (Boden), "target" (Einheit), "shift", "alt", "ctrl" (laufend), "units" (Auswahl beim Druecken), "dragged",
# "moved" (Mausweg in Pixeln), "last", "line" (Bodenpunkte)}
var drag := {}
var space := false       # Leertaste gehalten (Engine "fakemeta")
var mouse_mods := {}  # "alt", "ctrl", "meta" des letzten Mausereignisses (auch ueber der Oberflaeche)

func setup(world: WorldState, world_view: WorldView, command_source: Commands) -> void:
	state = world
	view = world_view
	commands = command_source
	placement = Placement.new(state)
	state.map_changed.connect(reset)
	state.selection_changed.connect(_on_selection)
	state.game_changed.connect(_on_game)
	if keys != null:
		# ZK-Standard (zk_keys.lua).
		for entry in [["buildspacing_inc", ["Any+Z"], "platzierung"], ["buildspacing_dec", ["Any+X"], "platzierung"],
				["reclaim", ["E"], "global"]]:
			_define(entry[0], entry[1], entry[2], entry[2] == "global")
		for action in Selection.FILTER_KEYS:
			_define(action, [Selection.FILTER_KEYS[action][0]])
		for action in Selection.UNIT_KEYS:
			_define(action, [Selection.UNIT_KEYS[action]])
		for number in 10:
			_define("group%d" % number, ["Any+%d" % number])
		_define("groupclear", ["Shift+Q"])
	if OS.get_name() == "macOS" and is_inside_tree():
		get_window().window_input.connect(mac.adapt)

func _define(action: String, specs: Array, where := "global", shift := false) -> void:
	if not keys.actions.has(action):
		var error: String = keys.define(action, specs, where, shift)
		if error != "":
			push_warning(error)

# Gruppennummern und Auswahlrahmen anlegen, auf dem HUD (blenden mit ihm aus).
func add_box(hud: Node) -> void:
	marks = GroupMarks.new(state, view)
	hud.add_child(marks)
	box = SelectionBox.new()
	hud.add_child(box)

func reset() -> void:
	follow_start = true

func _on_game() -> void:
	if not state.can_command():
		cancel_mode()

# Fallen waehrend einer Geste nur Einheiten weg (zerstoert), laeuft sie mit den uebrigen weiter.
func _on_selection() -> void:
	if not drag.is_empty() and not state.selected.is_empty() \
			and state.selected.all(func(id): return id in drag["units"]):
		return
	cancel_mode()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		hovering = false
		space = false
		mouse_mods.erase("meta")
		cancel_drag()
	elif what == NOTIFICATION_WM_MOUSE_EXIT:
		hovering = false

# Tastenkontext (widgets/host/keys.gd): Texteingabe, Platzierung, Zielwahl, sonst global.
func context() -> String:
	var focus: Control = get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	if focus is LineEdit or focus is TextEdit:
		return "fokus"
	if placement != null and placement.active():
		return "platzierung"
	return "zielwahl" if order != "" else "global"

# ---- Modi (auch vom Befehlsmenue aufgerufen)

func cancel_drag() -> void:
	if drag.is_empty():
		return
	drag = {}
	view.formation.clear()
	view.ghost.show_row(placement, [])

func cancel_mode() -> void:
	cancel_drag()
	if order == "" and (placement == null or not placement.active()):
		return
	order = ""
	placement.cancel()
	mode_changed.emit()

# type: Befehlsart oder Aktionsname eines Flaechenbefehls aus dem Katalog (z. B. "reclaim").
func start_order(type: String) -> void:
	if not state.can_command() or commands.able(type).is_empty() and (type in ORDER_ACTIONS.values() \
			or _area_entry(type).is_empty()):
		return
	if type == "stop":
		cancel_mode()
		if meta_held():
			commands.front_stop()
		else:
			commands.stop()
		return
	cancel_drag()
	placement.cancel()
	order = type
	mode_changed.emit()

func start_build(def: String) -> void:
	if not state.can_command() or commands.builders(def, false).is_empty():
		return
	cancel_drag()
	order = ""
	placement.start(def)
	_aim(mouse)
	mode_changed.emit()

# ---- Ereignisse

func _process(delta: float) -> void:
	var own := state.own_units()
	if follow_start and not own.is_empty():
		view.camera.approach(state.position_of(own[0]))
		follow_start = false
	_move_camera(delta)
	if placement.active():
		_aim(mouse)  # Kamera oder Gebaeude koennen sich aendern
	var row := _row()
	view.ghost.show_row(placement, row)
	view.ghost.show_placement(placement if placement.active() and row.is_empty() else null)
	_show_line()

# Rahmen ziehen und Loslassen zaehlen auch ueber der Oberflaeche.
func _input(event: InputEvent) -> void:
	if event is InputEventMouse:
		mouse = event.position
		hovering = true
		mouse_mods = {"alt": event.alt_pressed, "ctrl": event.ctrl_pressed, "meta": event.meta_pressed}
	if event is InputEventKey and event.keycode == KEY_SPACE and not event.echo:
		space = event.pressed
	if event is InputEventKey:
		# Jede Taste traegt den Stand von Meta (Meta+S ohne Mausbewegung); losgelassen gilt nicht weiter als gehalten.
		mouse_mods["meta"] = event.pressed if event.keycode == KEY_META else event.meta_pressed
	if not drag.is_empty():
		_drag_input(event)
	if not pressed:
		return
	if event is InputEventMouseMotion:
		if not boxing and event.position.distance_to(press_at) > DRAG_PX:
			boxing = true
		if boxing and box != null:
			box.show_rect(_rect(event.position))
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		_release(event)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var strength: float = event.factor if event.factor > 0.0 else 1.0
		match event.button_index:
			MOUSE_BUTTON_LEFT:
				if event.pressed:
					_left(event)
			MOUSE_BUTTON_RIGHT:
				if event.pressed:
					_right(event)
			MOUSE_BUTTON_MIDDLE:
				panning = event.pressed
			MOUSE_BUTTON_WHEEL_UP:
				if event.pressed:
					_wheel(1, strength, event)
			MOUSE_BUTTON_WHEEL_DOWN:
				if event.pressed:
					_wheel(-1, strength, event)
	elif event is InputEventMouseMotion:
		if panning and event.button_mask & MOUSE_BUTTON_MASK_MIDDLE:
			follow_start = false
			view.camera.drag(event.position - event.relative, event.position)
		else:
			panning = false
			_cursor(event.position)
	elif event is InputEventPanGesture:
		_pan(event.delta * view.camera.distance_goal * 0.02)
	elif event is InputEventMagnifyGesture:
		_zoom(1.0 / maxf(event.factor, 0.1), event.position)
	elif event is InputEventKey and event.pressed and not event.echo:
		_key(keys.resolve(event), event)

func _key(action: String, event: InputEventKey) -> void:
	match action:
		"cancel":
			if not drag.is_empty():
				cancel_drag()
			elif order != "" or placement.active():
				cancel_mode()
			else:
				state.select([])
		"buildfacing_inc":
			placement.rotate(1)
		"buildfacing_dec":
			placement.rotate(-1)
		"buildspacing_inc":
			placement.change_spacing(1)
		"buildspacing_dec":
			placement.change_spacing(-1)
		"reclaim":
			start_order(action)
		"toggleoverview":
			follow_start = false
			view.camera.frame_map(state.map_size)
		"camera_selection":
			_home()
		"pause":
			commands.pause(not state.paused)
		"groupclear":
			commands.group(state.selected, -1)
		"selectcomm":
			_select_commander(event.shift_pressed)
		"selectidlecon":
			_select_idle_con(event.shift_pressed)
		"selectidlecon_all":
			var cons := Selection.idle_cons(state)
			state.select(Selection.union(state.selected, cons) if event.shift_pressed else cons)
		_ when action in Selection.FILTER_KEYS:
			state.select(Selection.by_key(action, state, _on_screen()))
		_ when action.begins_with("group"):
			_group(action.trim_prefix("group").to_int(), event)
		_:
			var type: String = ORDER_ACTIONS.get(action, "")
			if type in state.catalog.common_orders(state.selected_defs()):
				start_order(type)

func _left(event: InputEventMouseButton) -> void:
	if placement.active():
		if placement.lines() and state.can_command():
			_start_drag(event, "build", false)
		else:
			_place(event.position, event.shift_pressed, _meta(event))
	elif _line_order(event) and _ground(event.position) != null:
		_start_drag(event, order, false)
	elif order != "" and not _area_entry(order).is_empty() and _ground(event.position) != null:
		_start_drag(event, "area", false)
		drag["order"] = order
	elif order != "":
		_target(event.position, event.shift_pressed, _meta(event),
			{"alt": event.alt_pressed, "ctrl": event.ctrl_pressed})
	elif state.start_box.open and not state.spectator:
		var at = _ground(event.position)  # vor Spielbeginn waehlt der Klick die Startposition
		if at != null:
			commands.start_at(Vector2(at.x, at.z))
	elif event.double_click:
		_same_type(event)
	else:
		pressed = true
		boxing = false
		press_at = event.position
		press_unit = view.pick_own(event.position)
		press_ms = Time.get_ticks_msec()

# Zieht dieser Druck eine Befehlslinie? attack nur mit Alt (ZK "requiresAlt"), sonst ist es ein Kreis.
func _line_order(event: InputEventMouseButton) -> bool:
	return order in LINE_ORDERS or order == "attack" and event.alt_pressed

# Katalogeintrag, wenn der Befehl als Kreis gezogen werden kann, sonst leer. attack meldet die Bridge als
# "icon_unit_or_map"; die Engine behandelt ihn als Flaechenbefehl.
func _area_entry(type: String) -> Dictionary:
	var entry := state.catalog.command(Commands.ACTIONS.get(type, type))
	if entry.is_empty() or entry["disabled"] or (type != "attack" and not "area" in entry["type"]) \
			or not state.selected.any(func(id): return id in entry["units"]):
		return {}
	return entry

func _meta(event: InputEvent) -> bool:
	return context() != "fokus" and (space or event is InputEventWithModifiers and event.meta_pressed)

# Wie _meta zum letzten Mausereignis; fuer Klicks, die ein Widget meldet (Minimap).
func meta_held() -> bool:
	return context() != "fokus" and (space or mouse_mods.get("meta", false))

# Mausrad: Zoom; beim Bauen mit Shift der Bauabstand (ZK "Persistent Build Spacing").
func _wheel(direction: int, strength: float, event: InputEventMouseButton) -> void:
	if placement.active() and event.shift_pressed:
		placement.change_spacing(direction)
	else:
		_zoom(pow(ZOOM_STEP, -direction * strength), event.position)

# Loslassen der linken Taste: Rahmen oder Klick, mit den Zusatztasten dieses Augenblicks.
func _release(event: InputEventMouseButton) -> void:
	pressed = false
	if box != null:
		box.hide_rect()
	if not state.can_command() and state.phase == "over":
		return
	var at := event.position
	var keep := event.ctrl_pressed or event.shift_pressed
	var picked := -1
	if boxing:
		boxing = false
		if state.is_own(press_unit) and (view.pick_own(at) == press_unit or Time.get_ticks_msec() - press_ms \
				< LEEWAY_MS and absf(at.x - press_at.x) < LEEWAY_PX and absf(at.y - press_at.y) < LEEWAY_PX):
			picked = press_unit
		else:
			var inside := view.own_in_rect(_rect(at), false)
			if not inside.is_empty():
				follow_start = false
			_choose(Selection.box(state.selected, inside, event.ctrl_pressed, event.shift_pressed), event)
			return
	else:
		picked = view.pick_own(at)
	if picked >= 0:
		follow_start = false
		var same := _of_type(_on_screen(), picked) if event.ctrl_pressed else []
		_choose(Selection.click(state.selected, picked, same, event.ctrl_pressed, event.shift_pressed), event)
	elif not keep:
		state.select([])

# Doppelklick: alle eigenen Einheiten desselben Typs im Bild, mit Ctrl auf der ganzen Karte.
func _same_type(event: InputEventMouseButton) -> void:
	var picked := view.pick_own(event.position)
	if picked < 0 or state.phase == "over":
		return
	follow_start = false
	_choose(Selection.double_click(state.selected, _of_type(_on_screen(), picked),
		_of_type(state.own_units(), picked), event.ctrl_pressed, event.shift_pressed), event)

# Neue Auswahl durch den Rangfilter von ZK.
func _choose(wanted: Array, event: InputEventWithModifiers, group := false) -> void:
	state.select(Selection.filtered(wanted, state.selected, func(id):
		return Selection.rank(state.catalog.info(state.units[id]["defid"])),
		event.ctrl_pressed, event.shift_pressed, event.alt_pressed, group))

func _on_screen() -> Array:
	return view.own_in_rect(Rect2(Vector2.ZERO, get_viewport().get_visible_rect().size), false)

func _of_type(ids: Array, like: int) -> Array:
	var def: String = state.units[like]["defid"]
	return ids.filter(func(id): return state.units[id]["defid"] == def)

# ---- Kontrollgruppen und Auswahltasten

func _group(number: int, event: InputEventKey) -> void:
	var effect := groups.press(state, number, event.ctrl_pressed, event.shift_pressed, event.alt_pressed,
		_meta(event), Time.get_ticks_msec())
	if effect.has("assign"):
		commands.group(state.selected, number, effect["assign"])
	elif effect.has("select"):
		follow_start = false
		_choose(effect["select"], event, true)
	elif effect.has("camera"):
		_approach(effect["camera"])

# selectcomm: der naechste nicht gewaehlte Commander; Shift nimmt ihn dazu, sonst faehrt die Kamera hin.
func _select_commander(add: bool) -> void:
	var list := Selection.commanders(state)
	if list.is_empty():
		return
	var id := -1
	for i in list.size():
		id = list[comm_next % list.size()]
		comm_next = (comm_next + 1) % list.size()
		if not id in state.selected:
			break
	if add:
		state.select(Selection.union(state.selected, [id]))
	else:
		state.select([id])
		_approach([id])

# selectidlecon: reihum ein untaetiger Bauer samt Kamera; Shift nimmt den dem Zeiger naechsten dazu.
func _select_idle_con(add: bool) -> void:
	var list := Selection.idle_cons(state)
	if add:
		var hit = _ground(mouse)
		var near := Vector2(hit.x, hit.z) if hit != null else state.map_size / 2.0
		var best := -1
		var distance := INF
		for id in Selection.without(list, state.selected):
			var at := state.position_of(id)
			var d := near.distance_squared_to(Vector2(at.x, at.z))
			if d < distance:
				best = id
				distance = d
		if best >= 0:
			state.select(state.selected + [best])
	elif list.is_empty():
		state.select([])
	else:
		con_next %= list.size()
		state.select([list[con_next]])
		_approach([list[con_next]])
		con_next += 1

# Gegner angreifen und reparieren wirken sofort; Fahren erst beim Loslassen (Klick oder Linie).
func _right(event: InputEventMouseButton) -> void:
	var at := event.position
	if _line_order(event) and _ground(at) != null:
		_start_drag(event, order, true)
		return
	if order != "" or placement.active():
		cancel_mode()
		return
	if state.selected.is_empty():
		return
	var target := view.pick(at)
	# Ziehen faehrt auch ueber Bewachenswertem (cmd_customformations2.lua:95-109, 182-184); ein Klick bewacht.
	if not pressed and state.can_command() and commands.context_type(target, _ground(at)) in ["move", "guard"] \
			and not commands.able("move").is_empty() and _ground(at) != null:
		_start_drag(event, "move", true)
		drag["target"] = target
		return
	_context(target, _ground(at), event.shift_pressed, _meta(event))

func _context(target: int, point, queue: bool, meta := false) -> void:
	if commands.context(target, point, queue, meta) != "":
		follow_start = false

# ---- Gesten

func _start_drag(event: InputEventMouseButton, type: String, right: bool) -> void:
	var point = _ground(event.position)
	drag = {"button": event.button_index, "right": right, "type": type, "at": event.position, "point": point,
		"target": -1, "shift": event.shift_pressed, "alt": event.alt_pressed, "ctrl": event.ctrl_pressed,
		"units": state.selected.duplicate(), "dragged": false, "moved": 0.0, "last": event.position,
		"line": [] if point == null else [point]}

func _drag_input(event: InputEvent) -> void:
	if event is InputEventKey:
		# Zusatztaste waehrend des Zugs: Vorschau der Bauplaetze folgt.
		for entry in [[KEY_SHIFT, "shift_now"], [KEY_ALT, "alt"], [KEY_CTRL, "ctrl"]]:
			if event.keycode == entry[0]:
				drag[entry[1]] = event.pressed
		return
	if event is InputEventMouseMotion:
		if not event.button_mask & (1 << (drag["button"] - 1)):
			cancel_drag()  # Loslassen ging verloren
			return
		_held_keys(event)
		_drag_to(event.position)
	elif event is InputEventMouseButton and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		if event.button_index == drag["button"]:
			if not event.pressed:
				_held_keys(event)
				_finish_drag(event.position, event.shift_pressed, _meta(event))
		elif event.pressed:  # andere Taste bricht die Linie ab
			cancel_drag()
			get_viewport().set_input_as_handled()

func _held_keys(event: InputEventWithModifiers) -> void:
	drag["shift_now"] = event.shift_pressed
	drag["alt"] = event.alt_pressed
	drag["ctrl"] = event.ctrl_pressed

func _drag_to(at: Vector2) -> void:
	drag["moved"] += at.distance_to(drag["last"])
	drag["last"] = at
	if at.distance_to(drag["at"]) > DRAG_PX:
		drag["dragged"] = true
	var point = _ground(at)
	if point != null:
		Formation.extend(drag["line"], point)

func _finish_drag(at: Vector2, shift: bool, meta: bool) -> void:
	_drag_to(at)
	var done := drag
	var end = _ground(at)
	if end != null and not done["line"].is_empty() and done["line"][-1] != end:
		done["line"].append(end)  # genau bis zum Loslassen
	var row := _row()
	var circle := _circle()
	cancel_drag()
	if not state.can_command():
		return
	if done["type"] == "build":
		# Reihe nur mit Shift; ohne Shift ein Gebaeude am Loslasspunkt.
		if not row.is_empty():
			_place_row(row, meta)
		else:
			_place(at if done["dragged"] and not shift else done["at"], shift, meta)
	elif done["type"] == "area":
		if circle.is_empty():
			_target(done["at"], shift, meta, done)
		elif commands.area(done["order"], circle["center"], circle["radius"], shift,
				{"alt": done["alt"], "ctrl": done["ctrl"], "meta": meta}) != "":
			follow_start = false
			if not shift:
				cancel_mode()
	elif done["dragged"] and Formation.length(done["line"]) >= Formation.MIN_LENGTH:
		var plan := Formation.plan(_movers(done["type"], shift), done["line"], state.map_size)
		if commands.formation(done["type"], plan, shift, done["right"], meta) > 0:
			follow_start = false
			if order != "" and not shift:
				cancel_mode()
	elif order == "":
		_context(done["target"], done["point"], done["shift"], meta)
	elif done["right"]:
		cancel_mode()
	else:
		_target(done["at"], shift, meta)

# Einheiten fuer die Zuordnung; beim Anhaengen zaehlt ihr letztes Ziel als Standort.
func _movers(type: String, queue: bool) -> Array:
	return commands.able(type).map(func(id):
		var from := state.position_of(id)
		if queue and state.orders.has(id):
			from = state.orders[id][-1]["target"]
		var unit := {"id": id, "def": "", "from": from}
		if type in LINE_ORDERS:
			# Nach Typ gruppiert und nach Rang gestaffelt nur bei Bewegungsbefehlen (ZK "spreadtypes=move");
			# die Angriffslinie verteilt alle gemeinsam.
			unit["def"] = state.units[id]["defid"]
			unit["rank"] = commands.rank(id)
		return unit)

# Bauplaetze der laufenden Geste, leer ohne gezogene Reihe (ohne Shift).
func _row() -> Array:
	if drag.is_empty() or drag["type"] != "build" or not drag["dragged"] or drag["line"].is_empty() \
			or not drag.get("shift_now", drag["shift"]):
		return []
	var end = _ground(mouse)
	return placement.line(drag["point"] if drag["point"] != null else drag["line"][0],
		end if end != null else drag["line"][-1], drag["alt"], drag["ctrl"])

# Kreis der laufenden Geste: {"center" (Druckpunkt), "radius"}, leer bei zu kurzem Mausweg.
func _circle() -> Dictionary:
	if drag.is_empty() or drag["type"] != "area" or drag["point"] == null:
		return {}
	var threshold := CIRCLE_PX * (2.0 if get_viewport().get_visible_rect().size.x > WIDE_PX else 1.0)
	var end = view.camera.ground_point(drag["last"])
	if drag["moved"] <= threshold or end == null:
		return {}
	var center: Vector3 = drag["point"]
	return {"center": center, "radius": Vector2(end.x - center.x, end.z - center.z).length()}

# Alle Plaetze anhaengen (die Reihe gibt es nur mit Shift), der Bauauftrag bleibt gewaehlt.
func _place_row(row: Array, meta: bool) -> void:
	if meta:
		_no_front_build()
		return
	for spot in row:
		if spot["valid"]:
			commands.build(placement.def, spot["position"], placement.facing, true)

func _no_front_build() -> void:
	print("Vorn einreihen beim Bauen: im Protokoll nicht moeglich, nichts gesendet")

func _show_line() -> void:
	var circle := _circle()
	if not circle.is_empty():
		view.formation.show_circle(circle["center"], circle["radius"], drag["order"], view.mark_scale())
		return
	if drag.is_empty() or drag["type"] in ["build", "area"] or not drag["dragged"] \
			or Formation.length(drag["line"]) < Formation.MIN_LENGTH:
		view.formation.clear()
		return
	var movers := _movers(drag["type"], false)
	var points: Array = []
	if movers.size() == 1:
		points = Formation.path(drag["line"])
	elif movers.size() > 1:
		var spots := Formation.rank_nodes(drag["line"],
			movers.map(func(u): return u.get("rank", Formation.DEFAULT_RANK)), state.map_size)
		for list in spots.values():
			points.append_array(list)
	view.formation.show_line(drag["line"], points, drag["type"], view.mark_scale())

func _target(at: Vector2, keep: bool, meta := false, mods := {}) -> void:
	order_at(view.pick(at), _ground(at), keep, meta, mods)

# Klick bei laufender Zielwahl auf die Einheit picked (-1: keine) am Bodenpunkt point (null: keiner), aus
# Welt und Minimap; mods: "alt", "ctrl". true: Befehl gesendet (ohne keep endet die Zielwahl).
func order_at(picked: int, point, keep: bool, meta: bool, mods := {}) -> bool:
	var sent := ""
	if not order in ORDER_ACTIONS.values():
		sent = _catalog_target(picked, point, keep,
			{"meta": meta, "alt": mods.get("alt", false), "ctrl": mods.get("ctrl", false)})
	elif order in ["attack", "repair"] and state.units.has(picked) \
			and state.units[picked]["visibility"] in (["enemy", "radar"] if order == "attack" else ["own", "ally"]):
		sent = commands.front(order, picked, keep) if meta else commands.on_unit(order, picked, keep)
	elif order != "repair" and point != null:
		sent = commands.front(order, point, keep) if meta else commands.ground(order, point, keep)
	if sent != "" and not keep:
		cancel_mode()
	return sent != ""

# Klick bei einem Flaechenbefehl aus dem Katalog: Einheit, sonst (nur reine Flaechenbefehle) Radius 0.
# Ziele, die keine Einheit sind (Wracks), kennt der Client nicht.
func _catalog_target(picked: int, point, keep: bool, options: Dictionary) -> String:
	var entry := _area_entry(order)
	if entry.is_empty():
		return ""
	if picked >= 0 and "unit" in entry["type"]:
		return commands.cmd(entry["id"], [picked], keep, options)
	if point == null or entry["type"] != "icon_area" or order in NO_ZERO_RADIUS:
		return ""
	return commands.area(order, point, 0.0, keep, options)

func _place(at: Vector2, keep: bool, meta := false) -> void:
	place_at(_ground(at), keep, meta)

# Gebaeude des laufenden Bauauftrags am Bodenpunkt, aus Welt und Minimap.
func place_at(point, keep: bool, meta := false) -> void:
	placement.aim(point)
	if not placement.has_position or not placement.valid:
		return
	if meta:
		_no_front_build()
	elif commands.build(placement.def, placement.position, placement.facing, keep) != "" and not keep:
		cancel_mode()

func _aim(at: Vector2) -> void:
	placement.aim(_ground(at))

# Bodenpunkt auf der Karte (y: Gelaende, ohne Gelaende 0) oder null.
func _ground(screen: Vector2):
	var hit = view.camera.ground_point(screen)
	if hit == null or hit.x < 0 or hit.z < 0 or hit.x > state.map_size.x or hit.z > state.map_size.y:
		return null
	return hit

func _rect(to: Vector2) -> Rect2:
	return Rect2(press_at, to - press_at).abs()

func _cursor(at: Vector2) -> void:
	var shape := Input.CURSOR_ARROW
	if order != "" or placement.active() or not drag.is_empty():
		shape = Input.CURSOR_CROSS
	elif view.pick_own(at) >= 0:
		shape = Input.CURSOR_POINTING_HAND
	elif not state.selected.is_empty():
		var id := view.pick(at)
		if id >= 0 and state.units[id]["visibility"] in ["enemy", "radar"]:
			shape = Input.CURSOR_CROSS
	Input.set_default_cursor_shape(shape)

# Gehaltene Kameratasten (sonst der Bildschirmrand), Drehen und Hoehe.
func _move_camera(delta: float) -> void:
	var pan := Vector2(_held("moveright") - _held("moveleft"), _held("moveback") - _held("moveforward"))
	if pan == Vector2.ZERO:
		pan = _edge()
	if pan != Vector2.ZERO:
		_pan(pan.normalized() * view.camera.distance_goal * PAN_SPEED * delta)
	var spin := _held("camera_turn_right") - _held("camera_turn_left")
	if spin != 0.0:
		follow_start = false
		view.camera.turn(spin * TURN_SPEED * delta)
	var lift := _held("moveup") - _held("movedown")
	if lift != 0.0:
		_zoom(pow(ZOOM_STEP, lift * ZOOM_RATE * delta), get_viewport().get_visible_rect().size / 2.0)

func _held(action: String) -> float:
	return 1.0 if keys.held(action) else 0.0

# Richtung, wenn der Zeiger am Fensterrand steht; nicht bei Texteingabe oder beim Ziehen der Karte.
func _edge() -> Vector2:
	if not hovering or panning or context() == "fokus":
		return Vector2.ZERO
	var size := get_viewport().get_visible_rect().size
	if not Rect2(Vector2.ZERO, size).has_point(mouse):
		return Vector2.ZERO  # Zug ueber den Fensterrand hinaus
	return Vector2(
		float(mouse.x >= size.x - 1.0 - EDGE_PX) - float(mouse.x <= EDGE_PX),
		float(mouse.y >= size.y - 1.0 - EDGE_PX) - float(mouse.y <= EDGE_PX))

func _pan(offset: Vector2) -> void:
	follow_start = false
	view.camera.pan(offset)

func _zoom(factor: float, screen: Vector2) -> void:
	follow_start = false
	view.camera.zoom(factor, screen)

# Auswahl (sonst erste eigene Einheit) anfahren, ohne beides: ganze Karte.
func _home() -> void:
	var list := state.selected if not state.selected.is_empty() else state.own_units().slice(0, 1)
	if list.is_empty():
		view.camera.frame_map(state.map_size)
		return
	_approach(list)

# Kamera in die Mitte der Einheiten.
func _approach(list: Array) -> void:
	follow_start = false
	var middle := Vector3.ZERO
	for id in list:
		middle += state.position_of(id)
	view.camera.approach(middle / list.size())
