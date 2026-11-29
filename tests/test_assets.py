#!/usr/bin/env python3
"""Tests fuer tools/zk_assets (eigene Minidaten, ohne Zero-K) und fuer assets-extern/ (Herkunft je Datei).
Start: python3 -I tests/test_assets.py"""
import contextlib, csv, gzip, hashlib, io, json, os, re, struct, sys, tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "tools", "zk_assets"))
import convert, dae, icons, images, rapid, s3o, smf, spots  # noqa: E402

EXTERN = os.path.join(ROOT, "assets-extern")


def raises(fn, *a):
    try:
        fn(*a)
    except (ValueError, KeyError, struct.error):
        return True
    return False


def make_s3o(prim=2):
    """Zwei Teile: Wurzel mit Quad, Kind mit Dreieck; Texturnamen t1/t2."""
    head = 52
    verts_root = [(0, 0, 0, 0, 1, 0, 0, 0), (1, 0, 0, 0, 1, 0, 1, 0), (1, 0, 1, 0, 1, 0, 1, 1), (0, 0, 1, 0, 1, 0, 0, 1)]
    verts_kid = [(0, 0, 0, 0, 0, 1, 0, 0), (1, 0, 0, 0, 0, 1, 1, 0), (0, 1, 0, 0, 0, 1, 0, 1)]
    blob = bytearray(b"\0" * head)
    def add(b):
        off = len(blob); blob.extend(b); return off
    n_root, n_kid = add(b"base\0"), add(b"kid\0")
    t1, t2 = add(b"t1.dds\0"), add(b"t2.dds\0")
    v_root = add(b"".join(struct.pack("<8f", *v) for v in verts_root))
    i_root = add(struct.pack("<4i", 0, 1, 2, 3) if prim == 2 else struct.pack("<6i", 0, 1, 2, 0, 2, 3))
    v_kid = add(b"".join(struct.pack("<8f", *v) for v in verts_kid))
    i_kid = add(struct.pack("<3i", 0, 1, 2))
    kid = add(struct.pack("<10i3f", n_kid, 0, 0, 3, v_kid, 0, 0, 3, i_kid, 0, 0.0, 2.0, 0.0))
    table = add(struct.pack("<i", kid))
    root = add(struct.pack("<10i3f", n_root, 1, table, 4, v_root, 0, prim, 4 if prim == 2 else 6, i_root, 0, 1.0, 0.0, 0.0))
    blob[:head] = b"Spring unit\0" + struct.pack("<i5f4i", 0, 5.0, 3.0, 0.0, 1.0, 0.0, root, 0, t1, t2)
    return bytes(blob)


def test_s3o_parse_and_gltf():
    m = s3o.parse(make_s3o())
    assert (m["tex1"], m["tex2"]) == ("t1.dds", "t2.dds")
    assert [p["name"] for p in m["pieces"]] == ["base", "kid"]
    assert m["root"]["tris"] == [(0, 1, 2), (0, 2, 3)]  # Quad in zwei Dreiecke
    g, blob = s3o.to_gltf(m, {"color": "c.png", "metal_rough": "m.png", "emissive": "e.png"}, "x")
    g = json.loads(g)
    assert [n["name"] for n in g["nodes"]] == ["base", "kid"] and g["nodes"][0]["children"] == [1]
    assert g["nodes"][1]["translation"] == [0.0, 2.0, 0.0]
    assert g["buffers"][0]["byteLength"] == len(blob)
    uv = g["accessors"][g["meshes"][0]["primitives"][0]["attributes"]["TEXCOORD_0"]]
    view = g["bufferViews"][uv["bufferView"]]
    first = struct.unpack_from("<2f", blob, view["byteOffset"])
    assert first == (0.0, 1.0)  # v gespiegelt (S3O unten, glTF oben)


