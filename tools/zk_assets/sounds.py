"""Copy the reply sounds (sounds/reply/) unchanged and write which unit type uses which, as Zero-K's
LuaUI/Configs/sounds_noises.lua decides it (read as data, never executed).

The input is foreign data: uncompressed PCM WAV only, with checked name, header and size; all reads go through
rapid.py (pool path, length, md5). Standard library only.

    python3 -I tools/zk_assets/sounds.py --install <wd> --sdp <wd>/packages/<hash>.sdp assets-extern [--dry-run]

adds to an existing asset folder (manifest.json "sounds", originals, HERKUNFT.csv); convert.py calls add() itself.
"""
import argparse, csv, datetime, hashlib, io, json, os, re, struct, sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import luadata  # noqa: E402
import rapid  # noqa: E402

TOOL = "tools/zk_assets/sounds.py"
CONFIG = "luaui/configs/sounds_noises.lua"
REPLY = "sounds/reply/"
NOTICE = REPLY + "origin.txt"
# One unit definition that stands for all commanders created in game (dyntrainer_*_base and the player's own).
COMMANDER = "dynstrike1"
KINDS = ("select", "ok", "build")
MAX_BYTES = 2 * 1024 * 1024  # same limit as view/external_assets.gd
MAX_VOLUME = 8.0
SOUND = re.compile(r"[A-Za-z0-9_\-]+")
AUTHOR = "see sounds/reply/origin.txt, otherwise Zero-K contributors (not named per file)"
LICENSE = ("per source named in sounds/reply/origin.txt; else GPL-2.0+ or Public Domain (legal.txt, 'unless "
           "otherwise specified')")


def check_wav(name, data):
    """Uncompressed PCM, one or two channels, 8 or 16 bit, all chunks inside the file."""
    bad = ValueError("not an acceptable WAV: %s" % name)
    if not 44 <= len(data) <= MAX_BYTES or data[:4] != b"RIFF" or data[8:12] != b"WAVE":
        raise bad
    at, form = 12, False
    while at + 8 <= len(data):
        tag, size = data[at:at + 4], struct.unpack_from("<I", data, at + 4)[0]
        if size > len(data) - at - 8:
            raise bad
        if tag == b"fmt ":
            if size < 16:
                raise bad
            kind, channels, rate, _, _, bits = struct.unpack_from("<HHIIHH", data, at + 8)
            if kind != 1 or channels not in (1, 2) or not 1000 <= rate <= 192000 or bits not in (8, 16):
                raise bad
            form = True
        elif tag == b"data":
            if form and size:
                return
            raise bad
        at += 8 + size + (size & 1)
    raise bad


def _first(value):
    """The sound name of an entry {"name"} / {1: "name", "volume": v} of the table."""
    name = value.get(1, value.get(1.0)) if isinstance(value, dict) else None
    return name if isinstance(name, str) and SOUND.fullmatch(name) else None


def custom_params(text):
    """The literal sound custom parameters of a unit definition file."""
    text = re.sub(r"--\[\[.*?\]\]|--(?!\[)[^\n]*", "", text, flags=re.S)
    pattern = r"\b(sound(?:ok|select|build)(?:_vol)?|commtype)\s*=\s*(?:\[\[([^\]\n]*)\]\]|\"([^\"\n]*)\"|'([^'\n]*)')"
    return {m.group(1).lower(): "".join(g or "" for g in m.groups()[1:]) for m in re.finditer(pattern, text, re.I)}


def entry(base, params, overrides, factor):
    """What the Zero-K file returns for one unit: {kind: [sound, volume]}."""
    found = {}
    for kind in KINDS:
        value = (base or {}).get(kind)
        if _first(value):
            found[kind] = (_first(value), value.get("volume", 1.0))
        sound = params.get("sound" + kind)
        if sound and SOUND.fullmatch(sound):
            found[kind] = (sound, overrides.get(sound, float(params.get("sound%s_vol" % kind, 1))))
    out = {}
    for kind, (sound, volume) in found.items():
        volume = overrides.get(sound, volume) * factor
        if not 0 <= volume <= MAX_VOLUME:
            raise ValueError("volume not allowed: %s %r" % (sound, volume))
        out[kind] = [sound, round(volume, 4)]
    return out


def table(pkg):
    """({defid: entry}, commander entry) of the package."""
    text = pkg.read(CONFIG)[1].decode("latin-1")
    units = luadata.find_table(text, "sounds")
    overrides = luadata.find_table(text, "volumeOverrides")
    factor = re.search(r"^local VOLUME_MULT\s*=\s*([\d.]+)", text, re.M)
    alarm = re.search(r"^local commanderUnderAttack\s*=\s*\"(\w+)\"", text, re.M)
    volume = re.search(r"soundDef\.underattack\s*=\s*\{[^}]*\bvolume\s*=\s*([\d.]+)", text)
    if not (units and overrides and factor and alarm and volume):
        raise ValueError("sound configuration not understood")
    factor = float(factor.group(1))
    params = {}
    for key in sorted(pkg.entries):
        if key.startswith("units/") and key.endswith(".lua"):
            source = pkg.read(key)[1].decode("latin-1")
            head = re.search(r"return\s*\{\s*(?:\[\s*['\"])?(\w+)", source)
            params[(head.group(1) if head else key[len("units/"):-4]).lower()] = custom_params(source)
    out, commander = {}, None
    for defid in sorted(set(units) | set(params)):
        custom = params.get(defid, {})
        found = entry(units.get(defid), custom, overrides, factor)
        if "commtype" in custom:
            found["underattack"] = [alarm.group(1), float(volume.group(1))]
        if found:
            out[defid] = found
        if defid == COMMANDER:
            commander = found
    if not commander or "underattack" not in commander:
        raise ValueError("commander sounds not found")
    return out, commander


def add(put, pkg, version):
    """Store the originals through put(rel, data, **origin); returns the manifest entry "sounds"."""
    base = "original/zero-k-%s/" % version
    units, commander = table(pkg)
    files = {}

    def store(real, data):
        put(base + real, data, quelle="Zero-K %s (rapid)" % version, originalpfad=real, autor=AUTHOR,
            lizenz=LICENSE, art="original", werkzeug=TOOL)

    for name in sorted({v[0] for e in list(units.values()) + [commander] for v in e.values()}):
        key = (REPLY + name + ".wav").lower()
        if key not in pkg.entries:  # the original reports it and stays silent
            print("sound missing in the package: %s" % name)
            continue
        real, data = pkg.read(key)
        check_wav(real, data)
        store(real, data)
        files[name] = real
    if NOTICE in pkg.entries:
        store(*pkg.read(NOTICE))
    return {"dir": base, "files": files, "units": units, "commander": commander}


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
        if old is not None:  # already stored: keep the row, content must match
            if old["sha256"] != digest:
                raise ValueError("content differs: %s" % rel)
            return
        files[rel] = data
        row = {k: "" for k in fields}
        row.update(origin, pfad=rel, sha256=digest, datum=today)
        rows[rel] = row

    manifest["sounds"] = add(put, pkg, version)
    data = json.dumps(manifest, indent=1, sort_keys=True).encode()
    rows["manifest.json"]["sha256"] = hashlib.sha256(data).hexdigest()
    print("%d new files, %d bytes; %d sounds for %d unit types; manifest %d bytes" % (
        len(files), sum(map(len, files.values())), len(manifest["sounds"]["files"]),
        len(manifest["sounds"]["units"]), len(data)))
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
