"""Metal spots from map data, in the precedence Zero-K documents for its spot finder:

1. spot list of the game for this map (LuaRules/Configs/MetalSpots/<map name>.lua),
2. spot list of the map (mapconfig/map_metal_layout.lua or map_resource_spot_layout.lua),
3. the metal map of the SMF file (own clustering; fewer than 6 spots means no discrete spots).

Colours of the ground texture are never used. All coordinates are elmos.
"""
import math, struct
import luadata

CELL = 16            # elmos per metal map pixel
EXTRACTION = 0.001   # income = sum of (pixel value * maxMetal) within the extractor radius * EXTRACTION
MERGE_LIMIT = 120.0  # clusters closer than this (or the extractor radius, if smaller) are one spot
MIN_SPOTS = 6
MAX_SPOTS = 512
MAX_CLUSTERS = 4096  # merging compares clusters pairwise
MAX_RADIUS = 2000.0  # elmos; the income of a spot is summed over this area
MAX_VALUE = 1e6      # metal values; larger or non-finite ones make the map fail
MAX_NOTES = 10       # dropped spots named one by one


def parse_layout(text):
    """(spots or None, metal value override or None) of a spot list file. Raises luadata.NotLiteral."""
    table = luadata.evaluate(text)
    if not isinstance(table, dict):
        raise luadata.NotLiteral("spot file does not return a table")
    table = luadata.lower_keys(table)
    override = table.get("metalvalueoverride")
    override = override if _number(override) else None
    entries = table.get("spots")
    if entries is None:
        return None, override
    if not isinstance(entries, dict) or len(entries) > MAX_SPOTS:
        raise luadata.NotLiteral("spot list unreadable")
    spots = []
    for key in sorted(k for k in entries if isinstance(k, (int, float))):
        e = entries[key]
        # A list is only used as a whole: a partial list would look complete.
        if not (isinstance(e, dict) and _number(e.get("x")) and _number(e.get("z"))
                and (e.get("metal") is None or _number(e.get("metal")))):
            raise luadata.NotLiteral("spot %r is computed" % key)
        spots.append((float(e["x"]), float(e["z"]), None if e.get("metal") is None else float(e["metal"])))
    if not spots:
        raise luadata.NotLiteral("spot list empty or computed")
    return spots, override


def _number(v):
    return isinstance(v, (int, float)) and not isinstance(v, bool) and math.isfinite(v)


def read_metal_map(smf_bytes, mapx, mapy):
    """(width, height, pixel bytes) of the metal map inside an SMF file."""
    pointer = struct.unpack_from("<i", smf_bytes, 68)[0]
    w, h = mapx // 2, mapy // 2
    if not 0 < pointer <= len(smf_bytes) - w * h:
        raise ValueError("SMF metal map out of range")
    return w, h, smf_bytes[pointer:pointer + w * h]


