"""Helle Metallvorkommen in der Farbtextur der Karte finden (DXT1, Stufe 0).

Die Karte malt Metallstellen als blasse, verwaschene Flecken in den Boden. Der Client uebermalt sie mit
Boden und zeichnet dort ein scharfes Vorkommen; dazu braucht er Mitte und Radius (in Elmos). Nur Standardbibliothek.

    python3 -I tools/zk_assets/spots.py assets-extern [--dry-run]   # ergaenzt manifest.json und HERKUNFT.csv
"""
import argparse, csv, hashlib, io, json, os, struct

MIN_BLOCKS = 12   # 4x4-Bloecke mit hellen Texeln je Fleck, darunter Einzelkoerner
REACH = 3         # Bloecke: so weit duerfen helle Bloecke eines Flecks auseinanderliegen
MAX_RADIUS = 96.0  # groessere helle Flaechen sind Gelaende, kein Vorkommen
MAX_SPOTS = 64    # Feldgroesse im Shader (terrain.gdshader)


def _bright(c):
    r, g, b = ((c >> 11) & 31) * 255 // 31, ((c >> 5) & 63) * 255 // 63, (c & 31) * 255 // 31
    hi, lo = max(r, g, b), min(r, g, b)
    return hi >= 150 and g >= 120 and (hi - lo) <= 0.42 * hi


def find_spots(dds, size):
    """dds: Dateiinhalt (DXT1), size: Kartengroesse (x, z) in Elmos. Liefert [[x, z, radius], ...]."""
    if dds[:4] != b"DDS " or dds[84:88] != b"DXT1" or len(dds) < 128:
        raise ValueError("kein DXT1-DDS")
    height, width = struct.unpack_from("<II", dds, 12)
    bw, bh = (width + 3) // 4, (height + 3) // 4
    if len(dds) < 128 + bw * bh * 8:
        raise ValueError("DDS-Daten zu kurz")
    marked = set()
    for i, (c0, c1, _) in enumerate(struct.iter_unpack("<HHI", dds[128:128 + bw * bh * 8])):
        if _bright(c0) or _bright(c1):
            marked.add((i % bw, i // bw))
    found = []
    while marked:
        todo = [marked.pop()]
        group = []
        while todo:
            x, y = todo.pop()
            group.append((x, y))
            for dy in range(-REACH, REACH + 1):
                for dx in range(-REACH, REACH + 1):
                    if (x + dx, y + dy) in marked:
                        marked.remove((x + dx, y + dy))
                        todo.append((x + dx, y + dy))
        if len(group) < MIN_BLOCKS:
            continue
        xs, ys = [g[0] for g in group], [g[1] for g in group]
        sx, sz = size[0] / bw, size[1] / bh
        cx, cz = (min(xs) + max(xs) + 1) / 2 * sx, (min(ys) + max(ys) + 1) / 2 * sz
        radius = max((max(xs) - min(xs) + 1) * sx, (max(ys) - min(ys) + 1) * sz) / 2
        if radius <= MAX_RADIUS:
            found.append((len(group), [round(cx, 1), round(cz, 1), round(radius, 1)]))
    found.sort(key=lambda f: -f[0])
    return sorted((s for _, s in found[:MAX_SPOTS]), key=lambda s: (s[1], s[0]))


def update(root, dry):
    path = os.path.join(root, "manifest.json")
    with open(path, "rb") as f:
        manifest = json.loads(f.read())
    for name, m in manifest["maps"].items():
        with open(os.path.join(root, m["dir"], m["color"]), "rb") as f:
            m["spots"] = find_spots(f.read(), m["size"])
        print("%s: %d Metallstellen" % (name, len(m["spots"])))
    if dry:
        return
    data = json.dumps(manifest, indent=1, sort_keys=True).encode()
    with open(path, "wb") as f:
        f.write(data)
    listing = os.path.join(root, "HERKUNFT.csv")
    with open(listing, encoding="utf-8", newline="") as f:
        reader = csv.DictReader(f)
        fields, rows = reader.fieldnames, list(reader)
    for row in rows:
        if row["pfad"] == "manifest.json":
            row["sha256"] = hashlib.sha256(data).hexdigest()
    text = io.StringIO()
    w = csv.DictWriter(text, fields, lineterminator="\n")
    w.writeheader()
    w.writerows(rows)
    with open(listing, "wb") as f:
        f.write(text.getvalue().encode())


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("root", help="assets-extern")
    ap.add_argument("--dry-run", action="store_true")
    args = ap.parse_args()
    update(args.root, args.dry_run)