def test_s3o_rejects_broken():
    good = make_s3o()
    assert raises(s3o.parse, b"Spring unix\0" + good[12:])
    bad = bytearray(good)
    struct.pack_into("<i", bad, 36, len(good) + 100)  # Wurzel ausserhalb
    assert raises(s3o.parse, bytes(bad))
    m = s3o.parse(make_s3o(prim=0))
    assert len(m["root"]["tris"]) == 2
    assert raises(s3o.triangles, 7, [0, 1, 2])


def test_tangents_and_normal_texture():
    # Ebenes Quad (Normale +y), glTF-u entlang +x, glTF-v (nach unten) entlang +z:
    # Bitangente = cross(N, T) * w muss im Bild nach oben zeigen (-z), also w = +1.
    verts = [(0, 0, 0, 0, 1, 0, 0, 0), (1, 0, 0, 0, 1, 0, 1, 0), (1, 0, 1, 0, 1, 0, 1, 1), (0, 0, 1, 0, 1, 0, 0, 1)]
    uvs = [(v[6], v[7]) for v in verts]
    t = s3o.tangents(verts, [(0, 1, 2), (0, 2, 3)], uvs)
    assert all(abs(a[0] - 1) < 1e-6 and abs(a[1]) < 1e-6 and abs(a[2]) < 1e-6 and a[3] == 1.0 for a in t), t
    flipped = s3o.tangents(verts, [(0, 1, 2), (0, 2, 3)], [(u, 1 - v) for u, v in uvs])
    assert all(a[3] == -1.0 for a in flipped)  # v umgedreht: Bitangente andersherum
    m = s3o.parse(make_s3o())
    g = json.loads(s3o.to_gltf(m, {"color": "c.png", "metal_rough": "m.png", "emissive": "e.png", "normal": "n.png"}, "x")[0])
    assert g["materials"][0]["normalTexture"] == {"index": 3} and g["images"][3] == {"uri": "n.png"}
    assert "TANGENT" in g["meshes"][0]["primitives"][0]["attributes"]
    g = json.loads(s3o.to_gltf(m, {"color": "c.png", "metal_rough": "m.png", "emissive": "e.png"}, "x")[0])
    assert "normalTexture" not in g["materials"][0] and len(g["images"]) == 3


DAE = b"""<?xml version="1.0" encoding="utf-8"?>
<COLLADA xmlns="http://www.collada.org/2005/11/COLLADASchema" version="1.4.1">
 <asset><up_axis>Z_UP</up_axis></asset>
 <library_geometries><geometry id="g-mesh"><mesh>
  <source id="g-pos"><float_array id="g-pos-a" count="9">0 0 0 1 0 0 0 1 0</float_array>
   <technique_common><accessor source="#g-pos-a" count="3" stride="3"/></technique_common></source>
  <source id="g-nrm"><float_array id="g-nrm-a" count="3">0 0 1</float_array>
   <technique_common><accessor source="#g-nrm-a" count="1" stride="3"/></technique_common></source>
  <source id="g-uv"><float_array id="g-uv-a" count="6">0 0 1 0 0 1</float_array>
   <technique_common><accessor source="#g-uv-a" count="3" stride="2"/></technique_common></source>
  <vertices id="g-vtx"><input semantic="POSITION" source="#g-pos"/></vertices>
  <polylist count="1"><input semantic="VERTEX" source="#g-vtx" offset="0"/><input semantic="NORMAL" source="#g-nrm" offset="1"/>
   <input semantic="TEXCOORD" source="#g-uv" offset="2" set="0"/><vcount>3</vcount><p>0 0 0 1 0 1 2 0 2</p></polylist>
 </mesh></geometry></library_geometries>
 <library_visual_scenes><visual_scene id="Scene" name="Scene">
  <node id="Base" name="Base"><matrix>1 0 0 0 0 1 0 0 0 0 1 -30 0 0 0 1</matrix>
   <node id="Arm" name="ArmLeft"><translate>12 0 0</translate><rotate>0 0 1 90</rotate>
    <instance_geometry url="#g-mesh"/></node></node>
 </visual_scene></library_visual_scenes>
</COLLADA>"""


