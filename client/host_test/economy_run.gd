extends SceneTree
# Warnungen und Tooltip der Wirtschaftsleiste ohne Bridge (tests/test_economy.py):
# godot --headless --path client --script res://host_test/economy_run.gd
# Erwartungen aus ZK v1.14.10.3 gui_chili_economy_panel2.lua (Zeilen in widgets/economy/README.md).

const Host := preload("res://widgets/host/host.gd")
const WorldState := preload("res://state/world_state.gd")
const WorldView := preload("res://view/world_view.gd")
const Controls := preload("res://input/controls.gd")
const Commands := preload("res://state/commands.gd")
const Style := preload("res://widgets/shared/style.gd")

var world: WorldState
var panel: Control
var Rules: GDScript  # Regeln des geladenen Widgets (W3: der Test kennt nur den Host)
var checks := 0
var draws := 0          # Zeichnungen der Leiste
var world_clicks := 0   # Mausklicks, die an der Oberflaeche vorbei in die Welt gehen
var failed := false
var finished := false  # ein Skriptfehler bricht einen Teil ab, ohne dass eine Pruefung scheitert

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, text: String) -> void:
	checks += 1
	print("ECONOMY %s: %s" % ["ok" if ok else "FAIL", text])
	failed = failed or not ok

# Steht fuer die Welt: sieht nur Mausklicks, die keine Flaeche abfaengt.
class Probe extends Node:
	var seen: Callable

	func _unhandled_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			seen.call()

# Wie host_test/minimap_run.gd: echter Host mit Zustand, Eingabe und Szene.
func _setup() -> Node:
	world = WorldState.new()
	var view := WorldView.new()
	var controls := Controls.new()
	var commands := Commands.new(world)
	commands.send = func(_msg): return true
	var host := Host.new()
	var hud := CanvasLayer.new()
	controls.keys = host.keys
	for node in [view, controls, host, hud]:
		root.add_child(node)
	view.setup(world)
	controls.setup(world, view, commands)
	host.setup({"state": world, "controls": controls, "commands": commands, "hud": hud, "view": view, "pictures": null})
	host.load_all()
	for node in [hud, controls, view]:
		host.tree_exited.connect(node.queue_free)
	return host

# Meldung der Wirtschaft ueber den Zustand an das Widget.
func _show(values: Dictionary) -> void:
	world.economy = values
	world.economy_changed.emit()

func _r(current: float, storage: float, income: float, pull: float, expense := -1.0) -> Dictionary:
	return {"current": current, "storage": storage, "income": income, "pull": pull,
		"expense": pull if expense < 0.0 else expense}

func _calm_metal() -> Dictionary:
	return _r(100, 500, 4, 5)

func _calm_energy() -> Dictionary:
	return _r(300, 500, 6, 5)

func _metal(current: float, storage := 500.0, income := 6.0, pull := 5.0) -> Dictionary:
	return Rules.judge(_r(current, storage, income, pull), _calm_energy())

func _energy(current: float, storage := 500.0, income := 6.0, pull := 5.0) -> Dictionary:
	return Rules.judge(_calm_metal(), _r(current, storage, income, pull))

func _run() -> void:
	var host := _setup()
	await _frames()
	_check(host.errors.is_empty() and host.widget("economy") != null, "Widget geladen: %s" % [host.errors])
	if failed:
		quit(1)
		return
	panel = host.widget("economy").panel
	Rules = panel.get_script().get_script_constant_map()["Rules"]
	_metal_rules()
	_energy_rules()
	_no_storage()
	_blink_and_text()
	await _panel()
	host.free()
	await _frames()
	_check(finished, "alle Teile durchgelaufen")
	if not failed:
		print("ECONOMY OK: %d Pruefungen" % checks)
	quit(1 if failed else 0)

