"""Collada (.dae) wie in Zero-K (Blender-Export, statisch, ohne Skin) in das Modellformat von s3o.parse.

Gelesen werden library_geometries (triangles, polylist), library_visual_scenes (matrix, translate, rotate,
scale, instance_geometry) und die Begleitdatei <name>.dae.lua (tex1, tex2, midpos, radius, height, Versatz
der Wurzel). Drehungen und Skalierung werden in die Vertices eingerechnet, Teile behalten nur einen Versatz
(wie S3O), damit das Gangbild im Client gleich arbeitet. Z_UP wird nach Recoil-Achsen gedreht (x, z, -y),
wie es Assimp beim Laden tut. Eingaben sind fremde Daten: Groessen und Verweise werden geprueft.
"""
import math, re
import xml.etree.ElementTree as ET

MAX_BYTES = 16 * 1024 * 1024
MAX_PIECES = 512
MAX_VERTS = 200000
NS = "{http://www.collada.org/2005/11/COLLADASchema}"


def _floats(text, limit=4 * MAX_VERTS * 3):
    vals = (text or "").split()
    if len(vals) > limit:
        raise ValueError("DAE-Feld zu gross")
    out = [float(v) for v in vals]
    if any(not math.isfinite(v) for v in out):
        raise ValueError("DAE-Zahl ungueltig")
    return out


def _ints(text, limit=12 * MAX_VERTS):
    vals = (text or "").split()
    if len(vals) > limit:
        raise ValueError("DAE-Feld zu gross")
    return [int(v) for v in vals]


def _mul(a, b):
    return [[sum(a[i][k] * b[k][j] for k in range(4)) for j in range(4)] for i in range(4)]


def _ident():
    return [[1.0 if i == j else 0.0 for j in range(4)] for i in range(4)]


def _local_matrix(node):
    m = _ident()
    for el in node:
        tag = el.tag.replace(NS, "")
        v = None
        if tag == "matrix":
            f = _floats(el.text, 16)
            if len(f) != 16:
                raise ValueError("DAE-Matrix ungueltig")
            v = [f[0:4], f[4:8], f[8:12], f[12:16]]
        elif tag == "translate":
            x, y, z = (_floats(el.text, 3) + [0, 0, 0])[:3]
            v = [[1, 0, 0, x], [0, 1, 0, y], [0, 0, 1, z], [0, 0, 0, 1]]
        elif tag == "scale":
            x, y, z = (_floats(el.text, 3) + [1, 1, 1])[:3]
            v = [[x, 0, 0, 0], [0, y, 0, 0], [0, 0, z, 0], [0, 0, 0, 1]]
        elif tag == "rotate":
            x, y, z, a = (_floats(el.text, 4) + [0, 0, 1, 0])[:4]
            ln = math.sqrt(x * x + y * y + z * z) or 1.0
            x, y, z = x / ln, y / ln, z / ln
            c, s = math.cos(math.radians(a)), math.sin(math.radians(a))
            t = 1 - c
            v = [[t * x * x + c, t * x * y - s * z, t * x * z + s * y, 0],
                 [t * x * y + s * z, t * y * y + c, t * y * z - s * x, 0],
                 [t * x * z - s * y, t * y * z + s * x, t * z * z + c, 0], [0, 0, 0, 1]]
        if v is not None:
            m = _mul(m, v)
    return m


def _apply(m, p, w=1.0):
    return [m[i][0] * p[0] + m[i][1] * p[1] + m[i][2] * p[2] + m[i][3] * w for i in range(3)]