def test_dae_to_model():
    m = dae.parse(DAE, 'return { tex1 = "a.dds", tex2 = "b.dds", radius = 30, height = 50,\n'
                       ' pieces = { Scene = { offset = {0.0, 31.0, 0.0}, } } }')
    assert (m["tex1"], m["tex2"], m["radius"]) == ("a.dds", "b.dds", 30.0)
    assert [p["name"] for p in m["pieces"]] == ["Scene", "Base", "ArmLeft"]
    scene, base, arm = m["pieces"]
    assert scene["offset"] == (0.0, 31.0, 0.0)
    assert tuple(round(v, 6) for v in base["offset"]) == (0, -30, 0)  # Z_UP -30 -> y -30
    assert tuple(round(v, 6) for v in arm["offset"]) == (12, 0, 0)
    # Drehung 90 Grad um z (Blender) ist eingerechnet: Blender-x -> Blender-y -> Recoil -z; Normale z -> y.
    p1 = arm["verts"][1]
    assert tuple(round(v, 6) for v in p1[:3]) == (0, 0, -1), p1
    assert tuple(round(v, 6) for v in p1[3:6]) == (0, 1, 0)
    assert arm["tris"] == [(0, 1, 2)] and p1[6:] == (1.0, 0.0)
    assert raises(dae.parse, b'<!DOCTYPE x [<!ENTITY a "b">]>' + DAE[38:])
    broken = DAE.replace(b"<p>0 0 0 1 0 1 2 0 2</p>", b"<p>0 0 0 1 0 1 9 0 2</p>")
    assert raises(dae.parse, broken)


def test_occlusion_darkens_pits():
    sx, sz = 40, 40
    hs = [0.0] * (sx * sz)
    for z in range(16, 24):
        for x in range(16, 24):
            hs[z * sx + x] = -60.0
    rows = smf.occlusion(hs, sx, sz)
    assert rows[20][20] < 200 and rows[2][2] == 255, (rows[20][20], rows[2][2])


def test_dxt_roundtrip_and_png():
    rows = [bytes(v for x in range(8) for v in (x * 32, 40 + y * 8, 200, 255)) for y in range(8)]
    data = images.encode_dxt1(rows, 8, 8)
    assert len(data) == 4 * 8
    back = images.decode_dxt(data, 8, 8, "DXT1")
    err = max(abs(a - b) for r1, r2 in zip(rows, back) for a, b in zip(r1, r2))
    assert err < 40, err
    w, h, ch, again = images.read_png(images.png(8, 8, back))
    assert (w, h, ch) == (8, 8, 4) and again == back
    big, w2, h2 = images.upscale2(rows, 8, 8)
    assert (w2, h2, len(big), len(big[0])) == (16, 16, 16, 64)
    dds = images.dds_dxt1(8, 8, [data, images.encode_dxt1(rows[:4], 4, 4)])
    assert images.read_dds(dds)[:2] == (8, 8)
    assert raises(images.read_dds, b"XXXX" + dds[4:])


def make_map():
    mapx, mapy = 8, 4
    heights = struct.pack("<%dH" % ((mapx + 1) * (mapy + 1)), *range(0, 45 * 1000, 1000))
    head = b"spring map file\0" + struct.pack("<7i2f7i", 1, 0, mapx, mapy, 8, 8, 32, 0.0, 100.0,
                                              0, 0, 0, 0, 0, 0, 0)  # Zeiger unten gesetzt
    hptr = len(head)
    tptr = hptr + len(heights)
    tiles = struct.pack("<ii", 1, 2) + struct.pack("<i", 2) + b"x.smt\0" + struct.pack("<2i", 0, 1)
    data = bytearray(head + heights + tiles)
    struct.pack_into("<i", data, 16 + 9 * 4, hptr)
    struct.pack_into("<i", data, 16 + 11 * 4, tptr)
    tile = lambda c: struct.pack("<HHI", c, c, 0) * 64 + struct.pack("<HHI", c, c, 0) * 16 + struct.pack("<HHI", c, c, 0) * 5
    smt = b"spring tilefile\0" + struct.pack("<4i", 1, 2, 32, 1) + tile(0xF800) + tile(0x001F)
    return bytes(data), smt