func _metal_rules() -> void:
	var calm: Dictionary = Rules.judge(_calm_metal(), _calm_energy())
	_check(calm["warning"] == "" and calm["blink_metal"] == Rules.OFF and calm["blink_energy"] == Rules.OFF
		and not calm["no_metal"] and not calm["no_energy"], "ruhige Lage")
	# 90 % von 500 = 450: Warnung erst darueber, Blinken schon ab der Schwelle, schnell ab voll.
	_check(_metal(449)["warning"] == "" and _metal(449)["blink_metal"] == Rules.OFF, "Metall 449: nichts")
	_check(_metal(450)["warning"] == "" and _metal(450)["blink_metal"] == Rules.SLOW, "Metall 450: nur Blinken")
	_check(_metal(451)["warning"] == "metal" and _metal(451)["blink_metal"] == Rules.SLOW, "Metall 451: Warnung")
	_check(_metal(499)["blink_metal"] == Rules.SLOW, "Metall 499: langsam")
	_check(_metal(500)["blink_metal"] == Rules.FAST and _metal(501)["blink_metal"] == Rules.FAST, "Metall voll: schnell")
	_check(_metal(500, 500, 5, 5)["warning"] == "" and _metal(500, 500, 5, 5)["blink_metal"] == Rules.OFF,
		"Metall voll ohne Ueberschuss: nichts")
	_check(_metal(500, 500, 4.9, 5)["warning"] == "", "Metall voll mit Mangel: nichts")
	# Saldo zaehlt den Bedarf, nicht den Verbrauch.
	var short: Dictionary = Rules.judge(_r(500, 500, 6, 7, 5), _calm_energy())
	_check(short["warning"] == "" and short["blink_metal"] == Rules.OFF, "Bedarf ueber Einkommen: kein Ueberschuss")
	var bare := {"current": 480.0, "storage": 500.0, "income": 6.0, "expense": 5.0}
	for pull in [null, "5", NAN, INF]:
		var r := bare.duplicate()
		if pull != null:
			r["pull"] = pull
		_check(Rules.pull(r) == 5.0 and Rules.judge(r, _calm_energy())["warning"] == "metal",
			"ungueltiger Bedarf %s: Verbrauch zaehlt" % [pull])
	_check(Rules.pull(bare.merged({"pull": 7})) == 7.0, "ganzzahliger Bedarf")

func _energy_rules() -> void:
	# 10 % von 500 = 50: Warnung darunter, Blinken bis einschliesslich; schnell nur mit negativem Saldo.
	_check(_energy(49)["warning"] == "energy" and _energy(49)["blink_energy"] == Rules.SLOW, "Energie 49: Warnung")
	_check(_energy(50)["warning"] == "" and _energy(50)["blink_energy"] == Rules.SLOW, "Energie 50: nur Blinken")
	_check(_energy(51)["warning"] == "" and _energy(51)["blink_energy"] == Rules.OFF, "Energie 51: nichts")
	_check(_energy(40, 500, 4, 5)["blink_energy"] == Rules.FAST, "Energie knapp und fallend: schnell")
	_check(_energy(40, 500, 5, 5)["blink_energy"] == Rules.SLOW, "Energie knapp, Saldo null: langsam")
	_check(_energy(0)["warning"] == "energy", "Energie leer")
	_check(_energy(999, 20000)["blink_energy"] == Rules.SLOW and _energy(1000, 20000)["blink_energy"] == Rules.OFF
		and _energy(1000, 20000)["warning"] == "energy", "Blinken nur unter 1000, Warnung auch darueber")
	var both: Dictionary = Rules.judge(_r(480, 500, 6, 5), _r(10, 500, 4, 5))
	_check(both["warning"] == "energy" and both["blink_metal"] == Rules.SLOW and both["blink_energy"] == Rules.FAST,
		"beides: nur das Energieschild, beide Balken blinken")
	# Schnell oder langsam entscheidet der Bedarf, nicht der Verbrauch.
	_check(Rules.judge(_calm_metal(), _r(40, 500, 5, 6, 4))["blink_energy"] == Rules.FAST,
		"Bedarf ueber, Verbrauch unter Einkommen: schnell")
	_check(Rules.judge(_calm_metal(), _r(40, 500, 5, 4, 6))["blink_energy"] == Rules.SLOW,
		"Bedarf unter, Verbrauch ueber Einkommen: langsam")
	_check(_energy(-1)["blink_energy"] == Rules.OFF and _energy(-1)["warning"] == "energy",
		"negativer Vorrat: Warnung ohne Blinken")

