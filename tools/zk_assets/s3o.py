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


def tangents(verts, tris, uvs):
    """Tangenten je Vertex (xyz, w Vorzeichen der Bitangente) aus Dreiecken und UV (glTF-Ausrichtung, v nach unten)."""
    acc = [[0.0] * 6 for _ in verts]
    for t in tris:
        (a, b, c) = t
        p0, p1, p2 = verts[a][:3], verts[b][:3], verts[c][:3]
        (u0, v0), (u1, v1), (u2, v2) = uvs[a], uvs[b], uvs[c]
        e1 = [p1[i] - p0[i] for i in range(3)]
        e2 = [p2[i] - p0[i] for i in range(3)]
        du1, dv1, du2, dv2 = u1 - u0, v1 - v0, u2 - u0, v2 - v0
        det = du1 * dv2 - du2 * dv1
        if abs(det) < 1e-12:
            continue
        r = 1.0 / det
        sd = [(e1[i] * dv2 - e2[i] * dv1) * r for i in range(3)]
        td = [(e2[i] * du1 - e1[i] * du2) * r for i in range(3)]
        for k in t:
            for i in range(3):
                acc[k][i] += sd[i]
                acc[k][3 + i] += td[i]
    out = []
    for v, a in zip(verts, acc):
        n = v[3:6]
        ln = math.sqrt(sum(c * c for c in n)) or 1.0
        n = [c / ln for c in n]
        t = a[:3]
        d = sum(t[i] * n[i] for i in range(3))
        t = [t[i] - n[i] * d for i in range(3)]
        lt = math.sqrt(sum(c * c for c in t))
        if lt < 1e-9:  # ohne brauchbare UV: beliebige Senkrechte
            t = [1.0, 0.0, 0.0] if abs(n[0]) < 0.9 else [0.0, 1.0, 0.0]
            d = sum(t[i] * n[i] for i in range(3))
            t = [t[i] - n[i] * d for i in range(3)]
            lt = math.sqrt(sum(c * c for c in t)) or 1.0
        t = [c / lt for c in t]
        cr = (n[1] * t[2] - n[2] * t[1], n[2] * t[0] - n[0] * t[2], n[0] * t[1] - n[1] * t[0])
        # glTF: Bitangente = cross(N, T) * w zeigt im Bild nach oben (Richtung abnehmendes glTF-v).
        w = 1.0 if sum(cr[i] * a[3 + i] for i in range(3)) < 0.0 else -1.0
        out.append((t[0], t[1], t[2], w))
    return out


def to_gltf(model, images, name, flip_winding=False, flip_v=True):
    """glTF mit externer .bin; images: {"color": uri, "metal_rough": uri, "emissive": uri[, "normal": uri]}.
    Je Teil ein Knoten (Name, Versatz) mit eigener Flaeche; Hierarchie bleibt fuer Posen erhalten.
    UV: S3O-v zeigt nach oben (Engine dreht DDS), glTF nach unten, also v' = 1 - v (flip_v).
    Tangenten werden immer geschrieben (Normalkarten im Client)."""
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
            uvs = [(v[6], 1.0 - v[7] if flip_v else v[7]) for v in vs]
            uv = b"".join(struct.pack("<2f", *t) for t in uvs)
            tris = [(a, c, b) for a, b, c in p["tris"]] if flip_winding else p["tris"]
            tan = b"".join(struct.pack("<4f", *t) for t in tangents(vs, tris, uvs))
            ind = b"".join(struct.pack("<3I", *t) for t in tris)
            lo = [min(v[i] for v in vs) for i in range(3)]
            hi = [max(v[i] for v in vs) for i in range(3)]
            attrs = {"POSITION": accessor(view(pos, 34962), 5126, len(vs), "VEC3", lo, hi),
                     "NORMAL": accessor(view(b"".join(nrm), 34962), 5126, len(vs), "VEC3"),
                     "TANGENT": accessor(view(tan, 34962), 5126, len(vs), "VEC4"),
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
    material = {"name": name, "pbrMetallicRoughness": {
        "baseColorTexture": {"index": 0}, "metallicRoughnessTexture": {"index": 1}},
        "emissiveTexture": {"index": 2}, "emissiveFactor": [1, 1, 1]}
    textures = [{"source": 0, "sampler": 0}, {"source": 1, "sampler": 0}, {"source": 2, "sampler": 0}]
    uris = [{"uri": images["color"]}, {"uri": images["metal_rough"]}, {"uri": images["emissive"]}]
    if images.get("normal"):
        material["normalTexture"] = {"index": 3}
        textures.append({"source": 3, "sampler": 0})
        uris.append({"uri": images["normal"]})
    gltf = {
        "asset": {"version": "2.0", "generator": "zk-godot tools/zk_assets"},
        "scene": 0, "scenes": [{"nodes": [root]}], "nodes": nodes, "meshes": meshes,
        "materials": [material], "textures": textures, "images": uris,
        "samplers": [{"magFilter": 9729, "minFilter": 9987}],
        "buffers": [{"uri": name + ".bin", "byteLength": len(blob)}],
        "bufferViews": views, "accessors": accessors,
        "extras": {"radius": model["radius"], "height": model["height"], "mid": list(model["mid"]),
                   "teamcolor": "color.png alpha (Zero-K tex1.a)"},
    }
    return json.dumps(gltf, indent=1).encode(), bytes(blob)