def test_smf_heights_and_texture():
    data, smt = make_map()
    m = smf.parse_smf(data)
    hs = smf.heights(m)
    assert (m["mapx"], m["mapy"], len(hs)) == (8, 4, 45)
    assert abs(hs[1] - 1000 * 100 / 65535) < 1e-6
    dds, (pw, ph, prev) = smf.color_dds(m, [smf.parse_smt(smt)])
    assert (pw, ph) == (8, 4)
    w, h, rows = images.read_dds(dds)
    assert (w, h) == (64, 32)
    assert rows[0][0:3] == bytes((255, 0, 0)) and rows[0][32 * 4:32 * 4 + 3] == bytes((0, 0, 255))  # Kachel 0 rot, 1 blau
    bad = bytearray(data)
    struct.pack_into("<i", bad, 16 + 2 * 4, 9999)  # mapx unzulaessig
    assert raises(smf.parse_smf, bytes(bad))
    light = smf.parse_smd("SunDir=1 0.7 2;\nVoidWater=1;\nStartPosX=10;\n StartPosZ=20;")
    assert light["SunDir"] == [1.0, 0.7, 2.0] and light["VoidWater"] and light["StartPositions"] == [[10.0, 20.0]]


def test_rapid_reads_and_checks():
    with tempfile.TemporaryDirectory(prefix="ZKG-31-test-") as d:
        body = b"hallo"
        md5 = hashlib.md5(body).hexdigest()
        os.makedirs(os.path.join(d, "pool", md5[:2]))
        with gzip.open(os.path.join(d, "pool", md5[:2], md5[2:] + ".gz"), "wb") as f:
            f.write(body)
        sdp = os.path.join(d, "p.sdp")
        with gzip.open(sdp, "wb") as f:
            f.write(bytes([5]) + b"a.txt" + bytes.fromhex(md5) + b"\0" * 4 + struct.pack(">I", 5))
            f.write(bytes([5]) + b"b.txt" + bytes.fromhex(md5) + b"\0" * 4 + struct.pack(">I", 6))
        r = rapid.Rapid(d, sdp)
        assert r.read("A.TXT") == ("a.txt", body)
        assert raises(r.read, "b.txt")  # Groesse passt nicht


def tiny_png(width=96, height=96):
    return b"\x89PNG\r\n\x1a\n" + struct.pack(">I", 13) + b"IHDR" + struct.pack(">II5B", width, height, 8, 6, 0, 0, 0) \
        + bytes(4)


def mini_pool(d, files):
    """rapid installation with the files {name: content}."""
    sdp = os.path.join(d, "p.sdp")
    with gzip.open(sdp, "wb") as index:
        for name, body in files.items():
            md5 = hashlib.md5(body).hexdigest()
            os.makedirs(os.path.join(d, "pool", md5[:2]), exist_ok=True)
            with gzip.open(os.path.join(d, "pool", md5[:2], md5[2:] + ".gz"), "wb") as f:
                f.write(body)
            index.write(bytes([len(name)]) + name.encode() + bytes.fromhex(md5) + b"\0" * 4
                        + struct.pack(">I", len(body)))
    return rapid.Rapid(d, sdp)


