extends RefCounted
# widget.json lesen und pruefen (ADR 0011 W1, W4, W5, W6, W8). Dieselben Formen prueft ohne Godot
# tests/test_widget_rules.py; die Platzliste liest er aus SLOTS.

const Keys := preload("res://widgets/host/keys.gd")
const Settings := preload("res://widgets/host/settings.gd")
const FIELDS := ["id", "api", "platz", "ebene", "default", "rechte", "tasten", "einstellungen", "vorlage"]
const API_VERSION := 1
const RIGHTS := ["zustand", "absichten", "welt", "bilder", "eingabe", "engine_optionen"]
const SETTING_FIELDS := ["schluessel", "typ", "standard", "standard_macos", "bereich", "pfad", "quelle"]
# Feste Plaetze mit dem Anker ihrer Flaeche.
const SLOTS := {
	"build_menu": Control.PRESET_BOTTOM_LEFT,
	"orders": Control.PRESET_BOTTOM_LEFT,
	"economy": Control.PRESET_CENTER_TOP,
	"selection": Control.PRESET_CENTER_BOTTOM,
	"minimap": Control.PRESET_TOP_LEFT,
	"settings": Control.PRESET_CENTER,
	"keys": Control.PRESET_CENTER,
	"commander_select": Control.PRESET_CENTER,
	"game_end": Control.PRESET_CENTER,
	"debug_perf": Control.PRESET_TOP_RIGHT,
	"pause": Control.PRESET_TOP_RIGHT,
	"chat": Control.PRESET_BOTTOM_LEFT,
	"start_position": Control.PRESET_CENTER_TOP,
	"start_countdown": Control.PRESET_CENTER_TOP,
	"menu": Control.PRESET_TOP_RIGHT,
	"camera": Control.PRESET_TOP_RIGHT,
	"retreat": Control.PRESET_TOP_RIGHT,
	"behaviour": Control.PRESET_TOP_RIGHT,
	"ferry": Control.PRESET_TOP_RIGHT,
	"firezone": Control.PRESET_TOP_RIGHT,
	"preselection": Control.PRESET_CENTER,
	"camera_motion": Control.PRESET_CENTER,
	"camera_positions": Control.PRESET_CENTER,
	"hud_hide": Control.PRESET_CENTER,
	"auto_group": Control.PRESET_CENTER,
	"build_eta": Control.PRESET_CENTER,
	"unit_status": Control.PRESET_CENTER,
	"rank_icons": Control.PRESET_CENTER,
	"state_icons": Control.PRESET_CENTER,
	"player_list": Control.PRESET_CENTER_RIGHT,
	"share_menu": Control.PRESET_CENTER,
	"attack_warning": Control.PRESET_CENTER_TOP,
	"nuke_warning": Control.PRESET_CENTER_TOP,
	"noises": Control.PRESET_CENTER,
	"morph_notice": Control.PRESET_CENTER,
	"unit_marker": Control.PRESET_TOP_RIGHT,
	"ignore": Control.PRESET_TOP_RIGHT,
	"metal_features": Control.PRESET_CENTER,
	"reclaim_info": Control.PRESET_CENTER,
	"unit_highlight": Control.PRESET_CENTER,
	"modoptions_info": Control.PRESET_CENTER_LEFT,
	"input_display": Control.PRESET_BOTTOM_LEFT,
	"point_tracker": Control.PRESET_CENTER,
	"highlight_geos": Control.PRESET_CENTER,
	"missile_impacts": Control.PRESET_CENTER,
	"sudden_death": Control.PRESET_CENTER,
}

# {"error": Text oder "", "data": geprueftes Manifest}. Darin: default als bool, rechte als Liste,
# tasten als Liste {"aktion", "tasten": [Text], "kontext"}.
static func parse(folder: String, text: String) -> Dictionary:
	var json := JSON.new()
	if json.parse(text) != OK:
		return _fail("kein gueltiges JSON (Zeile %d: %s)" % [json.get_error_line(), json.get_error_message()])
	if not json.data is Dictionary:
		return _fail("Manifest ist kein Objekt")
	var data: Dictionary = json.data
	for key in data:
		if not key in FIELDS:
			return _fail("unbekanntes Feld: %s" % key)
	for key in FIELDS:
		if not data.has(key):
			return _fail("Feld fehlt: %s" % key)
	if not data["id"] is String or data["id"] != folder or not _name(folder):
		return _fail("id muss dem Ordner entsprechen (a-z, 0-9, _): %s" % [data["id"]])
	if not _int(data["api"]) or int(data["api"]) != API_VERSION:
		return _fail("api-Version %s unbekannt (heute %d)" % [data["api"], API_VERSION])
	var slot = data["platz"]
	if not slot is String or not SLOTS.has(slot):
		return _fail("platz unbekannt: %s" % [slot])
	if folder != slot and not (folder.begins_with(slot + "_") and folder.length() > slot.length() + 1):
		return _fail("id muss %s oder %s_<zusatz> sein" % [slot, slot])
	if not _int(data["ebene"]):
		return _fail("ebene muss eine Ganzzahl sein")
	var on = data["default"]
	if not (on is bool or on is String and on in ["an", "aus"]):
		return _fail("default ist an oder aus (true/false)")
	var rights = data["rechte"]
	if not rights is Array:
		return _fail("rechte ist eine Liste")
	for right in rights:
		if not right is String or not right in RIGHTS or rights.count(right) > 1:
			return _fail("Recht unbekannt oder doppelt: %s" % [right])
	var keys := _keys(folder, data["tasten"])
	if keys.has("error"):
		return _fail(keys["error"])
	var error := _settings(data["einstellungen"])
	if error != "":
		return _fail(error)
	var words := _strings(data["vorlage"])
	var version := RegEx.create_from_string("\\bv?\\d+\\.\\d+\\.\\d+(\\.\\d+)?\\b")
	if not words.any(func(s): return ".lua" in s) or not words.any(func(s): return version.search(s) != null):
		return _fail("vorlage nennt ZK-Datei (.lua) und ZK-Version")
	var result := data.duplicate()
	result["api"] = API_VERSION
	result["ebene"] = int(data["ebene"])
	result["default"] = on if on is bool else on == "an"
	result["tasten"] = keys["list"]
	return {"error": "", "data": result}

