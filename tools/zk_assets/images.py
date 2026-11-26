"""DDS lesen (DXT1/3/5, unkomprimiert), DXT1 kodieren, DDS und PNG schreiben. Nur Standardbibliothek.

Bilder sind Listen von Zeilen aus bytes (RGBA, 4 Byte je Pixel), Zeile 0 oben.
"""
import struct, zlib

MAX_SIDE = 8192
DDSD_MIPMAPCOUNT = 0x20000
FOURCC = 0x4


def _color565(c):
    r, g, b = (c >> 11) & 31, (c >> 5) & 63, c & 31
    return ((r << 3) | (r >> 2), (g << 2) | (g >> 4), (b << 3) | (b >> 2))


def _colors(block, dxt1):
    c0, c1 = struct.unpack_from("<HH", block, 0)
    a, b = _color565(c0), _color565(c1)
    if c0 > c1 or not dxt1:
        return [a + (255,), b + (255,),
                tuple((2 * a[i] + b[i]) // 3 for i in range(3)) + (255,),
                tuple((a[i] + 2 * b[i]) // 3 for i in range(3)) + (255,)]
    return [a + (255,), b + (255,), tuple((a[i] + b[i]) // 2 for i in range(3)) + (255,), (0, 0, 0, 0)]


def _alpha5(block):
    a0, a1 = block[0], block[1]
    if a0 > a1:
        table = [a0, a1] + [((7 - i) * a0 + i * a1) // 7 for i in range(1, 7)]
    else:
        table = [a0, a1] + [((5 - i) * a0 + i * a1) // 5 for i in range(1, 5)] + [0, 255]
    bits = int.from_bytes(block[2:8], "little")
    return [table[(bits >> (3 * i)) & 7] for i in range(16)]


def decode_dxt(data, width, height, kind):
    """Liefert RGBA-Zeilen. kind: 'DXT1', 'DXT3' oder 'DXT5'."""
    size = 8 if kind == "DXT1" else 16
    bw, bh = max(1, (width + 3) // 4), max(1, (height + 3) // 4)
    if len(data) < bw * bh * size:
        raise ValueError("DXT-Daten zu kurz")
    rows = [bytearray(width * 4) for _ in range(height)]
    pos = 0
    for by in range(bh):
        for bx in range(bw):
            block = data[pos:pos + size]
            pos += size
            if kind == "DXT1":
                alpha, color = None, block
            elif kind == "DXT3":
                bits = int.from_bytes(block[:8], "little")
                alpha, color = [((bits >> (4 * i)) & 15) * 17 for i in range(16)], block[8:]
            else:
                alpha, color = _alpha5(block[:8]), block[8:]
            palette = _colors(color, kind == "DXT1")
            idx = struct.unpack_from("<I", color, 4)[0]
            for i in range(16):
                x, y = bx * 4 + (i & 3), by * 4 + (i >> 2)
                if x < width and y < height:
                    px = palette[(idx >> (2 * i)) & 3]
                    a = px[3] if alpha is None else alpha[i]
                    rows[y][x * 4:x * 4 + 4] = bytes((px[0], px[1], px[2], a))
    return [bytes(r) for r in rows]


def read_dds(data):
    """Liefert (width, height, RGBA-Zeilen) der obersten Stufe."""
    if data[:4] != b"DDS " or len(data) < 128:
        raise ValueError("kein DDS")
    height, width = struct.unpack_from("<II", data, 12)
    if not (0 < width <= MAX_SIDE and 0 < height <= MAX_SIDE):
        raise ValueError("DDS-Groesse ungueltig")
    pf_flags, fourcc, bits = struct.unpack_from("<I4sI", data, 80)
    body = data[128:]
    if pf_flags & FOURCC:
        kind = fourcc.decode("ascii", "replace")
        if kind not in ("DXT1", "DXT3", "DXT5"):
            raise ValueError("DDS-Format nicht unterstuetzt: %s" % kind)
        return width, height, decode_dxt(body, width, height, kind)
    if bits not in (24, 32):
        raise ValueError("DDS-Bittiefe nicht unterstuetzt")
    masks = struct.unpack_from("<4I", data, 92)
    step = bits // 8
    if len(body) < width * height * step:
        raise ValueError("DDS-Daten zu kurz")
    shifts = [(m & -m).bit_length() - 1 if m else -1 for m in masks]
    rows = []
    for y in range(height):
        out = bytearray(width * 4)
        for x in range(width):
            v = int.from_bytes(body[(y * width + x) * step:(y * width + x + 1) * step], "little")
            for c in range(4):
                out[x * 4 + c] = ((v & masks[c]) >> shifts[c]) if shifts[c] >= 0 else 255
        rows.append(bytes(out))
    return width, height, rows


def _to565(r, g, b):
    return ((r >> 3) << 11) | ((g >> 2) << 5) | (b >> 3)


def encode_dxt1(rows, width, height):
    """Einfacher DXT1-Kodierer (Endpunkte nach Helligkeit), fuer kleine Mipstufen."""
    out = bytearray()
    for by in range(0, height, 4):
        for bx in range(0, width, 4):
            px = []
            for i in range(16):
                x, y = min(width - 1, bx + (i & 3)), min(height - 1, by + (i >> 2))
                px.append(tuple(rows[y][x * 4:x * 4 + 3]))
            lum = [p[0] * 3 + p[1] * 6 + p[2] for p in px]
            hi, lo = px[lum.index(max(lum))], px[lum.index(min(lum))]
            c0, c1 = _to565(*hi), _to565(*lo)
            if c0 < c1:
                c0, c1, hi, lo = c1, c0, lo, hi
            if c0 == c1:
                out += struct.pack("<HHI", c0, c1, 0)
                continue
            a, b = _color565(c0), _color565(c1)
            pal = [a, b, tuple((2 * a[i] + b[i]) // 3 for i in range(3)), tuple((a[i] + 2 * b[i]) // 3 for i in range(3))]
            idx = 0
            for i, p in enumerate(px):
                best = min(range(4), key=lambda k: sum((p[c] - pal[k][c]) ** 2 for c in range(3)))
                idx |= best << (2 * i)
            out += struct.pack("<HHI", c0, c1, idx)
    return bytes(out)


def half(rows, width, height):
    """Halbiert ein RGBA-Bild (Mittel aus 2x2)."""
    w, h = max(1, width // 2), max(1, height // 2)
    out = []
    for y in range(h):
        a, b = rows[min(height - 1, 2 * y)], rows[min(height - 1, 2 * y + 1)]
        line = bytearray(w * 4)
        for x in range(w):
            i, j = min(width - 1, 2 * x) * 4, min(width - 1, 2 * x + 1) * 4
            for c in range(4):
                line[x * 4 + c] = (a[i + c] + a[j + c] + b[i + c] + b[j + c] + 2) // 4
        out.append(bytes(line))
    return out, w, h


def dds_dxt1(width, height, levels):
    """DDS-Datei aus fertigen DXT1-Stufen (Stufe 0 zuerst)."""
    flags = 0x1 | 0x2 | 0x4 | 0x1000 | 0x80000 | DDSD_MIPMAPCOUNT
    head = struct.pack("<4sIIIIIII", b"DDS ", 124, flags, height, width, len(levels[0]), 0, len(levels))
    head += b"\0" * 44
    head += struct.pack("<II4sIIIII", 32, FOURCC, b"DXT1", 0, 0, 0, 0, 0)
    head += struct.pack("<IIIII", 0x1000 | 0x400000 | 0x8, 0, 0, 0, 0)
    assert len(head) == 128
    return head + b"".join(levels)


def png(width, height, rows, channels=4):
    """PNG aus Zeilen; channels 4 (RGBA), 3 (RGB, Eingabe RGBA) oder 1 (Grau, Eingabe 1 Byte je Pixel)."""
    if channels == 3:
        rows = [bytes(b for i, b in enumerate(r) if i % 4 != 3) for r in rows]
    raw = b"".join(b"\0" + r for r in rows)
    chunk = lambda t, b: struct.pack(">I", len(b)) + t + b + struct.pack(">I", zlib.crc32(t + b) & 0xFFFFFFFF)
    kind = {4: 6, 3: 2, 1: 0}[channels]
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, kind, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))


def read_png(data):
    """Liest eigene PNGs (8 Bit, Filter 0, ohne Interlace); fuer Tests."""
    assert data[:8] == b"\x89PNG\r\n\x1a\n"
    i, idat, w = 8, b"", 0
    while i < len(data):
        n, t = struct.unpack_from(">I4s", data, i)
        body = data[i + 8:i + 8 + n]
        if t == b"IHDR":
            w, h, _, kind = struct.unpack_from(">IIBB", body)
        elif t == b"IDAT":
            idat += body
        i += 12 + n
    ch = {6: 4, 2: 3, 0: 1}[kind]
    raw = zlib.decompress(idat)
    return w, h, ch, [raw[y * (w * ch + 1) + 1:(y + 1) * (w * ch + 1)] for y in range(h)]


def _planes(rows, w, h):
    return [[[r[x * 4 + c] for x in range(w)] for r in rows] for c in range(4)]


def _rows(planes, w, h):
    return [bytes(max(0, min(255, int(planes[c][y][x] + 0.5))) for x in range(w) for c in range(4)) for y in range(h)]


def _double(plane, w, h):
    """2x bilinear mit Pixelmitten (0.75/0.25)."""
    wide = []
    for r in plane:
        line = []
        for x in range(w):
            a, l, rr = r[x], r[max(0, x - 1)], r[min(w - 1, x + 1)]
            line += [0.75 * a + 0.25 * l, 0.75 * a + 0.25 * rr]
        wide.append(line)
    out = []
    for y in range(h):
        a, u, d = wide[y], wide[max(0, y - 1)], wide[min(h - 1, y + 1)]
        out.append([0.75 * a[x] + 0.25 * u[x] for x in range(2 * w)])
        out.append([0.75 * a[x] + 0.25 * d[x] for x in range(2 * w)])
    return out


def _blur(plane, w, h):
    hor = [[(r[max(0, x - 1)] + 2 * r[x] + r[min(w - 1, x + 1)]) * 0.25 for x in range(w)] for r in plane]
    return [[(hor[max(0, y - 1)][x] + 2 * hor[y][x] + hor[min(h - 1, y + 1)][x]) * 0.25 for x in range(w)]
            for y in range(h)]


def upscale2(rows, w, h, sharpen=0.7):
    """Verdoppelt die Aufloesung (bilinear) und schaerft RGB (Unscharfmaske); Alpha (Teammaske) nur gefiltert."""
    planes = [_double(p, w, h) for p in _planes(rows, w, h)]
    w2, h2 = 2 * w, 2 * h
    for c in range(3):
        soft = _blur(planes[c], w2, h2)
        planes[c] = [[v + sharpen * (v - s) for v, s in zip(a, b)] for a, b in zip(planes[c], soft)]
    return _rows(planes, w2, h2), w2, h2


def luminance_detail(rows, w, h):
    """Hochpass der Helligkeit (0..255, Mitte 128) als Relief fuer den Shader."""
    lum = [[(r[x * 4] * 299 + r[x * 4 + 1] * 587 + r[x * 4 + 2] * 114) / 1000.0 for x in range(w)] for r in rows]
    soft = _blur(_blur(lum, w, h), w, h)
    return [[128 + 1.6 * (a - b) for a, b in zip(l, s)] for l, s in zip(lum, soft)]
