extends RefCounted
# Rechnet gezogene Befehlslinien wie Zero-K "Custom Formations" (cmd_customformations2.lua): Zielpunkte in
# gleichem Abstand, Einheitentypen gleichmaessig verteilt, kurze Wege; eine einzelne Einheit faehrt die Linie
# als Wegpunkte ab. Linien sind Bodenpunkte (Vector3), gemessen wird in der Ebene. Ohne Zustand.

const MIN_LENGTH := 20.0    # Elmos: kuerzer zaehlt als einfacher Klick
const SAMPLE := 4.0         # Mindestabstand neuer Linienpunkte
const MAX_SAMPLES := 4096
const PATH_SPACING := 50.0  # Wegpunktabstand einer einzelnen Einheit
const MAX_PATH := 64        # Wegpunkte je Linie; laengere Linien bekommen groessere Abstaende
const MAX_PASSES := 12      # Tauschrunden der Zuordnung
const RANK_GAP := 100.0     # Abstand zweier Formationsraenge (ZK "rank_gap")
const DEFAULT_RANK := 2

static func extend(line: Array, point: Vector3) -> void:
	if line.is_empty() or (line.size() < MAX_SAMPLES and _flat(line[-1]).distance_to(_flat(point)) >= SAMPLE):
		line.append(point)

static func length(line: Array) -> float:
	var total := 0.0
	for i in range(1, line.size()):
		total += _flat(line[i - 1]).distance_to(_flat(line[i]))
	return total

# count Punkte in gleichem Abstand, der erste am Anfang, der letzte am Ende; ein einzelner in der Mitte.
static func nodes(line: Array, count: int) -> Array:
	if line.is_empty() or count < 1:
		return []
	var total := length(line)
	var out := []
	var segment := 1
	var before := 0.0  # Laenge bis zum Beginn des Abschnitts
	for i in count:
		var wanted := total * 0.5 if count == 1 else total * i / (count - 1)
		while segment < line.size() - 1 and before + _flat(line[segment - 1]).distance_to(_flat(line[segment])) < wanted:
			before += _flat(line[segment - 1]).distance_to(_flat(line[segment]))
			segment += 1
		if line.size() == 1:
			out.append(line[0])
			continue
		var a: Vector3 = line[segment - 1]
		var b: Vector3 = line[segment]
		var part := _flat(a).distance_to(_flat(b))
		out.append(a.lerp(b, clampf((wanted - before) / part, 0.0, 1.0) if part > 0.0 else 0.0))
	return out

# Wegpunkte einer einzelnen Einheit: Anfang, Ende und dazwischen mindestens PATH_SPACING Abstand.
static func path(line: Array) -> Array:
	var total := length(line)
	return nodes(line, clampi(int(total / PATH_SPACING) + 1, 2, MAX_PATH))

# Linie um offset Elmos zur Seite versetzt (ZK: Linie von West nach Ost rueckt nach Sueden, +z); je Punkt
# zaehlt die Richtung seines Abschnitts. limit (Kartengroesse): Punkte bleiben auf der Karte.
static func shifted(line: Array, points: Array, offset: float, limit := Vector2.ZERO) -> Array:
	if offset == 0.0 or line.size() < 2:
		return points
	var segment := 1
	var out := []
	for p in points:  # Punkte in Linienreihenfolge
		while segment < line.size() - 1 and Geometry2D.get_closest_point_to_segment(_flat(p),
				_flat(line[segment - 1]), _flat(line[segment])).distance_to(_flat(p)) > 0.01:
			segment += 1
		var d := _flat(line[segment - 1]) - _flat(line[segment])
		var side := Vector2(d.y, -d.x).normalized() * offset
		var at: Vector3 = p + Vector3(side.x, 0, side.y)
		if limit != Vector2.ZERO:
			at = Vector3(clampf(at.x, 0.0, limit.x), at.y, clampf(at.z, 0.0, limit.y))
		out.append(at)
	return out

# Zielpunkte je Rang wie ZK GetFormationNodes: der hoechste vorhandene Rang steht auf der Linie, jeder
# niedrigere RANK_GAP weiter seitlich. ranks: Rang je Einheit. Liefert {Rang: Punkte}.
static func rank_nodes(line: Array, ranks: Array, limit := Vector2.ZERO) -> Dictionary:
	var count := {}
	for r in ranks:
		count[r] = count.get(r, 0) + 1
	var top: int = ranks.max() if not ranks.is_empty() else 0
	var out := {}
	for r in count:
		out[r] = shifted(line, nodes(line, count[r]), RANK_GAP * (top - r), limit)
	return out