# Liste von {aktion, taste|standard, kontext} oder Objekt Aktion -> {taste|standard, kontext}.
static func _keys(id: String, value) -> Dictionary:
	var entries := []
	if value is Dictionary:
		for action in value:
			if not value[action] is Dictionary or value[action].has("aktion"):
				return {"error": "tasten: Eintrag %s ist kein Objekt aus taste und kontext" % action}
			entries.append(value[action].merged({"aktion": action}))
	elif value is Array:
		entries = value
	else:
		return {"error": "tasten ist eine Liste oder ein Objekt"}
	var list := []
	var seen := {}
	for entry in entries:
		if not entry is Dictionary or not entry.get("aktion") is String:
			return {"error": "Taste ohne aktion"}
		var action: String = entry["aktion"]
		if not action.begins_with(id + ".") or action.length() <= id.length() + 1 or seen.has(action):
			return {"error": "Aktion heisst %s.<name> und steht einmal da: %s" % [id, action]}
		seen[action] = true
		if entry.size() != 3 or not (entry.has("taste") or entry.has("standard")) or not entry.has("kontext"):
			return {"error": "%s: genau aktion, taste (oder standard) und kontext" % action}
		var key = entry.get("taste", entry.get("standard"))
		var specs: Array = key if key is Array else [key]
		if not specs.all(func(s): return s is String and not Keys.parse(s).is_empty()):
			return {"error": "%s: ungueltige Taste %s" % [action, key]}
		if not entry["kontext"] is String or not entry["kontext"] in Keys.CONTEXTS:
			return {"error": "%s: unbekannter Kontext %s" % [action, entry["kontext"]]}
		list.append({"aktion": action, "tasten": specs, "kontext": entry["kontext"]})
	return {"list": list}

static func _settings(value) -> String:
	if not value is Array:
		return "einstellungen ist eine Liste"
	var seen := {}
	for entry in value:
		if not entry is Dictionary or not entry.get("schluessel") is String or entry["schluessel"] == "":
			return "Einstellung ohne schluessel"
		var key: String = entry["schluessel"]
		if seen.has(key) or key == Settings.ACTIVE:
			return "schluessel doppelt oder reserviert: %s" % key
		seen[key] = true
		for field in entry:
			if not field in SETTING_FIELDS:
				return "%s: unbekanntes Feld %s" % [key, field]
		for field in ["typ", "standard", "pfad", "quelle"]:
			if not entry.has(field):
				return "%s: Feld fehlt: %s" % [key, field]
		var kind = entry["typ"]
		if not kind is String or not kind in Settings.TYPES:
			return "%s: unbekannter typ %s" % [key, kind]
		if not entry["pfad"] is String or entry["pfad"] == "":
			return "%s: pfad ist der Menueort" % key
		if not entry["quelle"] is String or entry["quelle"] != "godot":
			return "%s: quelle %s wird nicht unterstuetzt (Engine-Optionen folgen mit W11)" % [key, entry["quelle"]]
		var limits = entry.get("bereich")
		if kind == "zahl" and entry.has("bereich"):
			if not limits is Array or not limits.size() in [2, 3] or not limits.all(_number) or limits[0] > limits[1]:
				return "%s: bereich ist [min, max] oder [min, max, schritt]" % key
		elif kind == "auswahl":
			if not limits is Array or limits.is_empty():
				return "%s: bereich nennt die Auswahl" % key
		elif kind != "zahl" and entry.has("bereich"):
			return "%s: bereich gibt es nur bei zahl und auswahl" % key
		if not Settings.valid(entry, entry["standard"]):
			return "%s: standard passt nicht zu typ und bereich" % key
		if entry.has("standard_macos") and not Settings.valid(entry, entry["standard_macos"]):
			return "%s: standard_macos passt nicht zu typ und bereich" % key
	return ""

static func _fail(error: String) -> Dictionary:
	return {"error": error, "data": {}}

static func _name(text: String) -> bool:
	return RegEx.create_from_string("^[a-z][a-z0-9_]*$").search(text) != null

static func _number(v) -> bool:
	return v is int or v is float

static func _int(v) -> bool:
	return v is int or v is float and v == floorf(v)

static func _strings(value) -> Array:
	if value is String:
		return [value]
	var list := []
	if value is Dictionary:
		value = value.keys() + value.values()
	if value is Array:
		for part in value:
			list.append_array(_strings(part))
	return list