def test_icons_reject_bad_pictures():
    icons.check_png("good.png", tiny_png())
    for data in (b"", b"no picture" * 8, tiny_png()[:20], tiny_png(0, 96), tiny_png(96, 513), tiny_png(60000, 60000),
                 tiny_png() + bytes(icons.MAX_BYTES)):
        assert raises(icons.check_png, "x.png", data), data[:24]
    with tempfile.TemporaryDirectory(prefix="ZKG-117-test-") as d:
        for name in ("unitpics/../../x.png", "unitpics/a\\b.png", "LuaUI/Images/commands/..png"):
            pkg = mini_pool(d, {name: tiny_png()})
            assert raises(icons.add, lambda *a, **k: None, pkg, "v1"), name


def test_icons_assign_build_pictures():
    comms = b"""local ret = {
\tdynstrike0 = { chassis = "strike", modules = {} },
\tdynknight = {
\t\tchassis = "knight",
\t\t-- "skin_old" does not count
\t\tmodules = {{"skin_new"}},
\t},
}"""
    files = {
        "units/a.lua": b"return { alpha = {\n  buildPic = [[Other.png]],\n} }",
        "units/beta.lua": b"return { beta = { name = 'b' } }",
        "units/dyn.lua": b"local unitDef = {}\nunitDef.buildPic = \"other.png\"\nreturn { dynx = unitDef }",
        "units/gamma.lua": b"return { gamma = { buildPic = 'fehlt.png' } }",
        "units/dynstrike1.lua": b"return { dynstrike1 = {} }",
        "gamedata/modularcomms/dyncomms_predefined.lua": comms,
        "unitpics/Other.png": tiny_png(), "unitpics/beta.png": tiny_png(), "unitpics/dynstrike1.png": tiny_png(),
        "unitpics/skin_new.png": tiny_png(), "unitpics/skin_old.png": tiny_png(), "unitpics/notes.psd": b"x",
        "LuaUI/Images/commands/Bold/Move.png": tiny_png(32, 32), "LuaUI/Images/other.png": tiny_png(),
        "legal.txt": b"GPL", "modinfo.lua": b"return { version = 'v9' }",
    }
    with tempfile.TemporaryDirectory(prefix="ZKG-117-test-") as d:
        pkg = mini_pool(d, files)
        put = {}
        out = icons.add(lambda rel, data, **origin: put.update({rel: origin}), pkg, "v9")
        base = "original/zero-k-v9/"
        assert out["dir"] == base
        assert out["builds"] == {"alpha": "unitpics/Other.png", "beta": "unitpics/beta.png",
                                 "dynx": "unitpics/Other.png", "dynstrike1": "unitpics/dynstrike1.png",
                                 "dynstrike0_base": "unitpics/dynstrike1.png",
                                 "dynknight_base": "unitpics/skin_new.png"}, out["builds"]
        assert out["commands"] == {"bold/move": "LuaUI/Images/commands/Bold/Move.png"}, out["commands"]
        assert sorted(put) == sorted(base + n for n in files if n.endswith(".png") and "other.png" not in n
                                     or n == "legal.txt"), sorted(put)
        assert all(o["art"] == "original" and o["lizenz"] and o["originalpfad"] for o in put.values())


def test_icons_update_existing_folder():
    with tempfile.TemporaryDirectory(prefix="ZKG-117-test-") as d:
        pkg = mini_pool(d, {"unitpics/a.png": tiny_png(), "units/a.lua": b"return { a = {} }",
                            "modinfo.lua": b"return { version = 'v9' }"})
        out = os.path.join(d, "assets")
        os.makedirs(out)
        manifest = json.dumps({"game": "Zero-K v9", "models": {}}).encode()
        with open(os.path.join(out, "manifest.json"), "wb") as f:
            f.write(manifest)
        fields = ["pfad", "sha256", "quelle", "originalpfad", "autor", "lizenz", "art", "abgeleitet_von",
                  "werkzeug", "datum"]
        with open(os.path.join(out, "HERKUNFT.csv"), "w", newline="") as f:
            w = csv.DictWriter(f, fields)
            w.writeheader()
            w.writerow({"pfad": "manifest.json", "sha256": hashlib.sha256(manifest).hexdigest()})
        assert raises(icons.update, out, pkg, "v8", False)
        icons.update(out, pkg, "v9", True)
        assert not os.path.exists(os.path.join(out, "original"))
        for _ in range(2):  # repeatable
            icons.update(out, pkg, "v9", False)
        with open(os.path.join(out, "manifest.json"), "rb") as f:
            written = f.read()
        assert json.loads(written)["icons"]["builds"] == {"a": "unitpics/a.png"}
        rows = {r["pfad"]: r for r in csv.DictReader(open(os.path.join(out, "HERKUNFT.csv"), newline=""))}
        assert sorted(rows) == ["manifest.json", "original/zero-k-v9/unitpics/a.png"]
        assert rows["manifest.json"]["sha256"] == hashlib.sha256(written).hexdigest()
        # different content under the same name is not overwritten
        other = mini_pool(d, {"unitpics/a.png": tiny_png(64, 64)})
        assert raises(icons.update, out, other, "v9", False)


