"""S3O (Spring/Recoil-Modell) lesen und als glTF 2.0 schreiben. Nur Formatfakten, eigener Code.

Kopf: "Spring unit\\0", version, radius, height, mid[3], rootPiece, collision, tex1, tex2 (Offsets).
Teil: name, numChildren, children, numVertices, vertices, vertexType, primitive, numIndices, indices,
collision, offset[3]. Vertex: Position, Normale, UV (8 float). Primitive: 0 Dreiecke, 1 Strips, 2 Quads.
Achsen: Recoil-Weltachsen (x Ost, y oben, z Sued, Blick +z) wie im Vertrag; glTF uebernimmt sie 1:1.
"""
import json, math, struct

MAX_PIECES = 512
MAX_VERTS = 200000


def _cstr(data, off):
    if not 0 <= off < len(data):
        return ""
    end = data.find(b"\0", off)
    return data[off:end if end >= 0 else len(data)].decode("latin-1")


def parse(data):
    if data[:12] != b"Spring unit\0":
        raise ValueError("kein S3O")
    version, radius, height, mx, my, mz, root, _coll, t1, t2 = struct.unpack_from("<i5f4i", data, 12)
    pieces = []

    def piece(off, depth):
        if depth > 32 or len(pieces) >= MAX_PIECES or not 0 <= off <= len(data) - 52:
            raise ValueError("S3O-Teilbaum ungueltig")
        name_off, nchild, child_off, nvert, vert_off, _vtype, prim, nidx, idx_off, _c, ox, oy, oz = \
            struct.unpack_from("<10i3f", data, off)
        if not (0 <= nvert <= MAX_VERTS and 0 <= nidx <= 4 * MAX_VERTS and 0 <= nchild <= MAX_PIECES):
            raise ValueError("S3O-Zahlen ungueltig")
        if vert_off + nvert * 32 > len(data) or idx_off + nidx * 4 > len(data) or child_off + nchild * 4 > len(data):
            raise ValueError("S3O-Offsets ausserhalb")
        verts = [struct.unpack_from("<8f", data, vert_off + 32 * i) for i in range(nvert)]
        idx = list(struct.unpack_from("<%di" % nidx, data, idx_off)) if nidx else []
        if any(not 0 <= i < nvert for i in idx):
            raise ValueError("S3O-Index ausserhalb")
        p = {"name": _cstr(data, name_off), "offset": (ox, oy, oz), "verts": verts,
             "tris": triangles(prim, idx), "children": []}
        pieces.append(p)
        for i in range(nchild):
            p["children"].append(piece(struct.unpack_from("<i", data, child_off + 4 * i)[0], depth + 1))
        return p

    return {"version": version, "radius": radius, "height": height, "mid": (mx, my, mz),
            "tex1": _cstr(data, t1), "tex2": _cstr(data, t2), "root": piece(root, 0), "pieces": pieces}


def triangles(prim, idx):
    if prim == 0:
        return [tuple(idx[i:i + 3]) for i in range(0, len(idx) - 2, 3)]
    if prim == 2:
        out = []
        for i in range(0, len(idx) - 3, 4):
            a, b, c, d = idx[i:i + 4]
            out += [(a, b, c), (a, c, d)]
        return out
    if prim == 1:
        out, flip = [], False
        for i in range(len(idx) - 2):
            a, b, c = idx[i:i + 3]
            if -1 in (a, b, c) or a == b or b == c or a == c:
                flip = False
                continue
            out.append((b, a, c) if flip else (a, b, c))
            flip = not flip
        return out
    raise ValueError("S3O-Primitivtyp %d unbekannt" % prim)


def _pad(b, fill=b"\0"):
    return b + fill * (-len(b) % 4)


