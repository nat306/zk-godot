#!/usr/bin/env python3
"""Konverter Zero-K -> assets-extern/ (engine-neutral: glTF, PNG, DDS, Rohhoehen, JSON-Manifest).

Liest eine rapid-Installation (Paketindex .sdp + Pool) und eine entpackte Karte (smf, smt, smd).
Eingaben sind fremde Daten: mit `python3 -I` starten, Ausgabe in einen eigenen Ordner.

  python3 -I tools/zk_assets/convert.py --install <wd> --sdp <wd>/packages/<hash>.sdp \\
      --map-dir <entpackt>/maps --map-archive <wd>/maps/red_comet.sd7 --out assets-extern --dry-run

--map-name (the name as in hello.map) defaults to the map of the match file launcher/content.json.
"""
import argparse, csv, datetime, hashlib, io, json, os, re, struct, sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import dae, icons, images, rapid, s3o, smf, sounds, spots, wrecks  # noqa: E402
sys.path.append(os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "launcher"))
import content_check  # noqa: E402

TOOL = "tools/zk_assets/convert.py"
FOREIGN = ("original/ambientcg/",)  # added by hand (CC0, ambientCG), see assets-extern/README.md
# defid -> Modell (Objektname aus der UnitDef), Art und Lizenzangabe laut Recherche ZKG-28 (Objects3d/origin.txt).
# Autor und Lizenz nach objects3d/origin.txt (Zuordnung ueber alte Namen, teils unsicher: "?").
MACKEY = ("maackey (Chris Mackey)", "CC-BY (Version ungeklaert)")
MR_D = ("Mr. D (laut origin.txt)", "ungeklaert")
BEHERITH = ("Beherith (laut origin.txt)", "Public Domain (laut origin.txt)")
SAKTOTH = ("Saktoth (Oscar Evans), Textur Lynx/Wolf in Exile", "Artistic-2.0/GPL-2.0+ (Default laut origin.txt), Textur ungeklaert")
AZAREMOTH = ("Azaremoth (laut origin.txt)", "ungeklaert")
EOW = ("bobthedinosaur, Engines of War (laut origin.txt)", "Public Domain? (laut origin.txt)")
UNKNOWN = ("ungeklaert", "ungeklaert")


def _u(name, kind, who, **more):
    return dict(name=name, kind=kind, author=who[0], license=who[1], **more)


# defid -> Modell (Objektname aus der UnitDef, bei Commandern aus "unitdef"), Art, Herkunft.
UNITS = {
    "shieldraid": _u("Bandit", "walker", MACKEY),
    "shieldshield": _u("Aspis", "walker", MACKEY, shield=True),
    "shieldassault": _u("Thug", "walker", MACKEY, shield=True),
    "shieldskirm": _u("Rogue", "walker", MACKEY),
    "shieldbomb": _u("Snitch (Roach)", "walker", MACKEY),
    "shieldaa": _u("Vandal", "walker", MACKEY),
    "shieldcon": _u("Convict", "walker", UNKNOWN, shield=True),
    "shieldriot": _u("Outlaw", "walker", UNKNOWN),
    "shieldarty": _u("Racketeer", "walker", UNKNOWN),
    "shieldfelon": _u("Felon", "walker", BEHERITH, shield=True),
    "shieldscout": _u("Dirtbag", "walker", BEHERITH),
    "factoryshield": _u("Shieldbot Factory", "building", MR_D),
    "cloakraid": _u("Glaive", "walker", SAKTOTH),
    "cloakcon": _u("Conjurer", "walker", SAKTOTH),
    "cloakassault": _u("Knight", "walker", SAKTOTH),
    "factorycloak": _u("Cloakbot Factory", "building", ("Cremuss? (laut origin.txt)", "Free Art License 1.3? (laut origin.txt)")),
    "staticmex": _u("Metal Extractor", "building", AZAREMOTH),
    "staticradar": _u("Radar Tower", "building", AZAREMOTH),
    "energysolar": _u("Solar Collector", "building", UNKNOWN),
    "energywind": _u("Wind Generator", "building", ("Cremuss? (laut origin.txt)", "Free Art License 1.3? (laut origin.txt)")),
    "staticcon": _u("Caretaker", "building", UNKNOWN),
    "dyntrainer_recon_base": _u("Recon Commander", "walker", EOW, unitdef="dynrecon1"),
    "dyntrainer_support_base": _u("Support Commander", "walker", EOW, unitdef="dynsupport1"),
    "dyntrainer_assault_base": _u("Assault Commander", "walker", ("CaptainBenz? (laut origin.txt)", "ungeklaert"),
                                  unitdef="dynassault1"),
    "dyntrainer_strike_base": _u("Strike Commander", "walker", ("TA Evolva (laut origin.txt)", "ungeklaert"),
                                 unitdef="dynstrike1"),
    "dyntrainer_knight_base": _u("Knight Commander", "walker", ("Cremuss? (laut origin.txt)", "ungeklaert"),
                                 unitdef="dynknight1"),
}
MAP_AUTHORS, MAP_LICENSE = {"Red Comet": "NOiZE"}, "ungeklaert"  # authors by map name, as far as known
MATCH_FILE = os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "launcher",
                          "content.json")
