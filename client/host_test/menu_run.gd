extends SceneTree
# Menueknopf, Esc-Menue, Beenden, "Maus festhalten", Beenden im Endbildschirm und "Minimap rechts" mit echten
# Widgets, Eingabe (input/controls.gd) und Tastendruecken durch das Fenster, ohne Bridge (tests/test_menu.py):
# godot --headless --path client --script res://host_test/menu_run.gd [-- --quit=confirm|force|end]
# Mit --quit endet der Lauf ueber den genannten Weg (Rueckfrage, Ctrl+Shift+Escape, Endbildschirm);
# "MENU Ende" meldet das Ende der Hauptschleife. "-- --render=<Ordner>" (braucht Grafik) speichert Bilder.

const Host := preload("res://widgets/host/host.gd")
const WorldState := preload("res://state/world_state.gd")
const WorldView := preload("res://view/world_view.gd")
const Commands := preload("res://state/commands.gd")
const Controls := preload("res://input/controls.gd")
const SIZE := Vector2(6144, 4096)
const GRAB := "maus_festhalten"

var checks := 0
var failed := false
var finished := false  # ein Skriptfehler bricht ab, ohne dass eine Pruefung scheitert
var world: WorldState
var view: WorldView
var controls: Controls
var host: Host
var menu: Node

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, text: String) -> void:
	checks += 1
	print("MENU %s: %s" % ["ok" if ok else "FAIL", text])
	failed = failed or not ok

func _finalize() -> void:
	print("MENU Ende")

func _frames(count := 3) -> void:
	for i in count:
		await process_frame

func _argument(name: String) -> String:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with(name + "="):
			return argument.substr(name.length() + 1)
	return ""

func _run() -> void:
	for name in ["keys.cfg", "widgets.cfg"]:
		DirAccess.remove_absolute("user://" + name)
	_setup()
	await _frames()
	menu = host.widget("menu")
	if menu == null:
		_check(false, "Widget menu geladen: %s" % [host.errors])
		quit(1)
		return
	var way := _argument("--quit")
	if way != "":
		await _quit_by(way)
		return
	if _argument("--render") != "":
		await _render(_argument("--render"))
	else:
		await _test()
	_check(finished, "alle Teile durchgelaufen")
	host.queue_free()
	await _frames()
	if not failed:
		print("MENU OK: %d Pruefungen" % checks)
	quit(1 if failed else 0)

func _setup() -> void:
	world = WorldState.new()
	view = WorldView.new()
	controls = Controls.new()
	var commands := Commands.new(world)
	commands.send = func(_msg): return true
	host = Host.new()
	var hud := CanvasLayer.new()
	controls.keys = host.keys
	for node in [view, controls, host, hud]:
		root.add_child(node)
	view.setup(world)
	controls.setup(world, view, commands)
	host.setup({"state": world, "controls": controls, "commands": commands, "hud": hud, "view": view, "pictures": null})
	host.load_all()
	_check(host.errors.is_empty(), "Widgets ohne Ladefehler: %s" % [host.errors])
	for node in [hud, controls, view]:
		host.tree_exited.connect(node.queue_free)

# Laufendes Gefecht mit Karte, einem Bauarbeiter je Typ und Gegner.
func _game(types := 1) -> void:
	world.phase = "running"
	world.set_map(SIZE, "Pruefkarte")
	var units := {"solar": {"footprint": [64, 64]}}
	for i in types:
		units["bauer%d" % i] = {"mobile": true, "builder": true, "build_options": ["solar"],
			"orders": ["move", "fight", "patrol", "attack", "stop", "repair"]}
	world.catalog.load_catalog({"units": units})
	for i in types:
		world.apply_unit({"id": i + 1, "defid": "bauer%d" % i, "team": 0, "visibility": "own", "dir": 0.0,
			"pos": Vector3(1000 + 200 * i, 0, 1000)})
	world.game_changed.emit()

func _key(code: Key, ctrl := false, shift := false) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.keycode = code
		e.physical_keycode = code
		e.ctrl_pressed = ctrl
		e.shift_pressed = shift
		e.pressed = down
		root.push_input(e, true)
	await _frames()

