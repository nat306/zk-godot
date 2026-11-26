#!/usr/bin/env python3
"""Konverter Zero-K -> assets-extern/ (engine-neutral: glTF, PNG, DDS, Rohhoehen, JSON-Manifest).

Liest eine rapid-Installation (Paketindex .sdp + Pool) und eine entpackte Karte (smf, smt, smd).
Eingaben sind fremde Daten: mit `python3 -I` starten, Ausgabe in einen eigenen Ordner.

  python3 -I tools/zk_assets/convert.py --install <wd> --sdp <wd>/packages/<hash>.sdp \\
      --map-dir <entpackt>/maps --map-archive <wd>/maps/red_comet.sd7 --out assets-extern --dry-run
"""
import argparse, csv, datetime, hashlib, io, json, os, re, struct, sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import images, rapid, s3o, smf  # noqa: E402

TOOL = "tools/zk_assets/convert.py"
# defid -> Modell (Objektname aus der UnitDef), Art und Lizenzangabe laut Recherche ZKG-28 (Objects3d/origin.txt).
UNITS = {
    "shieldraid": {"name": "Bandit", "author": "maackey (Chris Mackey)", "license": "CC-BY (Version ungeklaert)",
                   "kind": "walker"},
    "shieldshield": {"name": "Aspis", "author": "ungeklaert", "license": "ungeklaert", "kind": "walker",
                     "shield": True},
    "factoryshield": {"name": "Shieldbot Factory", "author": "Mr. D (laut origin.txt)", "license": "ungeklaert",
                      "kind": "building"},
}
MAP_AUTHOR, MAP_LICENSE = "NOiZE", "ungeklaert"
FIELDS = ["pfad", "sha256", "quelle", "originalpfad", "autor", "lizenz", "art", "abgeleitet_von", "werkzeug", "datum"]


class Out:
    """Sammelt Dateien und Herkunftszeilen; schreibt erst am Ende (Trockenlauf moeglich)."""
    def __init__(self, root, dry):
        self.root, self.dry, self.files, self.rows = root, dry, {}, []
        self.today = datetime.date.today().isoformat()

    def put(self, rel, data, **origin):
        rel = rel.replace(os.sep, "/")
        if rel.startswith("/") or ".." in rel.split("/"):
            raise ValueError("Pfad ungueltig: %s" % rel)
        self.files[rel] = data
        row = {k: "" for k in FIELDS}
        row.update(origin, pfad=rel, sha256=hashlib.sha256(data).hexdigest(), datum=self.today)
        self.rows.append(row)

    def write(self):
        total = sum(len(d) for d in self.files.values())
        for rel, data in sorted(self.files.items()):
            print("%s %9d %s" % ("plan " if self.dry else "write", len(data), rel))
        print("%d Dateien, %.1f MB" % (len(self.files), total / 1e6))
        if self.dry:
            return
        for rel, data in self.files.items():
            path = os.path.join(self.root, rel)
            os.makedirs(os.path.dirname(path), exist_ok=True)
            with open(path, "wb") as f:
                f.write(data)


def safe_name(name):
    base = os.path.basename(name.replace("\\", "/"))
    if not base or base.startswith(".") or not all(c.isalnum() or c in "-_. " for c in base):
        raise ValueError("Dateiname ungueltig: %r" % name)
    return base


def unitdef_value(text, key):
    m = re.search(r"\b%s\s*=\s*\[\[([^\]]*)\]\]" % key, text)
    return m.group(1) if m else None