def test_convert_keeps_ambientcg_rows():
    """A run of convert.py into a folder with hand-added ambientCG textures keeps their manifest lines."""
    rel = "original/ambientcg/Ground054/Color.jpg"
    line = rel + ",abc,ambientCG Ground054,a.zip/Color.jpg,ambientCG (Lennart Demes),CC0-1.0,original,,,2026-11-27"
    stale = "original/old/gone.dds,def,x,y,z,unknown,original,,,2026-11-26"
    saved = (convert.rapid.Rapid, convert.convert_map, convert.icons.add, convert.sounds.add)

    class Package:
        def __init__(self, *a): pass
        def read(self, name): return name, b"version = '1.0'"

    def fake_map(out, *a):
        out.put("original/maps/new.sd7", b"map", quelle="q", autor="a", lizenz="l", art="original")
        return {}

    with tempfile.TemporaryDirectory() as root:
        os.makedirs(os.path.join(root, os.path.dirname(rel)))
        with open(os.path.join(root, rel), "wb") as f:
            f.write(b"jpg")
        manifest = os.path.join(root, "HERKUNFT.csv")
        before = "\n".join([",".join(convert.FIELDS), line, stale]) + "\n"
        with open(manifest, "w", encoding="utf-8") as f:
            f.write(before)
        args = ["--install", root, "--sdp", "x", "--map-dir", root, "--map-archive", "x", "--out", root, "--units", ""]
        convert.rapid.Rapid, convert.convert_map = Package, fake_map
        convert.icons.add = convert.sounds.add = lambda *a: {}
        try:
            with contextlib.redirect_stdout(io.StringIO()):
                convert.main(args + ["--dry-run"])
                assert open(manifest, encoding="utf-8").read() == before  # a dry run writes nothing
                convert.main(args)
                convert.main(args)  # again: no duplicates
        finally:
            convert.rapid.Rapid, convert.convert_map, convert.icons.add, convert.sounds.add = saved
        lines = open(manifest, encoding="utf-8").read().splitlines()
        assert lines.count(line) == 1, lines
        assert [l.split(",")[0] for l in lines[1:]] == ["manifest.json", rel, "original/maps/new.sd7"], lines
        assert open(os.path.join(root, rel), "rb").read() == b"jpg"


def test_extern_icons():
    if not os.path.isdir(EXTERN):
        print("SKIP test_extern_icons: no assets-extern"); return False
    manifest = json.load(open(os.path.join(EXTERN, "manifest.json")))
    pictures = manifest["icons"]
    for group in ("builds", "commands"):
        for rel in set(pictures[group].values()):
            with open(os.path.join(EXTERN, pictures["dir"], rel), "rb") as f:
                icons.check_png(rel, f.read())
    for defid in list(manifest["models"]) + ["staticmex", "cloakraid", "dyntrainer_strike_base"]:
        assert defid in pictures["builds"], defid
    # every mapping of the client points to an existing picture
    with open(os.path.join(ROOT, "client", "widgets", "shared", "command_pictures.gd"), encoding="utf-8") as f:
        text = f.read()
    plain, states = text.split("const STATE_PICTURES")
    wanted = re.findall(r':\s*"([\w/]+)"', plain.split("const PICTURES")[1])
    for entry in re.findall(r'"\w+":\s*\[([^\]]*)\]', states):
        wanted += ["states/" + name for name in re.findall(r'"(\w+)"', entry)]
    assert len(wanted) > 100, len(wanted)
    assert not [name for name in wanted if name not in pictures["commands"]], \
        [name for name in wanted if name not in pictures["commands"]]