func _click(control: Control, button := MOUSE_BUTTON_LEFT) -> void:
	var at: Vector2 = control.get_global_transform_with_canvas() * (control.size / 2.0)
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.position = at
		e.global_position = at
		e.button_index = button
		e.button_mask = (1 << (button - 1)) if down else 0
		e.pressed = down
		root.push_input(e, true)
	await _frames()

func _page(page: String, text: String) -> void:
	_check(menu.page == page and menu.panel.card.visible == (page != ""), "%s: Menue '%s' (ist '%s')"
		% [text, page, menu.page])

func _rect(control: Control) -> Rect2:
	return control.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, control.size)

func _quit_by(way: String) -> void:
	_game()
	await _frames()
	match way:
		"confirm":
			await _key(KEY_F10)
			await _click(menu.panel.tiles["quit"])
			_page("confirm", "Rueckfrage vor dem Beenden")
			print("MENU beende")
			await _click(menu.panel.tiles["yes"])
		"force":
			print("MENU beende")
			await _key(KEY_ESCAPE, true, true)
		"end":
			world.phase = "over"
			world.game_changed.emit()
			await _frames(40)
			var end: Control = host.widget("game_end").panel
			_check(end.visible and end.button.visible, "Endbildschirm mit Knopf")
			print("MENU beende")
			await _click(end.button)
	await _frames(30)
	_check(false, "Client laeuft nach Beenden (%s) weiter" % way)
	quit(1)

func _test() -> void:
	_check(menu.panel.button.visible, "Knopf auch ohne Spiel")
	_game()
	await _frames()
	# Leiste: Knopf rechts oben, links davon Uhr (main.tscn) und Pause, ohne Ueberdeckung
	var button := _rect(menu.panel.button)
	var chip := _rect(host.widget("pause").panel.chip)
	_check(button.end.x == root.get_visible_rect().size.x - 8 and button.position.y == 8, "Knopf in der Ecke %s" % button)
	var scene: SceneState = load("res://main.tscn").get_state()
	var clock := Rect2()
	for node in scene.get_node_count():
		if scene.get_node_name(node) == "Chip":
			var values := {}
			for i in scene.get_node_property_count(node):
				values[scene.get_node_property_name(node, i)] = scene.get_node_property_value(node, i)
			var width: float = root.get_visible_rect().size.x
			clock = Rect2(width + values["offset_left"], values["offset_top"],
				values["offset_right"] - values["offset_left"], values["offset_bottom"] - values["offset_top"])
	_check(clock.has_area() and not clock.intersects(button) and not clock.intersects(chip) \
		and chip.end.x <= clock.position.x and clock.end.x <= button.position.x,
		"Pause, Uhr, Knopf nebeneinander: %s %s %s" % [chip, clock, button])
	# Knopf, Kacheln, Rueckfrage
	_page("", "Start")
	await _click(menu.panel.button, MOUSE_BUTTON_RIGHT)
	_page("", "Rechtsklick auf den Knopf")
	await _click(menu.panel.button)
	_page("menu", "Knopf oeffnet")
	await _click(menu.panel.button)
	_page("", "Knopf schliesst")
	await _click(menu.panel.button)
	await _click(menu.panel.tiles["resume"])
	_page("", "Weiterspielen")
	await _click(menu.panel.button)
	await _click(menu.panel.tiles["quit"])
	_page("confirm", "Beenden fragt nach")
	await _click(menu.panel.tiles["no"])
	_page("", "Nein")
	# Escape ohne etwas abzubrechen
	await _key(KEY_ESCAPE)
	_page("menu", "Escape ohne Auswahl oeffnet")
	await _key(KEY_ESCAPE)
	_page("", "Escape schliesst")
	await _key(KEY_ESCAPE)
	await _click(menu.panel.tiles["quit"])
	await _key(KEY_ESCAPE)
	_page("", "Escape in der Rueckfrage heisst Nein")
	# Auswahl aufheben geht vor
	world.select([1])
	await _key(KEY_ESCAPE)
	_page("", "Escape mit Auswahl")
	_check(world.selected.is_empty(), "... hebt die Auswahl auf")
	await _key(KEY_ESCAPE)
	_page("menu", "naechstes Escape oeffnet")
	await _key(KEY_ESCAPE)
	# Befehl und Platzierung abbrechen geht vor, auch bei offenem Menue
	for open in [false, true]:
		for mode in ["order", "build"]:
			world.select([1])
			if open:
				await _key(KEY_F10)
			if mode == "order":
				controls.start_order("fight")
			else:
				controls.start_build("solar")
			_check(controls.order != "" or controls.placement.active(), "Modus %s an" % mode)
			await _key(KEY_ESCAPE)
			_check(controls.order == "" and not controls.placement.active() and world.selected == [1],
				"Escape bricht %s ab, Auswahl bleibt" % mode)
			_page("menu" if open else "", "... Menue unveraendert")
			if open:
				await _key(KEY_ESCAPE)
				_page("", "dann schliesst Escape das Menue")
				_check(world.selected == [1], "... Auswahl bleibt")
			world.select([])
	# F10 und Shift+Escape (ZK), mit Auswahl
	world.select([1])
	for press in [[KEY_F10, false], [KEY_ESCAPE, true]]:
		await _key(press[0], false, press[1])
		_page("menu", "Taste %s oeffnet" % OS.get_keycode_string(press[0]))
		await _key(press[0], false, press[1])
		_page("", "... und schliesst")
	_check(world.selected == [1], "Auswahl unveraendert")
	_check("F10" in menu.panel.button.tooltip_text, "Hinweis nennt die Taste: %s" % menu.panel.button.tooltip_text)
	world.select([])
	_keys_checks()
	await _grab_checks()
	await _corner_checks()
	finished = true

