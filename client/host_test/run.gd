extends SceneTree
# Widget-Host, Einstellungsspeicher und Tastenbelegung ohne Bridge (tests/test_client.py, test_host):
# godot --headless --path client --script res://host_test/run.gd
# Pruefwidgets: widgets/ (gueltig), broken/ (Ladefehler). Erwartete Tasten stammen aus ZK zk_keys.lua.

const Keys := preload("res://widgets/host/keys.gd")
const Settings := preload("res://widgets/host/settings.gd")
const Manifest := preload("res://widgets/host/manifest.gd")
const Host := preload("res://widgets/host/host.gd")
const WorldState := preload("res://state/world_state.gd")
const Stub := preload("res://host_test/stub_controls.gd")
const WIDGETS := "res://host_test/widgets"
const ZK := {
	"rawmove": ["M"], "fight": ["A"], "patrol": ["P"], "attack": ["F"], "repair": ["R"], "stop": ["S"],
	"buildfacing_inc": ["Any+Insert", "[", "Shift+["], "buildfacing_dec": ["Any+Delete", "]", "Shift+]"],
	"toggleoverview": ["Ctrl+Tab"], "moveforward": ["Any+Up"], "moveback": ["Any+Down"], "moveleft": ["Any+Left"],
	"moveright": ["Any+Right"], "moveup": ["Any+PageUp"], "movedown": ["Any+PageDown"],
}

var checks := 0
var failed := false
var finished := false  # ein Skriptfehler bricht _host ab, ohne dass eine Pruefung scheitert

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, text: String) -> void:
	checks += 1
	print("HOST %s: %s" % ["ok" if ok else "FAIL", text])
	failed = failed or not ok

func _run() -> void:
	for name in ["keys.cfg", "widgets.cfg", "keys.cfg.bad"]:
		DirAccess.remove_absolute("user://" + name)
	_keys()
	_user_keys()
	_settings()
	_manifest()
	await _host()
	_check(finished, "alle Teile durchgelaufen")
	if not failed:
		print("HOST OK: %d Pruefungen" % checks)
	quit(1 if failed else 0)

func _event(spec: String) -> InputEventKey:
	var binding := Keys.parse(spec)
	var e := InputEventKey.new()
	e.keycode = binding["code"]
	e.physical_keycode = binding["code"]
	e.ctrl_pressed = binding["mods"] & Keys.CTRL != 0
	e.alt_pressed = binding["mods"] & Keys.ALT != 0
	e.shift_pressed = binding["mods"] & Keys.SHIFT != 0
	e.meta_pressed = binding["mods"] & Keys.META != 0
	e.pressed = true
	return e

func _fresh_keys(path := "user://keys.cfg") -> Keys:
	var keys := Keys.new()
	keys.path = path
	keys.define_core()
	keys.load_user()
	return keys

func _snapshot(keys: Keys) -> Dictionary:
	var all := {}
	for action in keys.actions:
		all[action] = keys.specs(action)
	return all

func _file(path: String) -> String:
	return FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else "<fehlt>"