FIELDS = ["pfad", "sha256", "quelle", "originalpfad", "autor", "lizenz", "art", "abgeleitet_von", "werkzeug", "datum"]


class Out:
    """Sammelt Dateien und Herkunftszeilen; schreibt erst am Ende (Trockenlauf moeglich)."""
    def __init__(self, root, dry):
        self.root, self.dry, self.files, self.rows, self.source = root, dry, {}, [], ""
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


def unit_files(defids=None):
    """UnitDef file names (units/<name>.lua) behind the unit types of UNITS."""
    return sorted({UNITS[d].get("unitdef", d) for d in (defids or UNITS)})


def _read_texture(out, pkg, orig, name):
    real, data = pkg.read("unittextures/" + safe_name(name))
    if orig + real not in out.files:
        out.put(orig + real, data, quelle=out.source, originalpfad=real, autor="ungeklaert", lizenz="ungeklaert",
                art="original")
    return real, images.read_dds(data)


def _resize(rows, w2, h2, w, h):
    """Naechster Nachbar auf w x h."""
    if (w2, h2) == (w, h):
        return rows
    return [bytes(rows[y * h2 // h][(x * w2 // w) * 4 + k] for x in range(w) for k in range(4)) for y in range(h)]


def convert_unit(out, pkg, version, defid, info):
    src = "Zero-K %s (rapid)" % version
    out.source = src
    orig = "original/zero-k-%s/" % version
    real, unitdef = pkg.read("units/%s.lua" % info.get("unitdef", defid))
    out.put(orig + real, unitdef, quelle=src, originalpfad=real, autor="Zero-K-Team", lizenz="GPL-2.0+ (legal.txt)",
            art="original")
    text = unitdef.decode("latin-1")
    obj = safe_name(unitdef_value(text, "objectName") or "")
    real_obj, model_data = pkg.read("objects3d/" + obj)
    origin = dict(quelle=src, autor=info["author"], lizenz=info["license"])
    out.put(orig + real_obj, model_data, originalpfad=real_obj, art="original", **origin)
    model_src = orig + real_obj
    if obj.lower().endswith(".dae"):
        real_lua, lua = pkg.read("objects3d/" + obj + ".lua")
        out.put(orig + real_lua, lua, originalpfad=real_lua, art="original", **origin)
        model = dae.parse(model_data, lua.decode("latin-1"))
        model_src += ", " + orig + real_lua
        flip_v = True  # Collada-v zeigt wie S3O-v nach oben (Bildvergleich ZKG-35: ohne Drehung falsche Ausschnitte)
    else:
        model = s3o.parse(model_data)
        flip_v = True
    tex = {slot: _read_texture(out, pkg, orig, model[slot]) for slot in ("tex1", "tex2")}
    w, h, c1 = tex["tex1"][1]
    w2, h2, c2 = tex["tex2"][1]
    if model.get("invertteamcolor"):
        c1 = [bytes(v if i % 4 != 3 else 255 - v for i, v in enumerate(r)) for r in c1]
    # Schaerfere Nahansicht: Farbe auf doppelte Aufloesung (bis 1024) hochskaliert, nur leicht geschaerft
    # (staerkeres Schaerfen erzeugt helle Saeume an Teamfarbkanten).
    while w < 1024 and h < 1024:
        c1, w, h = images.upscale2(c1, w, h, sharpen=0.3)
    # Kanaele laut ZKG-28: tex1 RGB Farbe, A Teamfarbmaske; tex2 R Selbstleuchten, G Metall, B Rauheit, A Ausschnitt.
    # tex2 und Normalkarte bleiben in Originalgroesse (Speicher im Client); glTF-Kanaele in Groesse von tex2.
    c1_small = _resize(c1, w, h, w2, h2)
    metal_rough = [bytes(v for x in range(w2) for v in (0, r[x * 4 + 2], r[x * 4 + 1], 255)) for r in c2]
    emissive = [bytes(v for x in range(w2) for v in (a[x * 4] * b[x * 4] // 255, a[x * 4 + 1] * b[x * 4] // 255,
                                                      a[x * 4 + 2] * b[x * 4] // 255, 255)) for a, b in zip(c1_small, c2)]
    d = "abgeleitet/models/%s/" % defid
    from_tex = "%s%s, %s%s" % (orig, tex["tex1"][0], orig, tex["tex2"][0])
    derived = dict(quelle=src, autor=info["author"] + " (Ableitung)", lizenz="wie Original", art="abgeleitet")
    out.put(d + "color.png", images.png(w, h, c1), abgeleitet_von=orig + tex["tex1"][0],
            werkzeug=TOOL + ": DXT dekodiert, auf %d px hochskaliert (bilinear, RGB leicht geschaerft), A = Teamfarbmaske" % w,
            **derived)
    files = {"color": "color.png", "metal_rough": "metal_rough.png", "emissive": "emissive.png"}
    normal_name = re.search(r"\bnormaltex\s*=\s*\[\[(?:unittextures/)?([^\]]*)\]\]", text)
    if normal_name:
        real_n, (nw, nh, cn) = _read_texture(out, pkg, orig, normal_name.group(1))
        out.put(d + "normal.png", images.png(nw, nh, cn, 3), abgeleitet_von=orig + real_n,
                werkzeug=TOOL + ": DXT dekodiert, RGB (Tangentenraum, OpenGL)", **derived)
        files["normal"] = "normal.png"
    else:
        relief = images.luminance_detail(c1, w, h)
        detail = [bytes(v for x in range(w) for v in (0, max(0, min(255, int(r[x]))), 0, 255)) for r in relief]
        out.put(d + "detail.png", images.png(w, h, detail, 3), abgeleitet_von=orig + tex["tex1"][0],
                werkzeug=TOOL + ": G Relief (Hochpass der Helligkeit), R frei", **derived)
    out.put(d + "other.png", images.png(w2, h2, c2), abgeleitet_von=orig + tex["tex2"][0],
            werkzeug=TOOL + ": DXT dekodiert, RGBA unveraendert (R Leuchten, G Metall, B Rauheit)", **derived)
    out.put(d + "metal_rough.png", images.png(w2, h2, metal_rough, 3), abgeleitet_von=from_tex,
            werkzeug=TOOL + ": glTF-Kanaele G Rauheit, B Metall", **derived)
    out.put(d + "emissive.png", images.png(w2, h2, emissive, 3), abgeleitet_von=from_tex,
            werkzeug=TOOL + ": Farbe mal tex2.R", **derived)
    gltf, blob = s3o.to_gltf(model, files, defid, flip_v=flip_v)
    out.put(d + defid + ".gltf", gltf, abgeleitet_von=model_src, werkzeug=TOOL + ": Modell nach glTF 2.0", **derived)
    out.put(d + defid + ".bin", blob, abgeleitet_von=model_src, werkzeug=TOOL + ": Modell nach glTF 2.0", **derived)
    pieces = [p["name"] for p in model["pieces"]]
    num = lambda key: [float(v) for v in re.findall(r"\b%s\s*=\s*([0-9.]+)" % key, text)]
    foot = (num("footprintX") or [2])[0], (num("footprintZ") or [2])[0]  # Einheit: 16 Elmos
    print("Modell %s: %s, %d Teile, %d Dreiecke, Textur %dx%d%s" % (
        defid, obj, len(pieces), sum(len(p["tris"]) for p in model["pieces"]), w, h, ", Normalkarte" if normal_name else ""))
    result = {"name": info["name"], "kind": info["kind"], "shield": bool(info.get("shield")), "dir": d,
              "gltf": defid + ".gltf", "color": "color.png", "other": "other.png", "radius": model["radius"],
              "height": model["height"], "mid": list(model["mid"]), "pieces": pieces, "source": model_src,
              "footprint": [foot[0] * 16, foot[1] * 16],
              "shield_radius": max(num("shieldRadius") or [0]) if info.get("shield") else 0}
    result["normal" if normal_name else "detail"] = "normal.png" if normal_name else "detail.png"
    return result


def convert_map(out, map_dir, archive, key, name):
    author = MAP_AUTHORS.get(name, "ungeklaert")
    names = os.listdir(map_dir)
    pick = lambda ext: os.path.join(map_dir, safe_name(next(n for n in names if n.lower().endswith(ext))))
    smf_path, smd_path = pick(".smf"), pick(".smd")
    data = open(smf_path, "rb").read()
    m = smf.parse_smf(data)
    smts = [smf.parse_smt(open(os.path.join(map_dir, safe_name(name)), "rb").read()) for _, name in m["tile_files"]]
    light = smf.parse_smd(open(smd_path, encoding="latin-1").read())
    orig = "original/maps/%s/" % key
    out.put(orig + safe_name(os.path.basename(archive)), open(archive, "rb").read(), quelle="springfiles: " + name,
            originalpfad=os.path.basename(archive), autor=author, lizenz=MAP_LICENSE, art="original")
    d = "abgeleitet/terrain/%s/" % key
    derived = dict(quelle="Karte %s" % key, autor=author + " (Ableitung)", lizenz="wie Original", art="abgeleitet")
    src = orig + os.path.basename(archive)
    sx, sz = m["mapx"] + 1, m["mapy"] + 1
    out.put(d + "heights.u16", struct.pack("<%dH" % (sx * sz), *m["heights_raw"]), abgeleitet_von=src,
            werkzeug=TOOL + ": SMF-Hoehen roh (uint16 LE, Zeile = z)", **derived)
    dds, (pw, ph, prev) = smf.color_dds(m, smts)
    out.put(d + "color.dds", dds, abgeleitet_von=src,
            werkzeug=TOOL + ": SMT-Kacheln zu DXT1 (Stufen 0-3 umkopiert, Rest neu)", **derived)
    out.put(d + "preview.png", images.png(pw, ph, prev, 3), abgeleitet_von=src,
            werkzeug=TOOL + ": Kachelstufe 3 dekodiert", **derived)
    hs = smf.heights(m)
    out.put(d + "normal.png", images.png(sx, sz, smf.normal_map(hs, sx, sz), 3), abgeleitet_von=src,
            werkzeug=TOOL + ": Normalen aus Hoehen (R x, G oben, B z)", **derived)
    out.put(d + "occlusion.png", images.png(sx, sz, smf.occlusion(hs, sx, sz), 1), abgeleitet_von=src,
            werkzeug=TOOL + ": Verdeckung aus Hoehen (Mulden gegen Umgebungsmittel, 3 Radien)", **derived)
    print("Karte %s: %dx%d Felder, Hoehe %.1f bis %.1f" % (key, m["mapx"], m["mapy"], min(hs), max(hs)))
    return {"dir": d, "size": [m["mapx"] * 8, m["mapy"] * 8], "color": "color.dds", "normal": "normal.png",
            "occlusion": "occlusion.png",
            "preview": "preview.png",
            "heights": {"file": "heights.u16", "width": sx, "height": sz, "min": m["min"], "max": m["max"],
                        "step": 8}, "light": light, "source": src,
            "spots": spots.find_spots(dds, [m["mapx"] * 8, m["mapy"] * 8])}


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--install", required=True, help="rapid-Ordner mit pool/")
    ap.add_argument("--sdp", required=True, help="Paketindex des Spiels")
    ap.add_argument("--map-dir", required=True, help="entpackter Ordner maps/ (smf, smt, smd)")
    ap.add_argument("--map-archive", required=True, help="Kartenarchiv (wird als Original abgelegt)")
    ap.add_argument("--map-name", help="name as in hello.map; default: the map of launcher/content.json")
    ap.add_argument("--out", required=True)
    ap.add_argument("--units", default=",".join(UNITS))
    ap.add_argument("--dry-run", action="store_true")
    a = ap.parse_args(argv)
    if a.map_name is None:
        try:
            a.map_name = content_check.load_expected(MATCH_FILE)["map"]["name"]
        except content_check.Refused as refused:
            sys.exit(str(refused))
    pkg = rapid.Rapid(a.install, a.sdp)
    _, modinfo = pkg.read("modinfo.lua")
    version = _modinfo_version(modinfo.decode("latin-1"))
    out = Out(a.out, a.dry_run)
    key = a.map_name.lower().replace(" ", "_")
    manifest = {"format": 1, "game": "Zero-K " + version, "generator": TOOL,
                "note": "Fremde Assets fuer den privaten Prototyp; vor Veroeffentlichung entfernen oder klaeren.",
                "maps": {a.map_name: convert_map(out, a.map_dir, a.map_archive, key, a.map_name)},
                "models": {}, "units": {}}
    for defid in [u for u in a.units.split(",") if u]:
        manifest["models"][defid] = convert_unit(out, pkg, version, defid, UNITS[defid])
        manifest["units"][defid] = defid
    manifest["icons"] = icons.add(out.put, pkg, version)

    def put_once(rel, data, **origin):  # wreck files may be unit files too
        if rel not in out.files:
            out.put(rel, data, **origin)

    manifest["sounds"] = sounds.add(out.put, pkg, version)
    manifest["wrecks"] = wrecks.add(put_once, pkg, version, unit_files([u for u in a.units.split(",") if u]))
    out.put("manifest.json", json.dumps(manifest, indent=1, sort_keys=True).encode(), quelle="eigen",
            autor="zk-godot", lizenz="wie Repo", art="eigen", werkzeug=TOOL)
    out.files["HERKUNFT.csv"] = manifest_csv(out.rows + kept_rows(a.out))
    out.write()


def kept_rows(root):
    """Rows of the existing HERKUNFT.csv for files this converter does not produce (FOREIGN)."""
    path = os.path.join(root, "HERKUNFT.csv")
    if not os.path.exists(path):
        return []
    with open(path, newline="", encoding="utf-8") as f:
        rows = [r for r in csv.DictReader(f) if r["pfad"].startswith(FOREIGN)]
    for r in rows:
        if not os.path.isfile(os.path.join(root, r["pfad"])):
            print("warning: %s is listed in HERKUNFT.csv but missing" % r["pfad"], file=sys.stderr)
    return rows


def manifest_csv(rows):
    text = io.StringIO()
    w = csv.DictWriter(text, FIELDS, lineterminator="\n")
    w.writeheader()
    w.writerows(sorted(rows, key=lambda r: r["pfad"]))
    return text.getvalue().encode()


def _modinfo_version(text):
    m = re.search(r"version\s*=\s*'([^']*)'", text) or re.search(r'version\s*=\s*"([^"]*)"', text)
    return m.group(1) if m else "unbekannt"


if __name__ == "__main__":
    main()