func _no_storage() -> void:
	var metal: Dictionary = _metal(0, 0)
	_check(metal["no_metal"] and metal["warning"] == "metal" and metal["flash_metal"]
		and metal["blink_metal"] == Rules.OFF, "kein Metalllager mit Ueberschuss")
	_check(_metal(0, 1)["no_metal"] and not _metal(0, 2)["no_metal"], "kein Lager bis Speicher 1")
	var idle: Dictionary = _metal(0, 0, 5, 5)
	_check(idle["no_metal"] and idle["warning"] == "" and not idle["flash_metal"], "kein Metalllager ohne Ueberschuss")
	# Energiewarnung ohne Lager: Energieeinkommen unter Metalleinkommen (4), ausser Metall warnt.
	var low: Dictionary = _energy(0, 0, 3, 3)
	_check(low["no_energy"] and low["warning"] == "energy" and low["blink_energy"] == Rules.OFF,
		"ohne Energielager unter Metalleinkommen")
	_check(_energy(0, 0, 4, 3)["warning"] == "", "ohne Energielager gleich Metalleinkommen")
	var full: Dictionary = Rules.judge(_r(490, 500, 4, 3), _r(0, 0, 3, 3))
	_check(full["warning"] == "metal", "Metallwarnung geht der Energiewarnung ohne Lager vor")
	# Pulsierende Linie (NoStorageEnergyStall), Metall: Einkommen 4, Bedarf 5.
	_check(not _energy(0, 0, 5, 5)["flash_energy"], "Energie gedeckt: Linie ruhig")
	_check(Rules.judge(_r(1, 500, 5, 5), _r(0, 0, 4, 5))["flash_energy"], "Metall gedeckt, Energie fehlt")
	# Beide fehlen: pulsiert, wenn Energie zu groesserem Anteil gedeckt ist als Metall.
	_check(_energy(0, 0, 4.5, 5)["flash_energy"], "Energie zu 90 %, Metall zu 80 %: pulsiert")
	_check(not _energy(0, 0, 4, 5)["flash_energy"], "beide zu 80 %: ruhig")
	_check(not _energy(0, 0, 3, 5)["flash_energy"], "Energie zu 60 %, Metall zu 80 %: ruhig")
	# Ohne Bedarf gilt ein Rohstoff als gedeckt.
	_check(not _energy(0, 0, 0, 0)["flash_energy"], "ohne Energiebedarf: ruhig")
	_check(Rules.judge(_r(1, 500, 0, 0), _r(0, 0, 0, 5))["flash_energy"], "ohne Metallbedarf, Energie fehlt")
	_check(not Rules.judge(_r(1, 500, 0, 5), _r(0, 0, 0, 5))["flash_energy"], "beide ohne Einkommen: ruhig")
	_check(not _energy(100, 500, 3, 5)["flash_energy"], "mit Energielager pulsiert keine Linie")
	# Auch die Linie rechnet mit dem Bedarf: Verbrauch gedeckt, Bedarf nicht, und umgekehrt.
	_check(Rules.judge(_r(1, 500, 5, 5), _r(0, 0, 4, 5, 3))["flash_energy"], "Energiebedarf fehlt trotz gedecktem Verbrauch")
	_check(not Rules.judge(_r(1, 500, 5, 5), _r(0, 0, 4, 3, 5))["flash_energy"], "Energiebedarf gedeckt, Verbrauch nicht")
	_check(not Rules.judge(_r(1, 500, 4, 5, 3), _r(0, 0, 3, 5))["flash_energy"], "Metallbedarf fehlt trotz gedecktem Verbrauch")