func _keys() -> void:
	var keys := _fresh_keys()
	for action in ZK:
		_check(keys.specs(action) == ZK[action], "ZK-Standard %s: %s" % [action, keys.specs(action)])
	for spec in ["W", "D", "Q", "E", "T", "X"]:
		_check(keys.resolve(_event(spec), "global") == "", "alte Taste %s ohne Aktion" % spec)
	for bad in ["", "Ctrl", "Foo+A", "Any+Ctrl+A", "Nichttaste", "Ctrl+"]:
		_check(Keys.parse(bad).is_empty(), "ungueltige Schreibweise: '%s'" % bad)
	_check(Keys.describe(Keys.parse("shift+ctrl+pageup")) == "Ctrl+Shift+PageUp", "Schreibweise vereinheitlicht")
	_check(keys.resolve(_event("A"), "global") == "fight" and keys.resolve(_event("Shift+A"), "global") == "fight",
		"A und Shift+A: Kampfmarsch")
	_check(keys.resolve(_event("Ctrl+A"), "global") == "" and keys.resolve(_event("Alt+A"), "global") == "", "Ctrl/Alt+A frei")
	_check(keys.resolve(_event("Shift+Tab"), "global") == "", "Shift zaehlt nur bei Befehlen nicht")
	for action in ["rawmove", "fight", "patrol", "attack", "repair", "stop"]:
		var key: String = ZK[action][0]
		_check(["Meta+", "Shift+Meta+"].all(func(m): return keys.resolve(_event(m + key), "global") == action \
			and keys.resolve(_event(m + key), "zielwahl") == action), "Meta+%s mit und ohne Shift: %s" % [key, action])
	_check(["Ctrl+Meta+S", "Alt+Meta+S", "Meta+Tab", "Meta+W"].all(func(s): return keys.resolve(_event(s), "global") == ""),
		"Meta ersetzt weder Ctrl noch Alt und macht keine andere Taste zum Befehl")
	var own := _fresh_keys()
	own.define("x.shift", ["Meta+S"], "global", true)
	own.define("x.high", ["Shift+F"], "global", true)
	own.define("x.menu", ["A", "Shift+A"], "menue")
	own.menus["x"] = true
	_check(own.resolve(_event("Meta+S")) == "x.shift", "eigene Belegung mit Meta geht vor")
	_check(own.resolve(_event("Shift+Meta+S")) == "x.shift", "eigene Meta-Belegung nimmt Shift an")
	_check(own.resolve(_event("Shift+Meta+F")) == "x.high", "eigene Shift-Belegung nimmt Meta an")
	_check(own.resolve(_event("A")) == "x.menu" and own.resolve(_event("Meta+A")) == "" \
		and own.resolve(_event("Shift+Meta+A")) == "" and own.resolve(_event("Meta+F")) == "attack",
		"offenes Menue: seine Tasten loesen mit Meta keinen Befehl aus, andere schon")
	own.off["x.menu"] = true
	_check(own.resolve(_event("Meta+A")) == "fight", "ruhende Menuetaste: Meta+A bleibt Befehl")
	_check(keys.resolve(_event("Ctrl+Up"), "global") == "moveforward", "Any: mit jeder Zusatztaste")
	_check(keys.resolve(_event("Alt+Left"), "global") == "camera_turn_left", "genaue Zusatztaste vor Any")
	_check(keys.resolve(_event("["), "platzierung") == "buildfacing_inc" and keys.resolve(_event("["), "global") == "",
		"[ dreht nur beim Platzieren")
	_check(keys.resolve(_event("Shift+]"), "platzierung") == "buildfacing_dec", "Shift+] dreht zurueck")
	_check(keys.resolve(_event("R"), "platzierung") == "repair", "R ist auch beim Platzieren Reparieren (ZK)")
	var other := _event("[")
	other.keycode = KEY_APOSTROPHE
	_check(keys.resolve(other, "platzierung") == "buildfacing_inc", "Klammer ueber die Lage der Taste")
	_check(keys.resolve(_event("A"), "fokus") == "" and keys.resolve(_event("Any+Escape"), "fokus") == "", "fokus: nichts")
	var before := _snapshot(keys)
	var error := keys.define("x.y", ["Ctrl+Y", "A"], "global")
	_check("fight" in error and "x.y" in error and "global" in error and _snapshot(keys) == before,
		"gleiche Taste im Kontext: Fehler mit Meldung: " + error)
	_check(keys.define("x.up", ["Up"], "global") != "", "Up kollidiert mit Any+Up")
	_check(keys.define("x.any", ["Any+M"], "global") != "", "Any+M kollidiert mit M")
	_check(keys.define("x.ctrlup", ["Ctrl+Up"], "global") == "" and keys.resolve(_event("Ctrl+Up"), "global") == "x.ctrlup" \
		and keys.resolve(_event("Up"), "global") == "moveforward", "Ctrl+Up neben Any+Up")
	_check(keys.define("x.a", ["A"], "platzierung") == "" and keys.resolve(_event("A"), "platzierung") == "x.a" \
		and keys.resolve(_event("A"), "global") == "fight" and keys.resolve(_event("A"), "zielwahl") == "fight",
		"engerer Kontext gewinnt")
	_check(keys.define("x.a", ["Y"], "global") != "" and keys.define("x.b", ["Y"], "irgendwo") != "", "doppelt, Kontext")
	keys.undefine("x.a")
	_check(keys.resolve(_event("A"), "platzierung") == "fight", "abgemeldet")

