"""SMF/SMT (Spring-Karte) lesen: Hoehen, Farbtextur aus Kacheln, Licht aus SMD. Nur Formatfakten, eigener Code.

SMF-Kopf: "spring map file\\0", version, mapid, mapx, mapy, squareSize, texelPerSquare, tileSize,
minHeight, maxHeight, heightmapPtr, typeMapPtr, tilesPtr, minimapPtr, metalmapPtr, featurePtr, numExtraHeaders.
Hoehe: uint16 (mapx+1) x (mapy+1), h = min + raw * (max - min) / 65535.
Kacheln: numTileFiles, numTiles, je Datei (Anzahl, Name), dann int32-Index (mapx/4) x (mapy/4).
SMT: "spring tilefile\\0", version, numTiles, tileSize, compression (1 = DXT1); je Kachel 4 DXT1-Stufen (680 Byte bei 32 px).
"""
import math, re, struct
from images import decode_dxt, encode_dxt1, half, dds_dxt1

MAX_SIDE = 4096  # Felder je Achse
MAX_VALUE = 1e12  # magnitude of a light value or position (real maps: up to 1e9); beyond or non-finite: left out
MAX_STARTS = 256


def parse_smf(data):
    if data[:16] != b"spring map file\0":
        raise ValueError("keine SMF")
    (version, _mapid, mapx, mapy, square, texel, tile, hmin, hmax,
     hptr, _type, tptr, _mini, _metal, _feat, _extra) = struct.unpack_from("<7i2f7i", data, 16)
    if not (0 < mapx <= MAX_SIDE and 0 < mapy <= MAX_SIDE and mapx % 4 == 0 and mapy % 4 == 0):
        raise ValueError("SMF-Groesse ungueltig")
    if (square, texel, tile) != (8, 8, 32) or not math.isfinite(hmin) or not math.isfinite(hmax) or hmax < hmin:
        raise ValueError("SMF-Werte nicht unterstuetzt")
    n = (mapx + 1) * (mapy + 1)
    if not 0 <= hptr <= len(data) - 2 * n:
        raise ValueError("SMF-Hoehen ausserhalb")
    raw = struct.unpack_from("<%dH" % n, data, hptr)
    if not 0 <= tptr <= len(data) - 8:
        raise ValueError("SMF-Kacheln ausserhalb")
    nfiles, ntiles = struct.unpack_from("<ii", data, tptr)
    if not (0 < nfiles <= 16 and 0 < ntiles <= 1 << 20):
        raise ValueError("SMF-Kachelkopf ungueltig")
    pos, files = tptr + 8, []
    for _ in range(nfiles):
        count = struct.unpack_from("<i", data, pos)[0]
        end = data.index(b"\0", pos + 4)
        files.append((count, data[pos + 4:end].decode("latin-1")))
        pos = end + 1
    tw, th = mapx // 4, mapy // 4
    if pos + 4 * tw * th > len(data):
        raise ValueError("SMF-Kachelindex ausserhalb")
    index = struct.unpack_from("<%di" % (tw * th), data, pos)
    if any(not 0 <= i < ntiles for i in index):
        raise ValueError("SMF-Kachelindex ungueltig")
    return {"version": version, "mapx": mapx, "mapy": mapy, "min": hmin, "max": hmax,
            "heights_raw": raw, "tile_files": files, "num_tiles": ntiles, "tile_index": index}


def parse_smt(data):
    if data[:16] != b"spring tilefile\0":
        raise ValueError("keine SMT")
    version, ntiles, size, comp = struct.unpack_from("<4i", data, 16)
    if ntiles == 0 and (len(data) - 32) % 680 == 0:
        ntiles = (len(data) - 32) // 680  # some tile files leave the count empty; the engine uses the SMF's
    if (size, comp) != (32, 1) or not 0 < ntiles <= 1 << 20 or 32 + ntiles * 680 > len(data):
        raise ValueError("SMT nicht unterstuetzt")
    return {"version": version, "tiles": ntiles, "data": data, "start": 32}


def heights(smf):
    lo, hi = smf["min"], smf["max"]
    return [lo + r * (hi - lo) / 65535.0 for r in smf["heights_raw"]]


