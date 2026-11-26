extends RefCounted
# Katalog und Metallpunkte der Bridge (Vertrag v1) in festen Typen; ohne Szenenknoten.

const TABS := ["economy", "defence", "special", "factory", "units_factory", "units_mobile"]
const ORDERS := ["move", "fight", "patrol", "attack", "stop", "repair"]
const COLUMNS := 6

var units := {}    # defid -> Typ
var weapons := {}  # Name -> {"aoe": float, "color": Color}
var menu := {}     # defid -> {"tab", "factory", "row", "col"}
var spots := []    # Vector4(x, Hoehe, z, Metall)

func clear() -> void:
	units.clear()
	weapons.clear()
	menu.clear()
	spots.clear()

func load_catalog(msg: Dictionary) -> void:
	units.clear()
	weapons.clear()
	menu.clear()
	var u = msg.get("units")
	if u is Dictionary:
		for defid in u:
			var t = u[defid]
			if not t is Dictionary:
				continue
			var foot = t.get("footprint")
			var size := Vector2(32, 32)
			if foot is Array and foot.size() == 2 and _num(foot[0]) and _num(foot[1]):
				size = Vector2(clampf(foot[0], 8, 1024), clampf(foot[1], 8, 1024))
			units[defid] = {"human": str(t.get("human", defid)), "metal": _float(t.get("metal")),
				"energy": _float(t.get("energy")), "health": _float(t.get("health")), "footprint": size,
				"mobile": t.get("mobile") == true, "builder": t.get("builder") == true,
				"factory": t.get("factory") == true, "extractor": t.get("extractor") == true,
				"build_options": _strings(t.get("build_options")), "orders": _strings(t.get("orders"))}
	var w = msg.get("weapons")
	if w is Dictionary:
		for name in w:
			if not w[name] is Dictionary:
				continue
			var c = w[name].get("color")
			var color := Color(1.0, 0.75, 0.35)
			if c is Array and c.size() == 3 and _num(c[0]) and _num(c[1]) and _num(c[2]):
				color = Color(clampf(c[0], 0, 1), clampf(c[1], 0, 1), clampf(c[2], 0, 1))
			weapons[name] = {"aoe": clampf(_float(w[name].get("aoe")), 0, 1000), "color": color}
	var m = msg.get("menu")
	if m is Dictionary:
		for defid in m:
			var e = m[defid]
			if e is Dictionary and e.get("tab") in TABS and _num(e.get("row")) and _num(e.get("col")):
				menu[defid] = {"tab": e["tab"], "factory": str(e.get("factory", "")),
					"row": int(e["row"]), "col": int(e["col"])}

func load_spots(msg: Dictionary) -> void:
	spots.clear()
	var list = msg.get("spots")
	if list is Array:
		for s in list:
			if s is Array and s.size() == 4 and s.all(_num):
				spots.append(Vector4(s[0], s[1], s[2], s[3]))

func info(defid: String) -> Dictionary:
	return units.get(defid, {})

func human(defid: String) -> String:
	return units[defid]["human"] if units.has(defid) else defid

# Befehle, die ein Typ annimmt; unbekannter Typ: alle ausser repair (die Bridge prueft endgueltig).
func orders_of(defid: String) -> Array:
	return units[defid]["orders"] if units.has(defid) else ["move", "fight", "patrol", "attack", "stop"]

# Schnittmenge der Befehle aller Typen in fester Reihenfolge.
func common_orders(defids: Array) -> Array:
	if defids.is_empty():
		return []
	return ORDERS.filter(func(o): return defids.all(func(d): return o in orders_of(d)))

# Baumenue wie Chili: Reiter -> Liste {"def", "cell": Vector2i(Spalte, Zeile)} fuer die gewaehlten Typen.
func build_menu(defids: Array) -> Dictionary:
	var tabs := {}
	var seen := {}
	for defid in defids:
		var type := info(defid)
		if type.is_empty():
			continue
		for option in type["build_options"]:
			var entry: Dictionary = menu.get(option, {})
			var tab := "units_factory" if type["factory"] else str(entry.get("tab", "units_mobile"))
			if not type["factory"] and tab == "units_factory":
				tab = "units_mobile"
			if seen.has(tab + " " + option):
				continue
			seen[tab + " " + option] = true
			var wish := Vector2i(-1, -1)
			if entry.get("tab") == tab and (tab != "units_factory" or entry.get("factory") in ["", defid]):
				wish = Vector2i(int(entry["col"]) - 1, int(entry["row"]) - 1)
			if not tabs.has(tab):
				tabs[tab] = []
			tabs[tab].append({"def": option, "wish": wish})
	for tab in tabs:
		_place(tabs[tab])
	return tabs

# Wunschplaetze zuerst; Kollisionen und Eintraege ohne Platz fuellen die naechste freie Zelle.
static func _place(entries: Array) -> void:
	var used := {}
	for e in entries:
		var wish: Vector2i = e["wish"]
		if wish.x >= 0 and wish.x < COLUMNS and wish.y >= 0 and wish.y < 6 and not used.has(wish):
			e["cell"] = wish
			used[wish] = true
	var next := 0
	for e in entries:
		if e.has("cell"):
			continue
		while used.has(Vector2i(next % COLUMNS, next / COLUMNS)):
			next += 1
		e["cell"] = Vector2i(next % COLUMNS, next / COLUMNS)
		used[e["cell"]] = true

static func _num(v) -> bool:
	return (v is float or v is int) and is_finite(float(v))

static func _float(v) -> float:
	return float(v) if _num(v) else 0.0

static func _strings(v) -> Array:
	return v.filter(func(s): return s is String) if v is Array else []