func _user_keys() -> void:
	var path := "user://keys.cfg"
	DirAccess.remove_absolute(path)
	var keys := _fresh_keys()
	var before := _snapshot(keys)
	for bad in [["fight", ["F"]], ["fight", ["Quatsch"]], ["nix", ["Y"]]]:
		_check(keys.rebind(bad[0], bad[1]) != "" and _snapshot(keys) == before and _file(path) == "<fehlt>",
			"Umbelegen abgelehnt, nichts geaendert: %s" % [bad])
	_check(keys.rebind("fight", ["T", "Ctrl+Y"]) == "" and keys.label("fight") == "T", "umbelegt")
	_check(_snapshot(_fresh_keys()) == _snapshot(keys), "keys.cfg gilt nach Neustart")
	# Tausch zweier Tasten
	_check(keys.rebind("fight", []) == "" and keys.rebind("attack", ["A"]) == "" and keys.rebind("fight", ["F"]) == "", "Tausch")
	var swapped := _fresh_keys()
	_check(swapped.specs("fight") == ["F"] and swapped.specs("attack") == ["A"] and swapped.problems.is_empty(), "Tausch bleibt")
	var text := _file(path)
	_check(keys.reset("fight") != "" and _file(path) == text and keys.specs("fight") == ["F"], "Zuruecksetzen auf belegte Taste")
	_check(keys.rebind("stop", []) == "" and _fresh_keys().specs("stop") == [], "ohne Taste bleibt ohne Taste")
	_check(keys.reset("stop") == "" and keys.specs("stop") == ["S"] and not keys.user.has_section_key("tasten", "stop"),
		"eine Aktion zurueck")
	_check(keys.reset_all() == "" and _snapshot(keys) == before and _snapshot(_fresh_keys()) == before, "alle zurueck")
	_check(keys.rebind("fight", ["A"]) == "" and not keys.user.has_section_key("tasten", "fight"), "Standard wird nicht gespeichert")
	# Datei von Hand
	var file := ConfigFile.new()
	file.set_value("tasten", "fight", ["F"])
	file.set_value("tasten", "stop", 5)
	file.set_value("tasten", "patrol", ["Y"])
	file.set_value("tasten", "spaeter.da", ["Ctrl+K"])
	file.save(path)
	var read := _fresh_keys()
	_check(read.specs("fight") == ["A"] and read.specs("stop") == ["S"] and read.specs("patrol") == ["Y"] \
		and read.problems.size() == 2, "Konflikt und Unsinn: Standard, Rest gilt: %s" % [read.problems])
	_check(read.rebind("repair", ["Ctrl+R"]) == "" and "spaeter.da" in _file(path), "unbekannte Eintraege bleiben")
	_check(read.define("spaeter.da", ["Ctrl+L"], "global") == "" and read.specs("spaeter.da") == ["Ctrl+K"],
		"spaeter angemeldete Aktion bekommt ihren Eintrag")
	var lost := _fresh_keys("user://gibt/es/nicht/keys.cfg")
	var kept := _snapshot(lost)
	_check(lost.rebind("fight", ["Y"]) != "" and _snapshot(lost) == kept, "Speichern scheitert: Meldung, alter Stand")
	FileAccess.open(path, FileAccess.WRITE).store_string("[tasten\nfight=")
	var broken := _fresh_keys()
	_check(broken.specs("fight") == ["A"] and _file(path + ".bad") == "[tasten\nfight=", "kaputte Datei: Standard und Kopie")