def color_dds(smf, smts):
    """Gesamtbild als DXT1-DDS: Stufen 0-3 aus den Kachelstufen umkopiert, kleinere neu kodiert."""
    tiles = []
    for t in smts:
        tiles += [t["data"][t["start"] + 680 * i:t["start"] + 680 * (i + 1)] for i in range(t["tiles"])]
    if len(tiles) < smf["num_tiles"]:
        raise ValueError("SMT hat zu wenige Kacheln")
    tw, th = smf["mapx"] // 4, smf["mapy"] // 4
    offsets, sizes = [0, 512, 640, 672], [8, 4, 2, 1]  # Byte-Versatz und Bloecke je Seite je Stufe
    levels = []
    for lv in range(4):
        b = sizes[lv]
        rows = []
        for ty in range(th):
            band = [bytearray() for _ in range(b)]
            for tx in range(tw):
                tile = tiles[smf["tile_index"][ty * tw + tx]]
                for r in range(b):
                    s = offsets[lv] + r * b * 8
                    band[r] += tile[s:s + b * 8]
            rows += band
        levels.append(b"".join(bytes(r) for r in rows))
    w, h = tw * 32 >> 3, th * 32 >> 3
    img = decode_dxt(levels[3], w, h, "DXT1")
    preview = (w, h, img)
    while w > 1 or h > 1:
        img, w, h = half(img, w, h)
        levels.append(encode_dxt1(img, w, h))
    return dds_dxt1(tw * 32, th * 32, levels), preview


def normal_map(hs, sx, sz, square=8.0):
    """RGB-Normalen je Hoehenpunkt (x, z nach Recoil-Achsen; R = x, G = Hoehe, B = z), Zeile 0 = z 0."""
    rows = []
    for z in range(sz):
        line = bytearray(sx * 4)
        for x in range(sx):
            l, r = hs[z * sx + max(0, x - 1)], hs[z * sx + min(sx - 1, x + 1)]
            u, d = hs[max(0, z - 1) * sx + x], hs[min(sz - 1, z + 1) * sx + x]
            nx, ny, nz = (l - r), 2.0 * square, (u - d)
            ln = math.sqrt(nx * nx + ny * ny + nz * nz)
            line[x * 4:x * 4 + 4] = bytes((int((nx / ln * 0.5 + 0.5) * 255), int((ny / ln * 0.5 + 0.5) * 255),
                                           int((nz / ln * 0.5 + 0.5) * 255), 255))
        rows.append(bytes(line))
    return rows


def _box(vals, w, h, r):
    """Mittelwert im Quadrat (2r+1)^2 mit Randwiederholung, ueber Praefixsummen je Achse."""
    def line(a, n):
        pre = [0.0]
        for v in a:
            pre.append(pre[-1] + v)
        out = []
        for i in range(n):
            lo, hi = i - r, i + r
            s = pre[min(n, hi + 1)] - pre[max(0, lo)]
            s += a[0] * max(0, -lo) + a[-1] * max(0, hi - n + 1)
            out.append(s / (2 * r + 1))
        return out
    rows = [line(vals[z * w:(z + 1) * w], w) for z in range(h)]
    cols = [line([rows[z][x] for z in range(h)], h) for x in range(w)]
    return [cols[x][z] for z in range(h) for x in range(w)]


def occlusion(hs, sx, sz, square=8.0):
    """Grauwert je Hoehenpunkt (255 frei, dunkler in Mulden und am Fuss von Haengen), Zeile 0 = z 0."""
    dark = [0.0] * (sx * sz)
    for r, weight in ((2, 0.9), (6, 0.6), (16, 0.35)):
        mean = _box(hs, sx, sz, r)
        scale = weight / (r * square)
        for i in range(sx * sz):
            dark[i] += max(0.0, mean[i] - hs[i]) * scale
    return [bytes(max(40, min(255, int(255 * (1.0 - min(1.0, d * 1.6))))) for d in dark[z * sx:(z + 1) * sx])
            for z in range(sz)]


def parse_smd(text):
    """Licht, Nebel, Himmel und Startpunkte aus der SMD (Schluessel=Werte;)."""
    def numbers(words):
        try:
            out = [float(v) for v in words]
        except ValueError:
            return None
        return out if all(abs(v) <= MAX_VALUE for v in out) else None  # false for inf and nan too

    def floats(key):
        # No "\s*" before the value: it would overlap with the spaces of the class (quadratic).
        m = re.search(r"\b%s\s*=([-0-9.eE \t\r\n]*);" % key, text)
        words = m.group(1).split() if m else []
        return numbers(words) if 0 < len(words) <= 4 else None
    starts = []
    for m in re.finditer(r"StartPosX\s*=\s*([-0-9.]+);\s*StartPosZ\s*=\s*([-0-9.]+);", text):
        pos = numbers(m.groups())
        if pos and len(starts) < MAX_STARTS:
            starts.append(pos)
    void = re.search(r"\bVoidWater\s*=\s*(\d+)", text)
    keys = ["SunDir", "SunColor", "SkyColor", "FogColor", "FogStart", "CloudColor",
            "GroundAmbientColor", "GroundSunColor", "UnitAmbientColor", "UnitSunColor"]
    out = {k: floats(k) for k in keys}
    out["VoidWater"] = bool(void and int(void.group(1)))
    out["StartPositions"] = starts
    return {k: v for k, v in out.items() if v is not None}
