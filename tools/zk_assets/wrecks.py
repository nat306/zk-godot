"""Convert the corpse (DEAD) and debris (HEAP) models of the units in convert.py into abgeleitet/wrecks/.

The input is foreign data: names are checked, all reads go through rapid.py (pool path, length, md5), models and
textures through the checked parsers of this folder. Standard library only.

    python3 -I tools/zk_assets/wrecks.py --install <wd> --sdp <wd>/packages/<hash>.sdp assets-extern [--dry-run]

adds to an existing asset folder (manifest.json "wrecks", originals, HERKUNFT.csv); convert.py calls add() itself.
"""
import argparse, csv, datetime, hashlib, io, json, os, re, sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import dae, images, rapid, s3o  # noqa: E402,E401

TOOL = "tools/zk_assets/wrecks.py"
OUT = "abgeleitet/wrecks/"
STEM = re.compile(r"[a-z0-9_\-]{1,64}")
FILE = re.compile(r"[A-Za-z0-9_\-]+(\.dae)?\.(s3o|dae|dds|lua)", re.I)
OBJECT = re.compile(r"\bobject\s*=\s*(?:\[\[([^\]\n]*)\]\]|\"([^\"\n]*)\"|'([^'\n]*)')")


def model_names(text):
    """Object names of the feature definitions in one UnitDef (objectName, the unit itself, does not match)."""
    return [next(g for g in m.groups() if g is not None).lower() for m in OBJECT.finditer(text)]


def add(put, pkg, version, unit_files):
    """Store the files through put(rel, data, **origin); returns the manifest entry "wrecks"."""
    src = "Zero-K %s (rapid)" % version
    orig = "original/zero-k-%s/" % version
    origin = dict(quelle=src, autor="ungeklaert", lizenz="ungeklaert", art="original", werkzeug=TOOL)
    derived = dict(quelle=src, autor="ungeklaert (Ableitung)", lizenz="wie Original", art="abgeleitet")

    def read(folder, name):
        if not FILE.fullmatch(name):
            raise ValueError("file name not allowed: %r" % name)
        key = (folder + name).lower()
        if key not in pkg.entries:
            return None, None
        return pkg.read(pkg.entries[key][0])

    textures = {}  # lower-case package name -> file below OUT, or None

    def texture(name):
        low = name.lower()
        if low not in textures:
            textures[low] = None
            if low.endswith(".dds") and FILE.fullmatch(low):
                real, data = read("unittextures/", low)
                if real is not None:
                    put(orig + real, data, originalpfad=real, **origin)
                    w, h, rows = images.read_dds(data)
                    textures[low] = "tex/%s.png" % low[:-4]
                    put(OUT + textures[low], images.png(w, h, rows), abgeleitet_von=orig + real,
                        werkzeug=TOOL + ": DXT decoded, RGBA unchanged", **derived)
        return textures[low]

    names = set()
    for unit in unit_files:
        real, data = pkg.read("units/%s.lua" % unit)
        names.update(model_names(data.decode("latin-1")))
    out = {}
    for name in sorted(names):
        real, data = read("objects3d/", name)
        stem = name.rsplit(".", 1)[0]
        if real is None or not STEM.fullmatch(stem):
            print("skipped, not in the package: %r" % name)
            continue
        put(orig + real, data, originalpfad=real, **origin)
        source = orig + real
        if name.endswith(".dae"):
            real_lua, lua = read("objects3d/", name + ".lua")
            put(orig + real_lua, lua, originalpfad=real_lua, **origin)
            model = dae.parse(data, lua.decode("latin-1"))
            source += ", " + orig + real_lua
        else:
            model = s3o.parse(data)
        color, other = texture(model["tex1"]), texture(model["tex2"])
        if color is None:
            print("skipped, no DDS colour texture: %r (%s)" % (name, model["tex1"]))
            continue
        files = {"color": color, "metal_rough": color, "emissive": color}  # the client sets its own material
        gltf, blob = s3o.to_gltf(model, files, stem)
        for suffix, content in ((".gltf", gltf), (".bin", blob)):
            put(OUT + stem + suffix, content, abgeleitet_von=source, werkzeug=TOOL + ": model to glTF 2.0", **derived)
        out[stem] = {"dir": OUT, "gltf": stem + ".gltf", "color": color, "radius": model["radius"],
                     "height": model["height"], "source": source}
        if other is not None:
            out[stem]["other"] = other
    return out


def update(root, pkg, version, unit_files, dry):
    with open(os.path.join(root, "manifest.json"), "rb") as f:
        manifest = json.loads(f.read())
    if manifest.get("game") != "Zero-K " + version:
        raise ValueError("asset folder is %r, package is Zero-K %s" % (manifest.get("game"), version))
    listing = os.path.join(root, "HERKUNFT.csv")
    with open(listing, encoding="utf-8", newline="") as f:
        reader = csv.DictReader(f)
        fields, rows = reader.fieldnames, {r["pfad"]: r for r in reader}
    files = {}
    today = datetime.date.today().isoformat()

    def put(rel, data, **origin):
        digest = hashlib.sha256(data).hexdigest()
        old = rows.get(rel)
        if old is not None:  # already stored (e.g. a shared texture): keep the row, content must match
            if old["sha256"] != digest:
                raise ValueError("content differs: %s" % rel)
            return
        files[rel] = data
        row = {k: "" for k in fields}
        row.update(origin, pfad=rel, sha256=digest, datum=today)
        rows[rel] = row

    manifest["wrecks"] = add(put, pkg, version, unit_files)
    data = json.dumps(manifest, indent=1, sort_keys=True).encode()
    rows["manifest.json"]["sha256"] = hashlib.sha256(data).hexdigest()
    print("%d new files, %d bytes; %d wreck models" % (len(files), sum(map(len, files.values())),
                                                      len(manifest["wrecks"])))
    if dry:
        return
    files["manifest.json"] = data
    text = io.StringIO()
    w = csv.DictWriter(text, fields, lineterminator="\n")
    w.writeheader()
    w.writerows(rows[k] for k in sorted(rows))
    files["HERKUNFT.csv"] = text.getvalue().encode()
    for rel, content in files.items():
        path = os.path.join(root, rel)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "wb") as f:
            f.write(content)


def main(argv=None):
    import convert
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--install", required=True)
    ap.add_argument("--sdp", required=True)
    ap.add_argument("out")
    ap.add_argument("--dry-run", action="store_true")
    a = ap.parse_args(argv)
    pkg = rapid.Rapid(a.install, a.sdp)
    text = pkg.read("modinfo.lua")[1].decode("latin-1")
    m = re.search(r"version\s*=\s*['\"]([\w.\-]+)['\"]", text)
    if not m:
        raise ValueError("version not found")
    update(a.out, pkg, m.group(1), convert.unit_files(), a.dry_run)


if __name__ == "__main__":
    main()