func _settings() -> void:
	var path := "user://widgets.cfg"
	DirAccess.remove_absolute(path)
	var entries: Array = Manifest.parse("economy", FileAccess.get_file_as_string(WIDGETS + "/economy/widget.json"))["data"]["einstellungen"]
	var store := Settings.new()
	store.load_user()
	store.declare("economy", entries)
	var seen := []
	store.changed.connect(func(id, key): seen.append(id + "." + key))
	_check(store.value("economy", "balken") == true and store.value("economy", "groesse") == 12 \
		and store.value("economy", "lage") == "oben" and store.value("economy", "farbe") == Color.html("#ff8000"), "Standard")
	_check(store.value("economy", "nix") == null and store.value("nix", "balken") == null, "unbekannt: null")
	for bad in [["balken", 1], ["groesse", 7], ["groesse", 21], ["groesse", "12"], ["groesse", NAN], ["lage", "links"],
			["farbe", "gruen?"], ["farbe", 5], ["zweittaste", "Quatsch"], ["nix", 1]]:
		_check(store.set_value("economy", bad[0], bad[1]) != "" and _file(path) == "<fehlt>" and seen.is_empty(),
			"abgelehnt, nichts geaendert: %s" % [bad])
	for good in [["balken", false], ["groesse", 20], ["lage", "unten"], ["farbe", Color(0, 1, 0)], ["zweittaste", ""]]:
		_check(store.set_value("economy", good[0], good[1]) == "" and store.value("economy", good[0]) == good[1],
			"gespeichert: %s" % [good])
	_check(seen.size() == 5, "je Aenderung ein Signal: %s" % [seen])
	_check(store.set_value("economy", "groesse", 20) == "" and seen.size() == 5, "gleicher Wert: kein Signal")
	_check(store.set_enabled({"economy": false}) == "", "aus gespeichert")
	var again := Settings.new()
	again.load_user()
	again.declare("economy", entries)
	_check(again.value("economy", "groesse") == 20 and again.value("economy", "farbe") == Color(0, 1, 0) \
		and not again.enabled("economy", true) and again.enabled("anderes", true), "nach Neustart")
	_check(again.reset("economy", "groesse") == "" and again.value("economy", "groesse") == 12 \
		and again.value("economy", "balken") == false and not again.user.has_section_key("economy", "groesse"), "einer zurueck")
	_check(again.reset("economy", "nix") != "", "unbekannt zuruecksetzen")
	_check(again.reset_widget("economy") == "" and again.value("economy", "balken") == true \
		and not again.enabled("economy", true), "alle Werte zurueck, aus bleibt aus")
	again.user.set_value("economy", "groesse", 999)
	_check(again.value("economy", "groesse") == 12, "ungueltig gespeichert: Standard")
	var lost := Settings.new()
	lost.path = "user://gibt/es/nicht/widgets.cfg"
	lost.declare("economy", entries)
	_check(lost.set_value("economy", "balken", false) != "" and lost.value("economy", "balken") == true,
		"Speichern scheitert: Meldung, alter Stand")
	DirAccess.remove_absolute(path)

func _manifest() -> void:
	var good: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(WIDGETS + "/economy/widget.json"))
	var read := Manifest.parse("economy", JSON.stringify(good))
	_check(read["error"] == "" and read["data"]["default"] == true and read["data"]["api"] == 1, "gueltiges Manifest")
	var setting: Dictionary = good["einstellungen"][0]
	var per_system := good.merged({"einstellungen": [setting.merged({"standard_macos": setting["standard"]})]}, true)
	_check(Manifest.parse("economy", JSON.stringify(per_system))["error"] == "", "Manifest mit standard_macos")
	var key: Dictionary = good["tasten"][0]
	var bad := [{"extra": 1}, {"id": "orders"}, {"api": 2}, {"api": "1"}, {"platz": "unbekannt"}, {"platz": "orders"},
		{"ebene": 1.5}, {"ebene": "1"}, {"default": "ja"}, {"default": 1}, {"rechte": "zustand"}, {"rechte": ["dateien"]},
		{"rechte": ["welt", "welt"]}, {"tasten": 1}, {"tasten": [key.merged({"aktion": "toggle"}, true)]},
		{"tasten": [key, key]}, {"tasten": [key.merged({"taste": "Quatsch"}, true)]},
		{"tasten": [key.merged({"kontext": "ueberall"}, true)]}, {"tasten": [key.merged({"mehr": 1})]},
		{"tasten": [{"aktion": "economy.x", "kontext": "global"}]}, {"einstellungen": {}},
		{"einstellungen": [setting, setting]}, {"vorlage": "gui_x.lua"}, {"vorlage": "v1.14.10.3"}]
	for change in [{"schluessel": "aktiv"}, {"schluessel": ""}, {"typ": "text"}, {"standard": "ja"}, {"pfad": ""},
			{"quelle": "engine"}, {"quelle": "datei"}, {"bereich": [1, 2]}, {"mehr": 1}, {"typ": "auswahl", "standard": "a"},
			{"typ": "zahl", "standard": 3, "bereich": [5, 1]}, {"standard_macos": "ja"}, {"standard_macos": null}]:
		bad.append({"einstellungen": [setting.merged(change, true)]})
	for change in bad:
		var data := good.merged(change, true)
		_check(Manifest.parse("economy", JSON.stringify(data))["error"] != "", "Manifest abgelehnt: %s" % [change])
	for field in Manifest.FIELDS:
		var data := good.duplicate()
		data.erase(field)
		_check(Manifest.parse("economy", JSON.stringify(data))["error"] != "", "Manifest ohne %s" % field)
	for text in ["{kaputt", "[]"]:
		_check(Manifest.parse("economy", text)["error"] != "", "kein Manifest: " + text)
	_check(Manifest.parse("Economy", JSON.stringify(good.merged({"id": "Economy"}, true)))["error"] != "", "id klein")