func _blink_and_text() -> void:
	var wave := [0.05, 0.23, 0.41, 0.59, 0.77, 0.95, 0.95, 0.77, 0.59, 0.41, 0.23, 0.05]
	var slow := range(24).map(func(i): return Rules.glow(Rules.SLOW, i))
	_check(_same(slow, wave + wave), "langsames Blinken, Periode 12: %s" % [slow])
	wave = [0.2, 7.0 / 15.0, 11.0 / 15.0, 1.0, 1.0, 11.0 / 15.0, 7.0 / 15.0, 0.2]
	var fast := range(24).map(func(i): return Rules.glow(Rules.FAST, i))
	_check(_same(fast, wave + wave + wave), "schnelles Blinken, Periode 8: %s" % [fast])
	wave = [0.0, 0.2, 0.4, 0.6, 0.8, 1.0, 1.0, 0.8, 0.6, 0.4, 0.2, 0.0]
	var line := range(24).map(func(i): return Rules.line_glow(i))
	_check(_same(line, wave + wave), "Linie, Periode 12: %s" % [line])
	_check(Rules.glow(Rules.OFF, 3) == 0.0, "aus")
	var shown := [0.0, 0.049, 0.05, 99.9, 100.0, 999.4, 999.5, 9999.0, 10000.0, 100000.0].map(
		func(v): return Rules.amount(v, "+"))
	_check(shown == ["0", "0", "+0.1", "+99.9", "+100", "+999", "+1.00k", "+10.00k", "+10.0k", "+100k"],
		"Kurzschreibweise: %s" % [shown])
	_check(Rules.amount(-3.0, "−") == "−3.0", "Vorzeichen kommt vom Aufrufer")
	var metal: String = Rules.tooltip("metal", _r(212.5, 500, 4.2, 5.0, 3.1))
	_check(metal == "Metall (eigen)\nEinkommen: +4.2\nNötig: −5.0\nBauarbeiten: −3.1\nGelagert: 212 / 500",
		"Tooltip Metall: " + metal)
	var energy: String = Rules.tooltip("energy", _r(0, 0, 6, 6.5, 4.8))
	_check(energy == "Energie (eigen)\nEinkommen: +6.0\nNötig: −6.5\nAusgaben: −4.8\nKein Lager",
		"Tooltip Energie ohne Lager: " + energy)

func _same(got: Array, wanted: Array) -> bool:
	return got.size() == wanted.size() and range(got.size()).all(func(i): return absf(got[i] - wanted[i]) < 1e-6)

func _frames(count := 3) -> void:
	for i in count:
		await process_frame

# Zeichnet neu und prueft, dass dabei eine Flaeche in dieser Farbe angelegt wurde (StyleBox-Cache in style.gd).
func _drawn(color: Color, text: String) -> void:
	Style.boxes.clear()
	panel.queue_redraw()
	await _frames()
	_check(Style.boxes.keys().any(func(k): return k.begins_with(color.to_html() + " ")), text)

# Echter Mausklick durch den Viewport; gezaehlt wird, was keine Flaeche abfaengt.
func _click(at: Vector2) -> int:
	var before := world_clicks
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_RIGHT
		event.pressed = down
		event.position = at
		event.global_position = at
		root.push_input(event, true)
	await _frames()
	return world_clicks - before

func _clicks() -> void:
	var probe := Probe.new()
	probe.seen = func(): world_clicks += 1
	root.add_child(probe)
	panel.set_process(true)  # setzt die Leiste an ihren Platz
	await _frames()
	panel.set_process(false)
	var bar: Rect2 = panel.get_global_rect()
	var plate: Rect2 = panel.note.get_global_rect()
	_check(panel.note.is_visible_in_tree() and plate.has_area() and not bar.intersects(plate), "Schild neben der Leiste")
	_check(await _click(bar.get_center()) == 0, "Klick auf die Leiste bleibt dort")
	for x in [8.0, plate.size.x / 2.0, plate.size.x - 8.0]:
		var at := plate.position + Vector2(x, plate.size.y / 2.0)
		_check(await _click(at) == 2, "Klick durch das Warnschild in die Welt bei %s" % at)
	probe.queue_free()

