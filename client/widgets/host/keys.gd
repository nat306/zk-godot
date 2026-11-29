extends RefCounted
# Zentrale Tastenbelegung (ADR 0011 W5): Aktionen mit Standardtasten und Kontext, ZK-Namen und ZK-Standard
# (LuaUI/Configs/zk_keys.lua). Aenderungen des Nutzers stehen je Aktionsname in user://keys.cfg.
# Schreibweise einer Taste: "A", "Up", "[", "Ctrl+Tab", "Shift+]", "Any+PageUp" (Any: mit jeder Zusatztaste).

signal changed

const Store := preload("res://widgets/host/store.gd")
# "menue": Tasten eines offenen Menues (Bauraster); gelten vor allen anderen, solange ein Widget sein Menue
# offen meldet (menus), und zaehlen nach der Lage der Taste (US-Belegung), also auch auf QWERTZ und AZERTY.
const CONTEXTS := ["global", "zielwahl", "platzierung", "fokus", "menue"]
const SECTION := "tasten"
const CTRL := 1
const ALT := 2
const SHIFT := 4
const META := 8
const MODS := {"ctrl": CTRL, "alt": ALT, "shift": SHIFT, "meta": META}
const MOD_NAMES := [[CTRL, "Ctrl"], [ALT, "Alt"], [SHIFT, "Shift"], [META, "Meta"]]
const BRACKETS := {"[": KEY_BRACKETLEFT, "]": KEY_BRACKETRIGHT}
# Aktionen, die der Kern selbst ausfuehrt: [Name, Standardtasten, Kontext, Befehl: Shift heisst "anhaengen",
# Meta "vorn einreihen"].
const CORE := [
	["cancel", ["Any+Escape"], "global", false],
	["rawmove", ["M"], "global", true],
	["fight", ["A"], "global", true],
	["patrol", ["P"], "global", true],
	["attack", ["F"], "global", true],
	["repair", ["R"], "global", true],
	["stop", ["S"], "global", true],
	["pause", ["Pause"], "global", false],
	["buildfacing_inc", ["Any+Insert", "[", "Shift+["], "platzierung", false],
	["buildfacing_dec", ["Any+Delete", "]", "Shift+]"], "platzierung", false],
	["toggleoverview", ["Ctrl+Tab"], "global", false],
	["moveforward", ["Any+Up"], "global", false],
	["moveback", ["Any+Down"], "global", false],
	["moveleft", ["Any+Left"], "global", false],
	["moveright", ["Any+Right"], "global", false],
	["moveup", ["Any+PageUp"], "global", false],
	["movedown", ["Any+PageDown"], "global", false],
	["camera_turn_left", ["Alt+Left"], "global", false],
	["camera_turn_right", ["Alt+Right"], "global", false],
	["camera_selection", [], "global", false],
]

# Actions which may share a key with the named action of the same context and only get it while that one is
# switched off (zk_keys.lua binds N to the units tab and to the fire state).
const BEHIND := {"orders.state_firestate": "build_menu.tab_units"}

var path := "user://keys.cfg"
var context := Callable()    # liefert den laufenden Kontext (input/controls.gd)
var actions := {}            # Name -> {"context", "defaults", "bindings", "shift"}
var problems: Array = []     # nicht anwendbare Eintraege des Nutzers
var user := ConfigFile.new()
var menus := {}              # Widgets mit offenem Menue: id -> true
var off := {}                # zurzeit ohne Wirkung: Aktion -> true (die Taste faellt an die naechste Aktion)

func define_core() -> void:
	for entry in CORE:
		var error := define(entry[0], entry[1], entry[2], entry[3])
		assert(error == "", error)

# Aktion anmelden; Fehlertext oder "". Gleiche Standardtaste im selben Kontext ist ein Fehler.
func define(action: String, specs: Array, where: String, shift := false) -> String:
	if actions.has(action):
		return "Aktion %s doppelt" % action
	if not where in CONTEXTS:
		return "Aktion %s: unbekannter Kontext %s" % [action, where]
	var defaults := []
	for spec in specs:
		var binding := parse(str(spec))
		if binding.is_empty():
			return "Aktion %s: ungueltige Taste %s" % [action, spec]
		defaults.append(binding)
	for other in actions:
		if actions[other]["context"] == where:
			var hit := _taken_by(action, defaults, other, actions[other]["defaults"])
			if hit != "":
				return "Taste %s im Kontext %s doppelt: %s und %s" % [hit, where, other, action]
	actions[action] = {"context": where, "defaults": defaults, "bindings": defaults, "shift": shift}
	_apply()
	return ""

func undefine(action: String) -> void:
	if actions.erase(action):
		_apply()

func load_user() -> void:
	user = Store.read(path)
	_apply()
	for problem in problems:
		push_warning(problem)
	changed.emit()