def _geometries(root):
    """id -> (verts [x y z nx ny nz u v], tris)"""
    out = {}
    lib = root.find(NS + "library_geometries")
    if lib is None:
        return out
    for geo in lib.findall(NS + "geometry"):
        mesh = geo.find(NS + "mesh")
        if mesh is None:
            continue
        sources = {}
        for src in mesh.findall(NS + "source"):
            arr = src.find(NS + "float_array")
            acc = src.find(NS + "technique_common/" + NS + "accessor")
            if arr is None or acc is None:
                continue
            stride = int(acc.get("stride", "1"))
            if not 1 <= stride <= 4:
                raise ValueError("DAE-Stride ungueltig")
            vals = _floats(arr.text)
            sources["#" + src.get("id", "")] = [vals[i:i + stride] for i in range(0, len(vals) - stride + 1, stride)]
        vmap = {}
        for vert in mesh.findall(NS + "vertices"):
            for inp in vert.findall(NS + "input"):
                if inp.get("semantic") == "POSITION":
                    vmap["#" + vert.get("id", "")] = inp.get("source")
        verts, tris, index = [], [], {}
        for prim in list(mesh.findall(NS + "triangles")) + list(mesh.findall(NS + "polylist")):
            inputs = {}
            width = 0
            for inp in prim.findall(NS + "input"):
                off = int(inp.get("offset", "0"))
                width = max(width, off + 1)
                sem = inp.get("semantic")
                src = inp.get("source")
                if sem == "VERTEX":
                    src = vmap.get(src, src)
                if sem in ("VERTEX", "NORMAL") or (sem == "TEXCOORD" and "TEXCOORD" not in inputs):
                    inputs[sem] = (off, sources.get(src))
            if inputs.get("VERTEX", (0, None))[1] is None:
                raise ValueError("DAE ohne Positionen")
            p = _ints(prim.findtext(NS + "p"))
            counts = _ints(prim.findtext(NS + "vcount")) if prim.tag == NS + "polylist" else None
            corners = len(p) // width
            if counts is None:
                counts = [3] * (corners // 3)
            if sum(counts) > corners:
                raise ValueError("DAE-Indizes zu kurz")
            pos = 0
            for n in counts:
                ids = []
                for k in range(n):
                    base = (pos + k) * width
                    key = tuple(p[base:base + width])
                    if key not in index:
                        def get(sem, size, default):
                            if sem not in inputs or inputs[sem][1] is None:
                                return default
                            off, data = inputs[sem]
                            i = key[off]
                            if not 0 <= i < len(data):
                                raise ValueError("DAE-Index ausserhalb")
                            return (list(data[i]) + list(default))[:size]
                        index[key] = len(verts)
                        verts.append(get("VERTEX", 3, [0, 0, 0]) + get("NORMAL", 3, [0, 1, 0]) + get("TEXCOORD", 2, [0, 0]))
                        if len(verts) > MAX_VERTS:
                            raise ValueError("DAE zu viele Vertices")
                    ids.append(index[key])
                for k in range(1, n - 1):
                    tris.append((ids[0], ids[k], ids[k + 1]))
                pos += n
        out["#" + geo.get("id", "")] = (verts, tris)
    return out


def lua_info(text):
    """Werte der Begleitdatei (Lua-Tabelle, nur einfache Felder)."""
    def s(key):
        m = re.search(r"\b%s\s*=\s*\"([^\"]*)\"" % key, text)
        return m.group(1) if m else ""
    def vec(key):
        m = re.search(r"\b%s\s*=\s*\{([^}]*)\}" % key, text)
        return [float(v) for v in m.group(1).split(",")] if m else None
    def num(key):
        m = re.search(r"\b%s\s*=\s*([-0-9.]+)" % key, text)
        return float(m.group(1)) if m else None
    offsets = {name: [float(v) for v in vals.split(",")]
               for name, vals in re.findall(r"(\w+)\s*=\s*\{\s*offset\s*=\s*\{([^}]*)\}", text)}
    return {"tex1": s("tex1"), "tex2": s("tex2"), "mid": vec("midpos") or [0, 0, 0], "radius": num("radius") or 20.0,
            "height": num("height") or 30.0, "offsets": offsets,
            "invertteamcolor": bool(re.search(r"invertteamcolor\s*=\s*true", text))}


def parse(data, lua_text=""):
    if len(data) > MAX_BYTES or b"<!ENTITY" in data or b"<!DOCTYPE" in data:
        raise ValueError("DAE abgelehnt")
    root = ET.fromstring(data)
    info = lua_info(lua_text)
    geos = _geometries(root)
    up = (root.findtext(NS + "asset/" + NS + "up_axis") or "Y_UP").strip()
    conv = [[1, 0, 0, 0], [0, 0, 1, 0], [0, -1, 0, 0], [0, 0, 0, 1]] if up == "Z_UP" else _ident()
    scene = root.find(NS + "library_visual_scenes/" + NS + "visual_scene")
    if scene is None:
        raise ValueError("DAE ohne Szene")
    pieces = []

    def piece(node, parent_world, parent_pos, depth):
        if depth > 32 or len(pieces) >= MAX_PIECES:
            raise ValueError("DAE-Baum zu tief oder zu gross")
        world = _mul(parent_world, _local_matrix(node))
        pos = _apply(world, (0, 0, 0))
        name = node.get("name") or node.get("id") or "piece"
        if name in info["offsets"]:  # Versatz aus der Begleitdatei (Recoil-Achsen, relativ zum Elternteil)
            o = (info["offsets"][name] + [0, 0, 0])[:3]
            pos = [parent_pos[i] + o[i] for i in range(3)]
            world = [row[:] for row in world]
            for i in range(3):
                world[i][3] = pos[i]
        verts, tris = [], []
        lin = [[world[i][j] for j in range(3)] + [0.0] for i in range(3)] + [[0, 0, 0, 1]]
        for inst in node.findall(NS + "instance_geometry"):
            g = geos.get(inst.get("url", ""))
            if not g:
                continue
            base = len(verts)
            for v in g[0]:
                p = _apply(lin, v[:3])
                n = _apply(lin, v[3:6], 0.0)
                ln = math.sqrt(sum(c * c for c in n)) or 1.0
                verts.append(tuple(p) + tuple(c / ln for c in n) + (v[6], v[7]))
            tris += [(a + base, b + base, c + base) for a, b, c in g[1]]
        # Spiegelnde Matrizen (Determinante < 0) drehen die Windung um.
        det = (lin[0][0] * (lin[1][1] * lin[2][2] - lin[1][2] * lin[2][1]) - lin[0][1] * (lin[1][0] * lin[2][2] - lin[1][2] * lin[2][0])
               + lin[0][2] * (lin[1][0] * lin[2][1] - lin[1][1] * lin[2][0]))
        if det < 0:
            tris = [(a, c, b) for a, b, c in tris]
        p = {"name": name, "offset": tuple(pos[i] - parent_pos[i] for i in range(3)), "verts": verts, "tris": tris,
             "children": []}
        pieces.append(p)
        for child in node.findall(NS + "node"):
            p["children"].append(piece(child, world, pos, depth + 1))
        return p

    # Wurzel wie bei Assimp: Knoten der Szene; Versatz "Scene" aus der Begleitdatei.
    top = {"name": scene.get("name") or "Scene", "verts": [], "tris": [], "children": []}
    o = (info["offsets"].get(top["name"], [0, 0, 0]) + [0, 0, 0])[:3]
    top["offset"] = tuple(o)
    pieces.append(top)
    start = [row[:] for row in conv]
    for i in range(3):
        start[i][3] = o[i]
    for node in scene.findall(NS + "node"):
        top["children"].append(piece(node, start, o, 1))
    return {"version": 0, "radius": info["radius"], "height": info["height"], "mid": tuple(info["mid"]),
            "tex1": info["tex1"], "tex2": info["tex2"], "root": top, "pieces": pieces,
            "invertteamcolor": info["invertteamcolor"]}