func _panel() -> void:
	panel.set_process(false)
	panel.draw.connect(func(): draws += 1)
	_show({})
	await _frames()
	_check(not panel.visible and not panel.note.visible and not panel.blinking()
		and panel._get_tooltip(Vector2(100, 10)) == "", "ohne Werte unsichtbar")
	_show({"metal": _r(480, 500, 6, 5), "energy": _calm_energy()})
	await _frames()
	var note: Control = panel.note
	_check(note.visible and note.kind == "metal" and note.position == Vector2(0, panel.size.y + 4),
		"Metallschild links unter der Leiste")
	_check(note.size.x < panel.size.x / 2.0 - 60.0, "Mitte frei fuer die Hinweiszeile: %s" % note.size)
	_check(panel.theme == Style.tooltip_theme(), "Tooltip im Glas-Stil")
	var upper: String = panel._get_tooltip(Vector2(100, 29))
	var lower: String = panel._get_tooltip(Vector2(100, 30))
	_check(upper.begins_with("Metall") and lower.begins_with("Energie"), "Tooltip je Zeile, Grenze bei 30")
	_check(upper.ends_with("\nMehr Bauleistung einsetzen.") and not lower.contains("Mehr "),
		"Rat nur in der Metallzeile")
	_check(panel.blinking(), "blinkt")
	panel.step = 0
	panel.clock = 0.0
	var pale: Color = panel.metal_color()
	panel.advance(0.059)
	_check(panel.step == 0, "vor 0,06 s kein Schritt")
	var before := draws
	panel.advance(0.002)
	await _frames()
	_check(panel.step == 1 and panel.metal_color() != pale, "Schritt aendert die Farbe")
	_check(draws > before, "Blinkschritt zeichnet neu")
	await _drawn(panel.metal_color(), "Metallbalken in der Blinkfarbe gezeichnet")
	panel.advance(Rules.STEP * 23 + 0.001)
	_check(panel.step == 0, "Periode 24")
	_show({"metal": _calm_metal(), "energy": _r(10, 500, 4, 5)})
	await _frames()
	_check(note.kind == "energy" and note.visible
		and is_equal_approx(note.position.x + note.size.x, panel.size.x), "Energieschild rechts")
	_check(panel._get_tooltip(Vector2(100, 30)).ends_with("\nMehr Kraftwerke bauen.")
		and not panel._get_tooltip(Vector2(100, 29)).contains("Mehr "), "Rat nur in der Energiezeile")
	_check(panel.state["blink_metal"] == Rules.OFF and panel.state["blink_energy"] == Rules.FAST and panel.blinking(),
		"nur der Energiebalken blinkt")
	panel.step = 1
	await _drawn(Color(Style.BAD, Rules.glow(Rules.FAST, 1)), "Warnfarbe ueber dem Energiebalken gezeichnet")
	_check(note.position.x > panel.size.x / 2.0 + 60.0, "Mitte frei auch rechts")
	_check(panel.metal_color() == Style.METAL, "Metallbalken wieder ruhig")
	_show({"metal": _r(0, 0, 6, 5), "energy": _r(0, 0, 3, 5)})
	await _frames()
	_check(panel.blinking() and panel.state["no_metal"] and panel.state["flash_energy"], "kein Lager blinkt")
	panel.step = 0
	var dim: Color = panel.line_color(true)
	panel.step = 5
	_check(dim == Style.DIM and panel.line_color(true) == Style.BAD and panel.line_color(false) == Style.DIM,
		"Linie pulsiert nur mit flash")
	_show({"metal": _r(0, 0, 6, 5), "energy": _calm_energy()})
	_check(panel.state["flash_metal"] and not panel.state["flash_energy"] and panel.blinking(),
		"nur die Metalllinie blinkt")
	_show({"metal": _calm_metal(), "energy": _r(0, 0, 4.5, 5)})
	_check(panel.state["flash_energy"] and not panel.state["flash_metal"] and panel.blinking(),
		"nur die Energielinie blinkt")
	_show({"metal": _calm_metal(), "energy": _calm_energy()})
	await _frames()
	_check(not note.visible and not panel.blinking(), "Warnung verschwindet")
	_check(not panel._get_tooltip(Vector2(100, 29)).contains("Mehr "), "ohne Warnung kein Rat")
	_show({"metal": _r(480, 500, 6, 5), "energy": _calm_energy()})
	_check(note.visible and note.kind == "metal", "Warnung kommt wieder")
	await _clicks()
	panel.step = 0
	panel.clock = 0.0
	panel.set_process(true)
	await create_timer(0.2).timeout
	_check(panel.step > 0, "der Bildtakt treibt das Blinken: Schritt %d" % panel.step)
	_check(panel.fill({"current": 120, "storage": 500}) == 0.24, "Fuellstand bei ganzen Zahlen")
	_show({})
	_check(not panel.visible and not note.is_visible_in_tree(), "ohne Werte auch das Schild weg")
	finished = true