def to_gltf(model, images, name, flip_winding=False):
    """glTF mit externer .bin; images: {"color": uri, "metal_rough": uri, "emissive": uri}.
    Je Teil ein Knoten (Name, Versatz) mit eigener Flaeche; Hierarchie bleibt fuer Posen erhalten.
    UV: S3O-v zeigt nach oben (Engine dreht DDS), glTF nach unten, also v' = 1 - v."""
    blob, views, accessors, meshes, nodes = bytearray(), [], [], [], []

    def view(data, target):
        views.append({"buffer": 0, "byteOffset": len(blob), "byteLength": len(data), "target": target})
        blob.extend(_pad(data))
        return len(views) - 1

    def accessor(v, ctype, count, kind, lo=None, hi=None):
        a = {"bufferView": v, "componentType": ctype, "count": count, "type": kind}
        if lo is not None:
            a["min"], a["max"] = lo, hi
        accessors.append(a)
        return len(accessors) - 1

    def add(p):
        node = {"name": p["name"] or "piece", "translation": list(p["offset"])}
        nodes.append(node)
        me = len(nodes) - 1
        if p["tris"]:
            vs = p["verts"]
            pos = b"".join(struct.pack("<3f", *v[:3]) for v in vs)
            nrm = []
            for v in vs:
                n = v[3:6]
                ln = math.sqrt(sum(c * c for c in n)) or 1.0
                nrm.append(struct.pack("<3f", *(c / ln for c in n)) if ln > 1e-6 else struct.pack("<3f", 0, 1, 0))
            uv = b"".join(struct.pack("<2f", v[6], 1.0 - v[7]) for v in vs)
            tris = [(a, c, b) for a, b, c in p["tris"]] if flip_winding else p["tris"]
            ind = b"".join(struct.pack("<3I", *t) for t in tris)
            lo = [min(v[i] for v in vs) for i in range(3)]
            hi = [max(v[i] for v in vs) for i in range(3)]
            attrs = {"POSITION": accessor(view(pos, 34962), 5126, len(vs), "VEC3", lo, hi),
                     "NORMAL": accessor(view(b"".join(nrm), 34962), 5126, len(vs), "VEC3"),
                     "TEXCOORD_0": accessor(view(uv, 34962), 5126, len(vs), "VEC2")}
            meshes.append({"name": node["name"], "primitives": [{
                "attributes": attrs, "indices": accessor(view(ind, 34963), 5125, len(tris) * 3, "SCALAR"),
                "material": 0}]})
            node["mesh"] = len(meshes) - 1
        kids = [add(c) for c in p["children"]]
        if kids:
            node["children"] = kids
        return me

    root = add(model["root"])
    gltf = {
        "asset": {"version": "2.0", "generator": "zk-godot tools/zk_assets"},
        "scene": 0, "scenes": [{"nodes": [root]}], "nodes": nodes, "meshes": meshes,
        "materials": [{"name": name, "pbrMetallicRoughness": {
            "baseColorTexture": {"index": 0}, "metallicRoughnessTexture": {"index": 1}},
            "emissiveTexture": {"index": 2}, "emissiveFactor": [1, 1, 1]}],
        "textures": [{"source": 0, "sampler": 0}, {"source": 1, "sampler": 0}, {"source": 2, "sampler": 0}],
        "images": [{"uri": images["color"]}, {"uri": images["metal_rough"]}, {"uri": images["emissive"]}],
        "samplers": [{"magFilter": 9729, "minFilter": 9987}],
        "buffers": [{"uri": name + ".bin", "byteLength": len(blob)}],
        "bufferViews": views, "accessors": accessors,
        "extras": {"radius": model["radius"], "height": model["height"], "mid": list(model["mid"]),
                   "teamcolor": "color.png alpha (Zero-K tex1.a)"},
    }
    return json.dumps(gltf, indent=1).encode(), bytes(blob)


def edge_mask(model, size, angle_deg=35.0, width=2.5):
    """Maske scharfer Modellkanten im UV-Raum (glTF-Ausrichtung, Zeile 0 oben), 0..255 je Pixel.
    Eine Kante gilt als scharf, wenn die Flaechennormalen der Nachbarn mehr als angle_deg abweichen oder
    sie nur an einer Flaeche liegt."""
    limit = math.cos(math.radians(angle_deg))
    img = [bytearray(size) for _ in range(size)]
    for p in model["pieces"]:
        vs = p["verts"]
        edges = {}
        for t in p["tris"]:
            A, B, C = (vs[i][:3] for i in t)
            u = [B[i] - A[i] for i in range(3)]
            w = [C[i] - A[i] for i in range(3)]
            n = (u[1] * w[2] - u[2] * w[1], u[2] * w[0] - u[0] * w[2], u[0] * w[1] - u[1] * w[0])
            ln = math.sqrt(sum(c * c for c in n))
            if ln < 1e-9:
                continue
            n = tuple(c / ln for c in n)
            for a, b in ((t[0], t[1]), (t[1], t[2]), (t[2], t[0])):
                ka, kb = tuple(round(c, 3) for c in vs[a][:3]), tuple(round(c, 3) for c in vs[b][:3])
                key = (ka, kb) if ka < kb else (kb, ka)
                edges.setdefault(key, []).append((n, (vs[a][6], 1.0 - vs[a][7]), (vs[b][6], 1.0 - vs[b][7])))
        for faces in edges.values():
            sharp = len(faces) == 1 or any(sum(x * y for x, y in zip(faces[0][0], f[0])) < limit for f in faces[1:])
            if sharp:
                for _, ua, ub in faces:
                    _line(img, size, ua, ub, width)
    return [bytes(r) for r in img]


def _line(img, size, a, b, width):
    ax, ay, bx, by = a[0] * size, a[1] * size, b[0] * size, b[1] * size
    x0, x1 = int(max(0, min(ax, bx) - width - 1)), int(min(size - 1, max(ax, bx) + width + 1))
    y0, y1 = int(max(0, min(ay, by) - width - 1)), int(min(size - 1, max(ay, by) + width + 1))
    dx, dy = bx - ax, by - ay
    ll = dx * dx + dy * dy
    for y in range(y0, y1 + 1):
        row = img[y]
        for x in range(x0, x1 + 1):
            px, py = x + 0.5, y + 0.5
            t = 0.0 if ll == 0 else max(0.0, min(1.0, ((px - ax) * dx + (py - ay) * dy) / ll))
            d = math.hypot(px - (ax + t * dx), py - (ay + t * dy))
            if d < width:
                v = int(255 * (1.0 - d / width))
                if v > row[x]:
                    row[x] = v