def test_spots_finds_bright_patch_only():
    # 128x128 DXT1 (32x32 Bloecke) auf 256x256 Elmos: ein heller Fleck 4x4 Bloecke, ein Einzelkorn, Rest rotbraun.
    ground, pale = images._to565(120, 60, 40), images._to565(210, 200, 185)
    blocks = [pale if (4 <= x < 8 and 20 <= y < 24) or (x, y) == (25, 5) else ground
              for y in range(32) for x in range(32)]
    dds = b"DDS " + struct.pack("<III", 124, 0, 128) + struct.pack("<I", 128) + bytes(64) + b"DXT1" + bytes(40)
    dds += b"".join(struct.pack("<HHI", c, c, 0) for c in blocks)
    assert spots.find_spots(dds, [256, 256]) == [[48.0, 176.0, 16.0]], spots.find_spots(dds, [256, 256])
    assert raises(spots.find_spots, dds[:200], [256, 256])
    assert raises(spots.find_spots, b"PNG " + dds[4:], [256, 256])


def test_extern_spots_match_texture():
    if not os.path.isdir(EXTERN):
        print("SKIP test_extern_spots_match_texture: kein assets-extern"); return False
    m = json.load(open(os.path.join(EXTERN, "manifest.json")))["maps"]["Red Comet"]
    with open(os.path.join(EXTERN, m["dir"], m["color"]), "rb") as f:
        assert m["spots"] == spots.find_spots(f.read(), m["size"])
    assert 20 <= len(m["spots"]) <= spots.MAX_SPOTS


def test_extern_has_origin_for_every_file():
    if not os.path.isdir(EXTERN):
        print("SKIP test_extern_has_origin_for_every_file: kein assets-extern"); return False
    rows = list(csv.DictReader(open(os.path.join(EXTERN, "HERKUNFT.csv"), encoding="utf-8")))
    listed = {r["pfad"]: r for r in rows}
    files = set()
    for base, _, names in os.walk(EXTERN):
        for n in names:
            rel = os.path.relpath(os.path.join(base, n), EXTERN).replace(os.sep, "/")
            if rel not in ("HERKUNFT.csv", "README.md", ".gdignore"):
                files.add(rel)
    assert files == set(listed), (files ^ set(listed))
    for rel, r in listed.items():
        assert r["art"] in ("original", "abgeleitet", "eigen") and r["lizenz"], rel
        with open(os.path.join(EXTERN, rel), "rb") as f:
            assert hashlib.sha256(f.read()).hexdigest() == r["sha256"], rel
        if r["art"] == "abgeleitet":
            assert r["abgeleitet_von"] and r["werkzeug"], rel
    m = json.load(open(os.path.join(EXTERN, "manifest.json")))
    for defid, model in m["models"].items():
        for key in ("gltf", "color", "other"):
            assert model["dir"] + model[key] in listed, (defid, key)
        assert ("normal" in model) != ("detail" in model), defid  # genau eine Reliefquelle
        assert model["dir"] + model.get("normal", model.get("detail", "")) in listed, defid
    assert m["maps"]["Red Comet"]["dir"] + m["maps"]["Red Comet"]["occlusion"] in listed


if __name__ == "__main__":
    for n, f in list(globals().items()):
        if n.startswith("test_") and f() is not False: print("ok", n)