# Belegung aendern (leere Liste: ohne Taste). Fehlertext oder ""; bei einem Fehler bleibt alles.
func rebind(action: String, specs: Array) -> String:
	if not actions.has(action):
		return "Aktion unbekannt: %s" % action
	var wanted := []
	for spec in specs:
		var binding := parse(str(spec))
		if binding.is_empty():
			return "Ungueltige Taste: %s" % spec
		wanted.append(binding)
	var error := _taken(action, wanted)
	if error != "":
		return error
	return _store(func():
		if wanted == actions[action]["defaults"]:
			_erase(action)
		else:
			user.set_value(SECTION, action, wanted.map(describe)))

func reset(action: String) -> String:
	if not actions.has(action):
		return "Aktion unbekannt: %s" % action
	var error := _taken(action, actions[action]["defaults"])
	if error != "":
		return error
	return _store(func(): _erase(action))

func reset_all() -> String:
	return _store(func(): user.clear())

# Alle Tasten einer Aktion als Text.
func specs(action: String) -> Array:
	return actions[action]["bindings"].map(describe) if actions.has(action) else []

# Erste Taste fuer die Anzeige, leer ohne Belegung.
func label(action: String) -> String:
	var list := specs(action)
	if list.is_empty():
		return ""
	var first: Dictionary = actions[action]["bindings"][0]
	if actions[action]["context"] == "menue" and first["mods"] == 0 and not first["any"] \
			and DisplayServer.get_name() != "headless":
		var printed := DisplayServer.keyboard_get_keycode_from_physical(first["code"])
		if printed != KEY_NONE:
			return OS.get_keycode_string(printed)
	return str(list[0]).trim_prefix("Any+")

func current() -> String:
	return context.call() if context.is_valid() else "global"

# Action for a key press in the current (or given) context, empty if none. With Ctrl (for Escape also with
# Shift) a binding with exactly these modifiers beats every "Any" binding (Ctrl+X before Any+X,
# Shift+Escape before Any+Escape). Otherwise the narrower context wins; per context: exact modifiers, then
# "Any", then for commands the same with Shift (append) and Meta (insert at front). Keys of an open menu
# never trigger a command with Meta.
func resolve(event: InputEventKey, where := "") -> String:
	var live := where == ""
	if live:
		where = current()
	var mods := (CTRL if event.ctrl_pressed else 0) | (ALT if event.alt_pressed else 0) \
		| (SHIFT if event.shift_pressed else 0) | (META if event.meta_pressed else 0)
	var extra := SHIFT | META  # Zusatztasten, die ein Befehl neben seiner Belegung annimmt
	if live and where != "fokus" and not menus.is_empty():
		var place := event.physical_keycode if event.physical_keycode != KEY_NONE else event.keycode
		var menu := _find("menue", place, mods, false)
		if menu == "":
			var exact := _exact(where, event.keycode, mods)
			if exact != "":
				return exact
			menu = _find("menue", place, mods, true)
		if menu != "":
			return menu
		if _find("menue", place, mods & ~META, false) != "" or _find("menue", place, mods & ~META, true) != "":
			extra = SHIFT
	var codes := [event.keycode]
	if event.physical_keycode in BRACKETS.values():  # Klammern auch auf anderen Tastaturlayouts
		codes.append(event.physical_keycode)
	for code in codes:
		var exact := _exact(where, code, mods)
		if exact != "":
			return exact
	for code in codes:
		for ctx in _chain(where):
			var found := _find(ctx, code, mods, false)
			if found == "":
				found = _find(ctx, code, mods, true)
			for drop in [SHIFT, META, SHIFT | META]:  # einzeln zuerst: eine Meta-Belegung bleibt bei Shift+Meta
				if found == "" and drop & extra == drop and mods & drop == drop:
					found = _find(ctx, code, mods & ~drop, false, true)
			if found != "":
				return found
	return ""

# Wird eine Taste der Aktion gerade gehalten (Kamera, je Bild abgefragt)? "Any" tritt zurueck, wenn
# dieselbe Taste mit genau diesen Zusatztasten eine andere Aktion hat (Alt+Left dreht, schiebt nicht).
func held(action: String, where := "") -> bool:
	if where == "":
		where = current()
	if not actions.has(action) or not actions[action]["context"] in _chain(where):
		return false
	for binding in actions[action]["bindings"]:
		var code: Key = binding["code"]
		if not (Input.is_key_pressed(code) or code in BRACKETS.values() and Input.is_physical_key_pressed(code)):
			continue
		var mods := (CTRL if Input.is_key_pressed(KEY_CTRL) else 0) | (ALT if Input.is_key_pressed(KEY_ALT) else 0) \
			| (SHIFT if Input.is_key_pressed(KEY_SHIFT) else 0) | (META if Input.is_key_pressed(KEY_META) else 0)
		if not binding["any"]:
			if binding["mods"] == mods:
				return true
		elif not _chain(where).any(func(ctx): return _find(ctx, code, mods, false) != ""):
			return true
	return false

# Taste lesen: {"code", "mods", "any"}, leer bei ungueltiger Schreibweise.
static func parse(spec: String) -> Dictionary:
	var parts := spec.strip_edges().split("+")
	var mods := 0
	var any := false
	for i in parts.size() - 1:
		var mod := parts[i].strip_edges().to_lower()
		if mod == "any":
			any = true
		elif MODS.has(mod):
			mods |= MODS[mod]
		else:
			return {}
	var name := parts[-1].strip_edges()
	var code: int = BRACKETS[name] if BRACKETS.has(name) else OS.find_keycode_from_string(name)
	if code == KEY_NONE or code in [KEY_CTRL, KEY_ALT, KEY_SHIFT, KEY_META] or any and mods != 0:
		return {}
	return {"code": code, "mods": mods, "any": any}