def convert_unit(out, pkg, version, defid, info):
    src = "Zero-K %s (rapid)" % version
    orig = "original/zero-k-%s/" % version
    real, unitdef = pkg.read("units/%s.lua" % defid)
    out.put(orig + real, unitdef, quelle=src, originalpfad=real, autor="Zero-K-Team", lizenz="GPL-2.0+ (legal.txt)",
            art="original")
    obj = safe_name(unitdef_value(unitdef.decode("latin-1"), "objectName") or "")
    real_obj, model_data = pkg.read("objects3d/" + obj)
    origin = dict(quelle=src, autor=info["author"], lizenz=info["license"])
    out.put(orig + real_obj, model_data, originalpfad=real_obj, art="original", **origin)
    model = s3o.parse(model_data)
    tex = {}
    for slot in ("tex1", "tex2"):
        real_tex, data = pkg.read("unittextures/" + safe_name(model[slot]))
        out.put(orig + real_tex, data, quelle=src, originalpfad=real_tex, autor="ungeklaert", lizenz="ungeklaert",
                art="original")
        tex[slot] = (real_tex, images.read_dds(data))
    w, h, c1 = tex["tex1"][1]
    w2, h2, c2 = tex["tex2"][1]
    # Schaerfere Nahansicht: Farbe auf doppelte Aufloesung (bis 1024) hochskaliert und geschaerft.
    while w < 1024 and h < 1024:
        c1, w, h = images.upscale2(c1, w, h)
    if (w2, h2) != (w, h):  # tex2 auf die Groesse von tex1 bringen (naechster Nachbar)
        c2 = [bytes(c2[y * h2 // h][(x * w2 // w) * 4 + k] for x in range(w) for k in range(4)) for y in range(h)]
    # Kanaele laut ZKG-28: tex1 RGB Farbe, A Teamfarbmaske; tex2 R Selbstleuchten, G Metall, B Rauheit, A Ausschnitt.
    metal_rough = [bytes(v for x in range(w) for v in (0, r[x * 4 + 2], r[x * 4 + 1], 255)) for r in c2]
    emissive = [bytes(v for x in range(w) for v in (a[x * 4] * b[x * 4] // 255, a[x * 4 + 1] * b[x * 4] // 255,
                                                     a[x * 4 + 2] * b[x * 4] // 255, 255)) for a, b in zip(c1, c2)]
    d = "abgeleitet/models/%s/" % defid
    from_tex = "%s%s, %s%s" % (orig, tex["tex1"][0], orig, tex["tex2"][0])
    derived = dict(quelle=src, autor=info["author"] + " (Ableitung)", lizenz="wie Original", art="abgeleitet")
    out.put(d + "color.png", images.png(w, h, c1), abgeleitet_von=orig + tex["tex1"][0],
            werkzeug=TOOL + ": DXT dekodiert, auf %d px hochskaliert (bilinear, RGB geschaerft), A = Teamfarbmaske" % w,
            **derived)
    edges = s3o.edge_mask(model, w)
    relief = images.luminance_detail(c1, w, h)
    detail = [bytes(v for x in range(w) for v in (e[x], max(0, min(255, int(r[x]))), 0, 255)) for e, r in zip(edges, relief)]
    out.put(d + "detail.png", images.png(w, h, detail, 3), abgeleitet_von="%s%s, %s%s" % (orig, real_obj, orig, tex["tex1"][0]),
            werkzeug=TOOL + ": R scharfe Kanten aus der Geometrie (UV), G Relief (Hochpass der Helligkeit)", **derived)
    out.put(d + "other.png", images.png(w, h, c2), abgeleitet_von=orig + tex["tex2"][0],
            werkzeug=TOOL + ": DXT dekodiert, RGBA unveraendert (R Leuchten, G Metall, B Rauheit)", **derived)
    out.put(d + "metal_rough.png", images.png(w, h, metal_rough, 3), abgeleitet_von=from_tex,
            werkzeug=TOOL + ": glTF-Kanaele G Rauheit, B Metall", **derived)
    out.put(d + "emissive.png", images.png(w, h, emissive, 3), abgeleitet_von=from_tex,
            werkzeug=TOOL + ": Farbe mal tex2.R", **derived)
    gltf, blob = s3o.to_gltf(model, {"color": "color.png", "metal_rough": "metal_rough.png",
                                     "emissive": "emissive.png"}, defid)
    out.put(d + defid + ".gltf", gltf, abgeleitet_von=orig + real_obj, werkzeug=TOOL + ": S3O nach glTF 2.0",
            **derived)
    out.put(d + defid + ".bin", blob, abgeleitet_von=orig + real_obj, werkzeug=TOOL + ": S3O nach glTF 2.0",
            **derived)
    pieces = [p["name"] for p in model["pieces"]]
    text = unitdef.decode("latin-1")
    num = lambda key: [float(v) for v in re.findall(r"\b%s\s*=\s*([0-9.]+)" % key, text)]
    foot = (num("footprintX") or [2])[0], (num("footprintZ") or [2])[0]  # Einheit: 16 Elmos
    print("Modell %s: %s, %d Teile, %d Dreiecke, Textur %dx%d" % (
        defid, obj, len(pieces), sum(len(p["tris"]) for p in model["pieces"]), w, h))
    return {"name": info["name"], "kind": info["kind"], "shield": bool(info.get("shield")), "dir": d, "gltf": defid + ".gltf",
            "color": "color.png", "other": "other.png", "detail": "detail.png", "radius": model["radius"], "height": model["height"],
            "mid": list(model["mid"]), "pieces": pieces, "source": orig + real_obj,
            "footprint": [foot[0] * 16, foot[1] * 16],
            "shield_radius": max(num("shieldRadius") or [0]) if info.get("shield") else 0}


def convert_map(out, map_dir, archive, key):
    names = os.listdir(map_dir)
    pick = lambda ext: os.path.join(map_dir, safe_name(next(n for n in names if n.lower().endswith(ext))))
    smf_path, smd_path = pick(".smf"), pick(".smd")
    data = open(smf_path, "rb").read()
    m = smf.parse_smf(data)
    smts = [smf.parse_smt(open(os.path.join(map_dir, safe_name(name)), "rb").read()) for _, name in m["tile_files"]]
    light = smf.parse_smd(open(smd_path, encoding="latin-1").read())
    orig = "original/maps/%s/" % key
    out.put(orig + safe_name(os.path.basename(archive)), open(archive, "rb").read(), quelle="springfiles: Red Comet",
            originalpfad=os.path.basename(archive), autor=MAP_AUTHOR, lizenz=MAP_LICENSE, art="original")
    d = "abgeleitet/terrain/%s/" % key
    derived = dict(quelle="Karte %s" % key, autor=MAP_AUTHOR + " (Ableitung)", lizenz="wie Original", art="abgeleitet")
    src = orig + os.path.basename(archive)
    sx, sz = m["mapx"] + 1, m["mapy"] + 1
    out.put(d + "heights.u16", struct.pack("<%dH" % (sx * sz), *m["heights_raw"]), abgeleitet_von=src,
            werkzeug=TOOL + ": SMF-Hoehen roh (uint16 LE, Zeile = z)", **derived)
    dds, (pw, ph, prev) = smf.color_dds(m, smts)
    out.put(d + "color.dds", dds, abgeleitet_von=src,
            werkzeug=TOOL + ": SMT-Kacheln zu DXT1 (Stufen 0-3 umkopiert, Rest neu)", **derived)
    out.put(d + "preview.png", images.png(pw, ph, prev, 3), abgeleitet_von=src,
            werkzeug=TOOL + ": Kachelstufe 3 dekodiert", **derived)
    out.put(d + "normal.png", images.png(sx, sz, smf.normal_map(smf.heights(m), sx, sz), 3), abgeleitet_von=src,
            werkzeug=TOOL + ": Normalen aus Hoehen (R x, G oben, B z)", **derived)
    hs = smf.heights(m)
    print("Karte %s: %dx%d Felder, Hoehe %.1f bis %.1f" % (key, m["mapx"], m["mapy"], min(hs), max(hs)))
    return {"dir": d, "size": [m["mapx"] * 8, m["mapy"] * 8], "color": "color.dds", "normal": "normal.png",
            "preview": "preview.png",
            "heights": {"file": "heights.u16", "width": sx, "height": sz, "min": m["min"], "max": m["max"],
                        "step": 8}, "light": light, "source": src}


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--install", required=True, help="rapid-Ordner mit pool/")
    ap.add_argument("--sdp", required=True, help="Paketindex des Spiels")
    ap.add_argument("--map-dir", required=True, help="entpackter Ordner maps/ (smf, smt, smd)")
    ap.add_argument("--map-archive", required=True, help="Kartenarchiv (wird als Original abgelegt)")
    ap.add_argument("--map-name", default="Red Comet", help="Name wie in hello.map")
    ap.add_argument("--out", required=True)
    ap.add_argument("--units", default=",".join(UNITS))
    ap.add_argument("--dry-run", action="store_true")
    a = ap.parse_args(argv)
    pkg = rapid.Rapid(a.install, a.sdp)
    _, modinfo = pkg.read("modinfo.lua")
    version = _modinfo_version(modinfo.decode("latin-1"))
    out = Out(a.out, a.dry_run)
    key = a.map_name.lower().replace(" ", "_")
    manifest = {"format": 1, "game": "Zero-K " + version, "generator": TOOL,
                "note": "Fremde Assets fuer den privaten Prototyp; vor Veroeffentlichung entfernen oder klaeren.",
                "maps": {a.map_name: convert_map(out, a.map_dir, a.map_archive, key)}, "models": {}, "units": {}}
    for defid in [u for u in a.units.split(",") if u]:
        manifest["models"][defid] = convert_unit(out, pkg, version, defid, UNITS[defid])
        manifest["units"][defid] = defid
    out.put("manifest.json", json.dumps(manifest, indent=1, sort_keys=True).encode(), quelle="eigen",
            autor="zk-godot", lizenz="wie Repo", art="eigen", werkzeug=TOOL)
    text = io.StringIO()
    w = csv.DictWriter(text, FIELDS, lineterminator="\n")
    w.writeheader()
    w.writerows(sorted(out.rows, key=lambda r: r["pfad"]))
    out.files["HERKUNFT.csv"] = text.getvalue().encode()
    out.write()


def _modinfo_version(text):
    m = re.search(r"version\s*=\s*'([^']*)'", text) or re.search(r'version\s*=\s*"([^"]*)"', text)
    return m.group(1) if m else "unbekannt"


if __name__ == "__main__":
    main()