# Verbindungen an den geteilten Objekten und Knoten, die nach dem Abbau wieder wie vorher sein muessen.
func _traces(host: Host, world: WorldState, controls: Node, view: Node3D) -> Array:
	var links := 0
	for entry in world.get_signal_list():
		links += world.get_signal_connection_list(entry["name"]).size()
	return [links, controls.mode_changed.get_connections().size(), host.settings.changed.get_connections().size(),
		view.get_child_count(), host.layer.get_child_count(), host.get_child_count(), host.keys.actions.size(),
		int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
		int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))]

func _frames(count := 3) -> void:
	for i in count:
		await process_frame

func _send(spec: String, echo := false) -> void:
	var e := _event(spec)
	e.echo = echo
	root.push_input(e, true)

func _make(world: WorldState, controls: Node, view: Node3D, pictures: Node) -> Host:
	var host := Host.new()
	root.add_child(host)
	var hud := CanvasLayer.new()
	host.add_sibling(hud)
	hud.add_child(Control.new())  # uebrige Oberflaeche
	host.setup({"state": world, "controls": controls, "commands": controls, "hud": hud, "view": view, "pictures": pictures})
	return host

func _host() -> void:
	for path in ["user://keys.cfg", "user://widgets.cfg"]:
		DirAccess.remove_absolute(path)
	var world := WorldState.new()
	for id in [[1, "own"], [2, "enemy"]]:
		world.units[id[0]] = {"id": id[0], "defid": "x", "team": 0, "pos": Vector3.ZERO, "visibility": id[1]}
	world.economy = {"metal": {"storage": 500}}
	var controls := Stub.new()
	var view := Node3D.new()
	var pictures := Node.new()
	for node in [controls, view, pictures]:
		root.add_child(node)
	var host := _make(world, controls, view, pictures)
	_check(host.layer.get_parent().get_child(0) == host.layer, "Widget-Flaechen unter der uebrigen Oberflaeche")
	await _frames()
	var empty := _traces(host, world, controls, view)
	host.load_all(WIDGETS)
	_check(host.errors.is_empty() and host.found.size() == 4 and host.running.keys() == ["economy", "orders"],
		"geladen, eingeschaltete laufen: %s %s" % [host.running.keys(), host.errors])
	_check(host.widget("economy_alt") == null and host.widget("nix") == null, "nicht laufend: null")
	_check(host.layer.get_children().map(func(c): return String(c.name)) == ["orders", "economy"], "Flaechen nach ebene")
	var widget: Node = host.widget("economy")
	var api: RefCounted = widget.api
	_check(widget.started == 1 and api.state != null and api.intents != null and api.pictures == pictures \
		and api.world.get_parent() == view and api.engine_options == null and api.anchor == Control.PRESET_CENTER_TOP,
		"zugestandene Teile")
	var narrow: RefCounted = host.widget("orders").api
	_check(narrow.state != null and narrow.intents == null and narrow.world == null and narrow.pictures == null,
		"nicht zugestandene Teile null")
	_check(host.keys.specs("orders.next") == ["Ctrl+N", "Alt+N"], "tasten als Objekt")
	var copy: Dictionary = api.state.economy
	copy["metal"]["storage"] = 0
	api.state.unit(1)["team"] = 9
	api.state.selected.append(2)
	_check(world.economy["metal"]["storage"] == 500 and world.units[1]["team"] == 0 and world.selected.is_empty(),
		"Zustand nur als Kopie")
	api.intents.select([1, 2])
	_check(world.selected == [1] and widget.selections == 1, "select: nur eigene, Signal kommt an")
	api.intents.start_order("fight")
	api.intents.start_build("x")
	api.intents.factory("x", 5, false, true)
	_check(api.mode() == {"order": "fight", "build": ""}, "mode")
	api.intents.cancel()
	_check(controls.calls == [["order", "fight"], ["build", "x"], ["factory", "x", 5, false, true], ["cancel"]] \
		and widget.modes == 2, "Absichten gehen an Eingabe und Befehle: %s" % [controls.calls])
	_check(api.setting("groesse") == 12, "setting")
	host.settings.set_value("economy", "groesse", 14)
	_check(api.setting("groesse") == 14 and widget.changed == ["groesse"], "setting_changed")
	_check(not api.bind("orders.next", func(): pass), "fremde Aktion nicht bindbar")
	_send("Ctrl+E")
	_check(widget.pressed == 1, "gebundene Taste ruft das Widget")
	_send("Ctrl+E", true)
	_send("E")
	controls.where = "fokus"
	_send("Ctrl+E")
	controls.where = "global"
	_check(widget.pressed == 1, "nicht bei Wiederholung, anderer Taste, Texteingabe")
	_check(host.keys.rebind("economy.toggle", ["Ctrl+G"]) == "", "Widget-Taste umbelegen")
	_send("Ctrl+E")
	_send("Ctrl+G")
	_check(widget.pressed == 2, "neue Widget-Taste gilt")
	# Abbau: keine Reste, auch nicht ein offen gemeldetes Menue
	api.menu_keys(true)
	_check(host.keys.menus.has("economy"), "offenes Menue gemeldet")
	host.stop("orders")
	host.stop("economy")
	_check(widget.stopped == 1 and host.widget("economy") == null, "stop gerufen")
	_check(host.keys.menus.is_empty(), "stop schliesst das Menue: %s" % [host.keys.menus])
	await _frames()
	_check(not is_instance_valid(widget) and _traces(host, world, controls, view) == empty,
		"keine Reste: %s statt %s" % [_traces(host, world, controls, view), empty])
	for id in ["economy", "economy_alt", "orders"]:
		for i in 3:
			_check(host.start(id) and host.widget(id) != null, "%s startet allein (%d)" % [id, i])
			world.select([])
			world.select([1])
			await _frames()
			host.stop(id)
			await _frames()
			_check(_traces(host, world, controls, view) == empty, "%s ohne Reste" % id)
	_check(host.errors.is_empty(), "keine Fehler beim Starten und Stoppen")
	# an, aus, ein Platz ein Widget
	host.start("economy")
	_check(not host.start("economy_alt") and host.widget("economy_alt") == null, "Platz belegt")
	var stored := _file(host.settings.path)
	_check(host.set_enabled("economy_broken", true) != "" and host.widget("economy") != null \
		and host.widget("economy_broken") == null and _file(host.settings.path) == stored,
		"kaputtes Widget einschalten: das alte laeuft weiter, nichts gespeichert")
	_check(host.set_enabled("nix", true) != "", "unbekannt")
	_check(host.set_enabled("economy_alt", true) == "" and host.widget("economy") == null \
		and host.widget("economy_alt") != null, "Wechsel im Platz")
	host.free()
	await _frames()
	var next := _make(world, controls, view, pictures)
	next.load_all(WIDGETS)
	_check(next.running.keys() == ["economy_alt", "orders"], "Wahl gilt nach Neustart: %s" % [next.running.keys()])
	_check(next.keys.rebind("fight", ["T"]) == "", "keys.cfg des Hosts")
	_check(next.set_enabled("economy_alt", false) == "" and next.widget("economy_alt") == null, "aus")
	next.free()
	await _frames()
	var last := _make(world, controls, view, pictures)
	last.load_all(WIDGETS)
	_check(last.running.keys() == ["orders"] and last.keys.specs("fight") == ["T"], "aus bleibt aus, Taste bleibt")
	last.free()
	for path in ["user://keys.cfg", "user://widgets.cfg"]:
		DirAccess.remove_absolute(path)
	await _frames()
	# Ladefehler
	var broken := _make(world, controls, view, pictures)
	var actions := broken.keys.actions.size()
	broken.load_all("res://host_test/broken")
	var text := "\n".join(broken.errors)
	_check(broken.running.keys() == ["keys"] and broken.errors.size() == 5, "nur das gueltige laeuft: %s" % text)
	for part in ["game_end: widget.json fehlt", "settings: unbekanntes Feld", "keys_two: Platz keys",
			"minimap: widget.gd", "selection: Taste A im Kontext global doppelt: fight und selection.clash"]:
		_check(part in text, "Meldung: " + part)
	_check(broken.keys.actions.size() == actions and broken.keys.resolve(_event("Ctrl+J"), "global") == "",
		"abgelehntes Widget laesst keine Tasten zurueck")
	broken.errors.clear()
	broken.load_all("user://widgets")
	_check(broken.errors.size() == 1 and "res://" in broken.errors[0], "nie aus user://")
	var product := _make(world, controls, view, pictures)
	product.load_all()
	_check(product.errors.is_empty(), "res://widgets/ laedt ohne Fehler: %s" % [product.errors])
	for node in [broken, product, controls, view, pictures]:
		node.free()
	await _frames()
	finished = true