# units: [{"id", "def", "from": Vector3, "rank" (fehlt: 2)}]. Liefert [[id, Ziel], ...]: bei mehreren Einheiten je genau ein
# eigenes Ziel, bei einer die Wegpunkte in Reihenfolge.
static func plan(units: Array, line: Array, limit := Vector2.ZERO) -> Array:
	if units.is_empty() or line.is_empty():
		return []
	if units.size() == 1:
		return path(line).map(func(p): return [units[0]["id"], p])
	var along := _flat(line[-1]) - _flat(line[0])
	if along.length() < 1.0:
		along = Vector2.RIGHT
	var spots := rank_nodes(line, units.map(func(u): return u.get("rank", DEFAULT_RANK)), limit)
	var order := spots.keys()
	order.sort()
	var out := []
	for r in order:
		var ranked := units.filter(func(u): return u.get("rank", DEFAULT_RANK) == r)
		out.append_array(_assign(ranked, spots[r], along))
	return out

# Einheiten eines Rangs auf dessen Punkte: Typen verteilen, dann kurze Wege.
static func _assign(units: Array, spots: Array, along: Vector2) -> Array:
	var groups := _groups(units)
	var shares := _share(groups.map(func(g): return g.size()), spots.size())
	var out := []
	for g in groups.size():
		var targets: Array = shares[g].map(func(i): return spots[i])
		var order := _match(groups[g], targets, along)
		for k in groups[g].size():
			out.append([groups[g][k]["id"], targets[order[k]]])
	return out

# Gruppen je Typ; Einzelstuecke gehen in der groessten Gruppe auf (Zero-K "ignorespreadsize" 1).
static func _groups(units: Array) -> Array:
	var by_def := {}
	for u in units:
		if not by_def.has(u["def"]):
			by_def[u["def"]] = []
		by_def[u["def"]].append(u)
	var largest: Array = []
	for g in by_def.values():
		if g.size() > largest.size():
			largest = g
	if largest.size() <= 1:
		return [units.duplicate()]
	var out := [largest]
	var rest := []
	for g in by_def.values():
		if is_same(g, largest):
			continue
		if g.size() <= 1:
			rest.append_array(g)
		else:
			out.append(g)
	largest.append_array(rest)
	return out

# Punktnummern 0..count-1 so auf die Gruppen verteilen, dass jede Gruppe die ganze Linie gleichmaessig belegt.
static func _share(sizes: Array, count: int) -> Array:
	var out := sizes.map(func(_n): return [])
	for node in count:
		var best := -1
		var best_at := INF
		for g in sizes.size():
			if out[g].size() >= sizes[g]:
				continue
			var half: float = 0.5 / sizes[g]
			var at: float = out[g].size() * (1.0 + half) / (sizes[g] + 1) + half
			if at < best_at:
				best = g
				best_at = at
		out[best].append(node)
	return out

# Zielnummer je Einheit: erst in Linienrichtung sortiert (kreuzt nicht), dann paarweise tauschen,
# solange die Summe der Wege sinkt.
static func _match(units: Array, targets: Array, along: Vector2) -> Array:
	var n := units.size()
	var from := PackedVector2Array(units.map(func(u): return _flat(u["from"])))
	var to := PackedVector2Array(targets.map(func(p): return _flat(p)))
	var ranked := range(n)
	ranked.sort_custom(func(a, b): return from[a].dot(along) < from[b].dot(along))
	var slots := range(n)
	slots.sort_custom(func(a, b): return to[a].dot(along) < to[b].dot(along))
	var order := []
	order.resize(n)
	var cost := PackedFloat32Array()
	cost.resize(n)
	for k in n:
		order[ranked[k]] = slots[k]
		cost[ranked[k]] = from[ranked[k]].distance_to(to[slots[k]])
	for _pass in MAX_PASSES:
		var better := false
		for a in n:
			for b in range(a + 1, n):
				var at_a := from[a].distance_to(to[order[b]])
				var at_b := from[b].distance_to(to[order[a]])
				if at_a + at_b < cost[a] + cost[b] - 0.01:
					var swap: int = order[a]
					order[a] = order[b]
					order[b] = swap
					cost[a] = at_a
					cost[b] = at_b
					better = true
		if not better:
			break
	return order

static func _flat(p: Vector3) -> Vector2:
	return Vector2(p.x, p.z)