static func describe(binding: Dictionary) -> String:
	var text := "Any+" if binding["any"] else ""
	for mod in MOD_NAMES:
		if binding["mods"] & mod[0]:
			text += mod[1] + "+"
	for name in BRACKETS:
		if BRACKETS[name] == binding["code"]:
			return text + name
	return text + OS.get_keycode_string(binding["code"])

# Zwei Belegungen im selben Kontext, die beim selben Tastendruck gleich gut passen.
static func clashes(a: Dictionary, b: Dictionary) -> bool:
	if a["code"] != b["code"]:
		return false
	if a["any"] == b["any"]:
		return a["any"] or a["mods"] == b["mods"]
	return (b if a["any"] else a)["mods"] == 0

# Key bound twice by two actions of one context, otherwise "". Exception: an exact Escape may sit over
# "cancel" with "Any+Escape"; it then takes precedence, and its widget handles cancelling: it switches the
# key off while there is something to cancel (enable_key) or cancels itself (menu.shiftescape).
static func _taken_by(first: String, first_keys: Array, second: String, second_keys: Array) -> String:
	if BEHIND.get(first) == second or BEHIND.get(second) == first:
		return ""
	for a in first_keys:
		for b in second_keys:
			var over: bool = a["code"] == KEY_ESCAPE and (first == "cancel" and a["any"] and not b["any"] \
				or second == "cancel" and b["any"] and not a["any"])
			if not over and clashes(a, b):
				return describe(b if a["any"] else a)
	return ""

static func _chain(where: String) -> Array:
	if where == "fokus":
		return ["fokus"]  # Texteingabe: sonst greift keine Taste
	return ["global"] if where == "global" else [where, "global"]

# Binding with exactly these modifiers including Ctrl (for Escape also including Shift) in a running context,
# empty without such a modifier or match.
func _exact(where: String, code: int, mods: int) -> String:
	if mods & CTRL or code == KEY_ESCAPE and mods & SHIFT:
		for ctx in _chain(where):
			var found := _find(ctx, code, mods, false)
			if found != "":
				return found
	return ""

func _find(ctx: String, code: int, mods: int, any: bool, shift_only := false) -> String:
	var behind := ""
	for action in actions:
		var entry: Dictionary = actions[action]
		if entry["context"] != ctx or off.has(action) or shift_only and not entry["shift"]:
			continue
		for binding in entry["bindings"]:
			if binding["code"] == code and binding["any"] == any and (any or binding["mods"] == mods):
				if not BEHIND.has(action):
					return action
				behind = action
	return behind

func _taken(action: String, wanted: Array) -> String:
	var where: String = actions[action]["context"]
	for other in actions:
		if other != action and actions[other]["context"] == where:
			var hit := _taken_by(action, wanted, other, actions[other]["bindings"])
			if hit != "":
				return "Taste %s im Kontext %s ist schon mit %s belegt" % [hit, where, other]
	return ""

func _erase(action: String) -> void:
	if user.has_section_key(SECTION, action):
		user.erase_section_key(SECTION, action)

# Nutzerdatei aendern und speichern; scheitert das Speichern, gilt weiter der alte Stand.
func _store(change: Callable) -> String:
	var before := user.encode_to_text()
	change.call()
	var err := Store.write(user, path)
	if err != OK:
		user = ConfigFile.new()
		user.parse(before)
	_apply()
	if err != OK:
		return "Tasten nicht gespeichert: %s" % error_string(err)
	changed.emit()
	return ""

# Standard plus Eintraege des Nutzers; wer dabei eine Taste doppelt belegte, behaelt seinen Standard.
# Eintraege unbekannter Aktionen (Widget aus) bleiben in der Datei.
func _apply() -> void:
	problems = []
	var custom := []
	for action in actions:
		var entry: Dictionary = actions[action]
		entry["bindings"] = entry["defaults"]
		if not user.has_section_key(SECTION, action):
			continue
		var stored = user.get_value(SECTION, action)
		var list: Array = stored.map(func(s): return parse(s) if s is String else {}) if stored is Array else [{}]
		if list.any(func(b): return b.is_empty()):
			problems.append("keys.cfg: %s hat eine ungueltige Taste, Standard gilt" % action)
			continue
		entry["bindings"] = list
		custom.append(action)
	var i := custom.size() - 1
	while i >= 0:  # spaeter angemeldete weichen zuerst; Tausch zweier Tasten bleibt moeglich
		var action: String = custom[i]
		if _taken(action, actions[action]["bindings"]) != "":
			problems.append("keys.cfg: %s: %s, Standard gilt" % [action, _taken(action, actions[action]["bindings"])])
			actions[action]["bindings"] = actions[action]["defaults"]
			custom.remove_at(i)
			i = custom.size() - 1
		else:
			i -= 1
