extends RefCounted
# Icons above units (ZK WG.icons of unit_icons.lua; ADR 0011 W3: widgets do not know each other). Suppliers set
# pictures per unit under a name of their own, the widget "unit_status" draws one centred row per unit. A
# supplier clears its names when it stops.

var units := {}    # unit id -> {name -> {"picture": Texture2D, "colour": Color}}
var order := {}    # name -> position in the row, lower further left; names without come last
var pulsing := {}  # name -> true: the icon blinks
var hidden := {}   # name -> true: not shown, the pictures are kept
var layout := 0    # grows when every row has to be written anew: order and pulsing (not for hidden names)
var changed := {}  # unit id -> true: icons set or removed since the drawing widget last looked (it empties this)

func set_order(name: String, position: int) -> void:
	if order.get(name) != position:
		order[name] = position
		layout += 1

func set_pulsing(name: String, on: bool) -> void:
	if on != pulsing.has(name):
		if on:
			pulsing[name] = true
		else:
			pulsing.erase(name)
		layout += 1

func show_name(name: String, on: bool) -> void:
	if on == hidden.has(name):
		if on:
			hidden.erase(name)
		else:
			hidden[name] = true

# picture null removes the icon.
func set_icon(unit: int, name: String, picture: Texture2D, colour := Color.WHITE) -> void:
	var row: Dictionary = units.get(unit, {})
	var old = row.get(name)
	if picture == null:
		if old == null:
			return
		row.erase(name)
		if row.is_empty():
			units.erase(unit)
	elif old != null and old["picture"] == picture and old["colour"] == colour:
		return
	else:
		row[name] = {"picture": picture, "colour": colour}
		units[unit] = row
	changed[unit] = true

func clear_unit(unit: int) -> void:
	if units.erase(unit):
		changed[unit] = true

func clear_name(name: String) -> void:
	for unit in units.keys():
		set_icon(unit, name, null)

# The names that are not hidden, in the order of the row.
func shown_names() -> Array:
	return all_names().filter(func(n): return not hidden.has(n))

# All names, hidden ones among them, in the order of the row.
func all_names() -> Array:
	var names := {}
	for name in order:
		names[name] = true
	for unit in units:
		for name in units[unit]:
			names[name] = true
	var out := names.keys()
	out.sort_custom(func(a, b):
		var first: int = order.get(a, 1000000)
		var second: int = order.get(b, 1000000)
		return String(a) < String(b) if first == second else first < second)
	return out

# The shown icons of a unit from left to right: [{"name", "picture", "colour"}].
func row(unit: int) -> Array:
	var icons: Dictionary = units.get(unit, {})
	return shown_names().filter(func(n): return icons.has(n)).map(func(n): return icons[n].merged({"name": n}))