# Nur "cancel" mit Any+ darf unter einer genauen Taste liegen.
func _keys_checks() -> void:
	var keys = host.keys
	_check(keys.define("x.a", ["Escape"], "global") != "", "zweites Escape: doppelt")
	_check(keys.define("x.b", ["Any+F10"], "global") != "", "Any+ ueber fremder genauer Taste: doppelt")
	_check(keys.rebind("cancel", ["Escape"]) != "", "genaues Escape fuer cancel: doppelt")
	_check(keys.rebind("cancel", ["Any+Escape", "Y"]) == "" and keys.reset("cancel") == "", "cancel umbelegen, zurueck")
	_check(keys.rebind("menu.escape", []) == "" and keys.reset("menu.escape") == "", "menu.escape ab und zurueck")
	_check(keys.rebind("menu.toggle", ["Escape"]) != "", "menu.toggle auf Escape: doppelt")
	_check(keys.rebind("cancel", ["Any+F10"]) != "", "Any+ ueber genauer Taste nur fuer das alte Escape-Paar")

func _grab_checks() -> void:
	_check(menu.api.setting(GRAB) == true, "Maus festhalten: Standard an (ZK)")
	var headless := DisplayServer.get_name() == "headless"
	var held := func(on: bool) -> bool:
		return headless or Input.mouse_mode == (Input.MOUSE_MODE_CONFINED if on else Input.MOUSE_MODE_VISIBLE)
	_check(held.call(true), "Zeiger festgehalten (%s)" % Input.mouse_mode)
	await _key(KEY_F10)
	_check(menu.panel.tiles["grab"].active, "Kachel zeigt an")
	await _click(menu.panel.tiles["grab"])
	_page("menu", "Umschalten laesst das Menue offen")
	_check(menu.api.setting(GRAB) == false and not menu.panel.tiles["grab"].active and held.call(false), "aus")
	var file := ConfigFile.new()
	_check(file.load(host.settings.path) == OK and file.get_value("menu", GRAB, null) == false, "gespeichert")
	host.stop("menu")
	host.start("menu")
	menu = host.widget("menu")
	_check(menu.api.setting(GRAB) == false and held.call(false), "Neustart: bleibt aus")
	_check(host.settings.set_value("menu", GRAB, true) == "" and held.call(true), "Einstellungsspeicher wirkt sofort")
	host.stop("menu")
	_check(held.call(false), "Widget aus: Zeiger frei")
	_check(not host.keys.actions.has("menu.escape"), "... Tasten abgemeldet")
	world.select([1])
	await _key(KEY_ESCAPE)
	_check(world.selected.is_empty(), "ohne Widget: Escape hebt Auswahl auf wie vorher")
	host.start("menu")
	menu = host.widget("menu")
	world.select([1])
	await _key(KEY_ESCAPE)
	_page("", "Neustart ohne Auswahlwechsel")
	_check(world.selected.is_empty(), "... Escape hebt Auswahl auf")
	world.select([1])
	host.stop("menu")
	host.start("menu")
	menu = host.widget("menu")
	await _key(KEY_ESCAPE)
	_page("", "Start mit Auswahl: Escape gehoert der Auswahl")
	_check(world.selected.is_empty(), "... aufgehoben")

