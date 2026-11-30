extends RefCounted
# Einstellungsspeicher (ADR 0011 W6): user://widgets.cfg, je Widget ein Abschnitt mit "aktiv" und den
# geaenderten Werten. Typen: bool, zahl, auswahl, farbe, taste. Widgets deklarieren Einstellungen nur im
# Manifest; der Nebel (view/fog_control.gd) ist kein Widget und deklariert seine selbst.

signal changed(id: String, key: String)

const Store := preload("res://widgets/host/store.gd")
const Keys := preload("res://widgets/host/keys.gd")
const ACTIVE := "aktiv"
const TYPES := ["bool", "zahl", "auswahl", "farbe", "taste", "liste"]
const LIST_MAX := 256   # entries of a "liste" (unique, non-empty names)
const ENTRY_MAX := 64

var path := "user://widgets.cfg"
var user := ConfigFile.new()
var declared := {}  # id -> {schluessel -> Eintrag aus dem Manifest}
var platform := OS.get_name()  # decides about "standard_macos"; tests set it before declare

func load_user() -> void:
	user = Store.read(path)

func declare(id: String, entries: Array) -> void:
	declared[id] = {}
	for entry in entries:
		# Everything below reads "standard": a stored value wins, and only a deviation is stored.
		if platform == "macOS" and entry.has("standard_macos"):
			entry = entry.merged({"standard": entry["standard_macos"]}, true)
		declared[id][entry["schluessel"]] = entry

# Gueltiger gespeicherter Wert, sonst Standard; null bei unbekanntem Schluessel. farbe liefert Color.
func value(id: String, key: String):
	var entry = declared.get(id, {}).get(key)
	if entry == null:
		return null
	var stored = user.get_value(id, key) if user.has_section_key(id, key) else null
	var result = stored if stored != null and valid(entry, stored) else entry["standard"]
	if result is Array:
		return result.duplicate()
	if entry["typ"] == "farbe" and result is String:
		return Color.html(result)
	return result

# Fehlertext oder ""; ein ungueltiger Wert aendert nichts.
func set_value(id: String, key: String, new_value) -> String:
	var entry = declared.get(id, {}).get(key)
	if entry == null:
		return "Einstellung unbekannt: %s.%s" % [id, key]
	if not valid(entry, new_value):
		return "Wert passt nicht zu %s.%s (%s): %s" % [id, key, entry["typ"], new_value]
	var stored = new_value.to_html() if new_value is Color else new_value
	return _store(id, [key], func():
		if _same(entry, stored, entry["standard"]):
			_erase(id, key)
		else:
			user.set_value(id, key, stored))

func reset(id: String, key: String) -> String:
	if not declared.get(id, {}).has(key):
		return "Einstellung unbekannt: %s.%s" % [id, key]
	return _store(id, [key], func(): _erase(id, key))

# Alle Werte eines Widgets auf Standard; an oder aus bleibt.
func reset_widget(id: String) -> String:
	var keys: Array = declared.get(id, {}).keys()
	return _store(id, keys, func():
		for key in keys:
			_erase(id, key))

func enabled(id: String, standard: bool) -> bool:
	var stored = user.get_value(id, ACTIVE) if user.has_section_key(id, ACTIVE) else null
	return stored if stored is bool else standard

# Mehrere Widgets zugleich ({id: an}), ein Schreibvorgang.
func set_enabled(states: Dictionary) -> String:
	return _store("", [], func():
		for id in states:
			user.set_value(id, ACTIVE, states[id]))

static func valid(entry: Dictionary, v) -> bool:
	var limits = entry.get("bereich")
	match entry["typ"]:
		"bool":
			return v is bool
		"zahl":
			if not (v is int or v is float) or not is_finite(v):
				return false
			return limits == null or v >= limits[0] and v <= limits[1]
		"auswahl":
			return limits is Array and limits.any(func(o): return typeof(o) == typeof(v) and o == v)
		"farbe":
			return v is Color or v is String and Color.html_is_valid(v)
		"taste":
			return v is String and (v == "" or not Keys.parse(v).is_empty())
		"liste":
			return v is Array and v.size() <= LIST_MAX and v.all(func(e): return e is String and e != "" \
				and e.length() <= ENTRY_MAX and v.count(e) == 1)
	return false

static func _same(entry: Dictionary, a, b) -> bool:
	if entry["typ"] == "farbe":
		return Color.html(a).is_equal_approx(Color.html(b))
	return a == b

func _erase(id: String, key: String) -> void:
	if user.has_section_key(id, key):
		user.erase_section_key(id, key)

func _store(id: String, keys: Array, change: Callable) -> String:
	var before := user.encode_to_text()
	var old := keys.map(func(k): return value(id, k))
	change.call()
	var err := Store.write(user, path)
	if err != OK:
		user = ConfigFile.new()
		user.parse(before)
		return "Einstellungen nicht gespeichert: %s" % error_string(err)
	for i in keys.size():
		if value(id, keys[i]) != old[i]:
			changed.emit(id, keys[i])
	return ""