def income(metal_map, x, z, radius, max_metal):
    w, h, px = metal_map
    total = 0
    for j in range(max(0, int((z - radius) // CELL)), min(h, int((z + radius) // CELL) + 1)):
        for i in range(max(0, int((x - radius) // CELL)), min(w, int((x + radius) // CELL) + 1)):
            if math.hypot((i + 0.5) * CELL - x, (j + 0.5) * CELL - z) < radius:
                total += px[j * w + i]
    return total * max_metal * EXTRACTION


def clusters(metal_map, radius):
    """Spot centres [(x, z)] from connected metal pixels; areas far wider than an extractor are no spots.

    Returns (spots, share of all metal that lies in such wide areas). Raises ValueError for more than
    MAX_CLUSTERS separate areas.
    """
    w, h, px = metal_map
    todo = {i for i, v in enumerate(px) if v}
    widest = max(4.0 * min(radius, MERGE_LIMIT), 192.0)
    found, wide, total = [], 0, 0
    while todo:
        stack = [todo.pop()]
        group = []
        while stack:
            i = stack.pop()
            group.append(i)
            x, y = i % w, i // w
            for ny in range(max(0, y - 1), min(h, y + 2)):
                for nx in range(max(0, x - 1), min(w, x + 2)):
                    j = ny * w + nx
                    if j in todo:
                        todo.remove(j)
                        stack.append(j)
        weight = sum(px[i] for i in group)
        total += weight
        xs, ys = [i % w for i in group], [i // w for i in group]
        if max(max(xs) - min(xs), max(ys) - min(ys)) * CELL + CELL > widest:
            wide += weight
            continue
        if len(found) >= MAX_CLUSTERS:
            raise ValueError("more than %d separate metal areas" % MAX_CLUSTERS)
        found.append((weight, sum((i % w + 0.5) * px[i] for i in group) / weight * CELL,
                      sum((i // w + 0.5) * px[i] for i in group) / weight * CELL))
    merged = []
    reach = min(radius, MERGE_LIMIT)
    for weight, x, z in sorted(found, key=lambda f: (-f[0], f[2], f[1])):
        for s in merged:
            if math.hypot(x - s[1], z - s[2]) < reach:
                n = s[0] + weight
                s[1], s[2], s[0] = (s[1] * s[0] + x * weight) / n, (s[2] * s[0] + z * weight) / n, n
                break
        else:
            merged.append([weight, x, z])
    return [(s[1], s[2]) for s in merged], (wide / total if total else 0.0)


def resolve(size, metal_map, max_metal, radius, game_text=None, map_text=None, map_file=None):
    """Spots of a map: {"source", "spots": [[x, z, metal]], "notes": [...]}."""
    if not (0 < radius <= MAX_RADIUS and abs(max_metal) <= MAX_VALUE):
        raise ValueError("extractor radius %g or metal factor %g out of range" % (radius, max_metal))
    notes, parsed = [], {}
    for key, text in (("game", game_text), ("map", map_text)):
        if text is None:
            continue
        try:
            parsed[key] = parse_layout(text)
        except (luadata.NotLiteral, ValueError) as e:
            notes.append("%s spot file not usable without running it: %s" % (key, e))
    game_spots, game_override = parsed.get("game", (None, None))
    map_spots, map_override = parsed.get("map", (None, None))
    override = game_override if game_override is not None else map_override
    if game_spots:
        source, raw = "game config", [(x, z, game_override if game_override is not None else m)
                                      for x, z, m in game_spots]
    elif map_spots:
        source = "map file %s" % (map_file or "")
        raw = [(x, z, game_override if game_override is not None else (m if m is not None else map_override))
               for x, z, m in map_spots]
    else:
        try:
            centres, wide = clusters(metal_map, radius)
        except ValueError as e:
            return {"source": "none", "spots": [], "notes": notes + ["metal map has no discrete spots (%s)" % e]}
        if wide > 0.5 or len(centres) < MIN_SPOTS:
            notes.append("metal map has no discrete spots (%d clusters, %d%% of the metal in wide areas)"
                         % (len(centres), round(wide * 100)))
            return {"source": "none", "spots": [], "notes": notes}
        source, raw = "metal map", [(x, z, override) for x, z in centres]
    spots, outside = [], 0
    for x, z, value in raw:
        if not (0 <= x <= size[0] and 0 <= z <= size[1]):
            outside += 1
            if outside <= MAX_NOTES:
                notes.append("spot outside the map dropped: %.6g, %.6g" % (x, z))
            continue
        if value is None:
            value = income(metal_map, x, z, radius, max_metal) or 2.0  # Zero-K default for an empty spot
        if not abs(value) <= MAX_VALUE:  # false for inf and nan too
            raise ValueError("metal value %g of a spot out of range" % value)
        spots.append([round(x, 1), round(z, 1), round(value, 3)])
    if outside > MAX_NOTES:
        notes.append("%d spots outside the map dropped in total" % outside)
    if len(spots) > MAX_SPOTS:
        notes.append("%d spots, only %d kept" % (len(spots), MAX_SPOTS))
    return {"source": source.strip(), "spots": sorted(spots[:MAX_SPOTS], key=lambda s: (s[1], s[0])), "notes": notes}