func _corner_checks() -> void:
	host.stop("minimap")
	world.catalog.load_catalog({"units": {}})
	_game(10)
	host.start("minimap")
	var map: Node = host.widget("minimap")
	var selection: Control = host.widget("selection").panel
	await _frames()
	var room := root.get_visible_rect().size
	_check(map.api.setting("rechts") == false and map.panel.position == Vector2(8, 8) \
		and map.api.menu.corner == 0.0, "Minimap Standard links oben")
	await _click(map.side_switch)
	var at := _rect(map.panel)
	_check(map.api.setting("rechts") == true and at.end == room - Vector2(8, 8), "Knopf: unten rechts %s" % at)
	for switch in [map.fog_switch, map.side_switch]:
		var area := _rect(switch)
		_check(area.end.x <= at.position.x and area.position.y >= at.position.y and area.end.y <= at.end.y,
			"Knopf links neben der Karte %s" % area)
	for types in [1, 3, 10]:
		world.select(range(1, types + 1))
		await _frames()
		var shown := _rect(selection)
		_check(selection.visible and not shown.intersects(at) and not shown.intersects(_rect(map.side_switch)) \
			and is_equal_approx(shown.end.y, room.y - 8), "Auswahlfenster (%d Typen) frei: %s" % [types, shown])
	_check(selection.scale.x < 1.0, "10 Typen: verkleinert %s" % selection.scale)
	world.set_map(Vector2(4096, 8192), "Hochkarte")
	await _frames()
	_check(_rect(map.panel).end == room - Vector2(8, 8), "neue Kartengroesse: bleibt in der Ecke")
	world.set_map(SIZE, "Pruefkarte")
	var file := ConfigFile.new()
	_check(file.load(host.settings.path) == OK and file.get_value("minimap", "rechts", null) == true, "gespeichert")
	host.stop("minimap")
	await _frames()
	_check(selection.scale == Vector2.ONE, "ohne Minimap wieder volle Groesse")
	host.start("minimap")
	map = host.widget("minimap")
	await _frames()
	_check(_rect(map.panel).end == room - Vector2(8, 8) and selection.scale.x < 1.0, "Neustart: rechts")
	await _click(map.side_switch)
	_check(map.panel.position == Vector2(8, 8) and map.side_switch.position.x > map.panel.size.x \
		and map.api.menu.corner == 0.0 and selection.scale == Vector2.ONE, "zurueck nach links")
	world.select([])

# Bilder fuer die Belege: Leiste und Menue, Rueckfrage, Endbildschirm, Minimap rechts.
func _render(folder: String) -> void:
	_game(10)
	var save := func(name: String):
		await _frames(30)
		_check(root.get_texture().get_image().save_png(folder.path_join(name + ".png")) == OK, "Bild " + name)
	await _key(KEY_F10)
	_check(Input.mouse_mode == Input.MOUSE_MODE_CONFINED, "mit Anzeige: Zeiger festgehalten (%s)" % Input.mouse_mode)
	await save.call("harness-menue")
	await _click(menu.panel.tiles["grab"])
	_check(Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "mit Anzeige: Zeiger frei")
	await _click(menu.panel.tiles["quit"])
	await save.call("harness-rueckfrage")
	await _key(KEY_ESCAPE)
	host.settings.set_value("minimap", "rechts", true)
	world.select(range(1, 11))
	await save.call("harness-minimap-rechts")
	world.select([])
	world.phase = "over"
	world.game_changed.emit()
	await _frames(40)
	await save.call("harness-ende")
	finished = true
