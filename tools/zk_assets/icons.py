"""Copy build pictures (unitpics/), command icons (LuaUI/Images/commands/) and rank icons (LuaUI/Images/Ranks/)
unchanged.

The input is foreign data: PNG only, with checked name, header and size; all reads go through rapid.py
(pool path, length, md5). Standard library only.

    python3 -I tools/zk_assets/icons.py --install <wd> --sdp <wd>/packages/<hash>.sdp assets-extern [--dry-run]

adds to an existing asset folder (manifest.json "icons", originals, HERKUNFT.csv); convert.py calls add() itself.
"""
import argparse, csv, datetime, hashlib, io, json, os, re, struct, sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import rapid  # noqa: E402

TOOL = "tools/zk_assets/icons.py"
UNITPICS = "unitpics/"
COMMANDS = "luaui/images/commands/"
RANKS = "luaui/images/ranks/"
MAX_BYTES = 512 * 1024  # same limit as view/external_assets.gd
MAX_SIDE = 512
SAFE = re.compile(r"[A-Za-z0-9_\-]+(/[A-Za-z0-9_\-]+)*\.[A-Za-z0-9]+")
AUTHOR = "Zero-K contributors (not named per file)"
LICENSE = ("GPL-2.0+ or Public Domain (legal.txt, 'unless otherwise specified'; "
           "no exception found for this folder)")


def check_png(name, data):
    if len(data) > MAX_BYTES or len(data) < 33 or data[:8] != b"\x89PNG\r\n\x1a\n" or data[12:16] != b"IHDR":
        raise ValueError("not an acceptable PNG: %s" % name)
    width, height = struct.unpack_from(">II", data, 16)
    if not (0 < width <= MAX_SIDE and 0 < height <= MAX_SIDE):
        raise ValueError("PNG dimensions not allowed: %s %dx%d" % (name, width, height))


def _strip_comments(text):  # only line comments and --[[ ]]
    return re.sub(r"--\[\[.*?\]\]|--[^\n]*", "", text, flags=re.S)


def build_pictures(pkg, pics):
    """defid -> file name in unitpics/ (lower case), existing pictures only.

    Units: buildPic of the UnitDef, else <defid>.png. Predefined commanders (<id>_base) are only created in game
    from their chassis (gamedata/modularcomms/unitdefgen.lua); a skin replaces the picture (moduledefs.lua).
    """
    out = {}
    for key in sorted(pkg.entries):
        if not (key.startswith("units/") and key.endswith(".lua")):
            continue
        text = pkg.read(key)[1].decode("latin-1")
        head = re.search(r"return\s*\{\s*(?:\[\s*['\"])?(\w+)", text)
        defid = (head.group(1) if head else key[len("units/"):-4]).lower()
        m = re.search(r"^\s*(?:\w+\.)?buildPic\s*=\s*(?:\[\[([^\]\n]*)\]\]|\"([^\"\n]*)\"|'([^'\n]*)')", text, re.M | re.I)
        name = ("".join(g or "" for g in m.groups()) if m else defid + ".png").lower()
        if name in pics:
            out[defid] = name
    predefined = "gamedata/modularcomms/dyncomms_predefined.lua"
    if predefined in pkg.entries:
        text = pkg.read(predefined)[1].decode("latin-1")
        heads = list(re.finditer(r"^\t+(?:ret\.)?(dyn\w+)\s*=\s*\{", text, re.M))
        for i, head in enumerate(heads):
            block = _strip_comments(text[head.end():heads[i + 1].start() if i + 1 < len(heads) else len(text)])
            chassis = re.search(r"\bchassis\s*=\s*\"(\w+)\"", block)
            base = out.get("dyn%s1" % chassis.group(1).lower()) if chassis else None
            skins = [s + ".png" for s in re.findall(r"\"(skin_\w+)\"", block) if s + ".png" in pics]
            if skins or base:
                out[head.group(1).lower() + "_base"] = skins[-1] if skins else base
    return out


def add(put, pkg, version):
    """Store the originals through put(rel, data, **origin); returns the manifest entry "icons"."""
    base = "original/zero-k-%s/" % version
    files = {}  # lower-case package name -> real name
    for key in sorted(pkg.entries):
        if key.startswith((UNITPICS, COMMANDS, RANKS)) and key.endswith(".png"):
            real, data = pkg.read(pkg.entries[key][0])
            if not SAFE.fullmatch(real):
                raise ValueError("file name not allowed: %r" % real)
            check_png(real, data)
            files[key] = real
            put(base + real, data, quelle="Zero-K %s (rapid)" % version, originalpfad=real, autor=AUTHOR,
                lizenz=LICENSE, art="original", werkzeug=TOOL)
    if "legal.txt" in pkg.entries:
        real, data = pkg.read("legal.txt")
        put(base + real, data, quelle="Zero-K %s (rapid)" % version, originalpfad=real, autor=AUTHOR,
            lizenz="license notice of the package", art="original", werkzeug=TOOL)
    pics = {key[len(UNITPICS):] for key in files if key.startswith(UNITPICS)}
    return {"dir": base,
            "builds": {d: files[UNITPICS + n] for d, n in build_pictures(pkg, pics).items()},
            "commands": {key[len(COMMANDS):-4]: real for key, real in files.items() if key.startswith(COMMANDS)},
            "ranks": {key[len(RANKS):-4]: real for key, real in files.items() if key.startswith(RANKS)}}


def update(root, pkg, version, dry):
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
        if old is not None:  # already stored (e.g. a model texture): keep the row, content must match
            if old["sha256"] != digest:
                raise ValueError("content differs: %s" % rel)
            return
        files[rel] = data
        row = {k: "" for k in fields}
        row.update(origin, pfad=rel, sha256=digest, datum=today)
        rows[rel] = row

    manifest["icons"] = add(put, pkg, version)
    data = json.dumps(manifest, indent=1, sort_keys=True).encode()
    rows["manifest.json"]["sha256"] = hashlib.sha256(data).hexdigest()
    print("%d new files, %d bytes; %d build pictures, %d command icons, %d rank icons" % (
        len(files), sum(map(len, files.values())), len(manifest["icons"]["builds"]),
        len(manifest["icons"]["commands"]), len(manifest["icons"]["ranks"])))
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
    update(a.out, pkg, m.group(1), a.dry_run)


if __name__ == "__main__":
    main()
