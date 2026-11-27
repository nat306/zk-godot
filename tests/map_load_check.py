#!/usr/bin/env python3
"""Load check: the real client loads every map of an asset manifest after hello.map and takes an overview picture.

    xvfb-run -a python3 -I tests/map_load_check.py --assets <asset folder> --out <picture folder> \\
        [--only <map>] [--skip <n>] [--count <n>] [--limit <seconds per map>]

Per map: a mock bridge sends hello with the map name and size, the client runs with --assets and --shots. A map
passes if the client reports the terrain with the expected height grid, the picture metadata says terrain, the
picture shows structure and the log has no script error or asset warning. Results: <out>/loadcheck.json (merged
over several calls). Needs a display (xvfb-run), Godot in $GODOT and an imported project (--import once).
Exit 0: every checked map passed.
"""
import argparse, json, os, struct, subprocess, sys, tempfile, zlib

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import mock_bridge  # noqa: E402

CLIENT = os.path.join(os.path.dirname(HERE), "client")
VIEW = "7-uebersicht"
PORT = int(os.environ.get("ZKG_TEST_PORT", "47800"))
LIMIT = 110         # seconds per map before the client is stopped
SIZE = "640x360"    # a software renderer needs seconds per frame at full size
MIN_SPREAD = 12.0   # standard deviation of the brightness in the picture centre (0..255)


def bridge_for(name, size):
    """Mock bridge for one map: four units near the centre (the picture run waits for them)."""
    w, h = size

    class MapBridge(mock_bridge.Bridge):
        NAME = name
        MAP = (w, h)

        def scene(self):
            return [mock_bridge.unit(uid, defid, "own", w * 0.5 + dx, h * 0.5 + dz, 50.0)
                    for uid, defid, dx, dz in ((mock_bridge.OWN, "dyntrainer_strike_base", 0, 0),
                                               (110, "shieldcon", 120, 0), (111, "shieldraid", 0, 120),
                                               (112, "shieldraid", 120, 120))]

    return MapBridge()


def png_pixels(path):
    """(width, height, channels, rows) of an 8 bit RGB or RGBA PNG without interlacing."""
    with open(path, "rb") as f:
        data = f.read()
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError("not a PNG")
    pos, idat, head = 8, [], None
    while pos < len(data):
        length, kind = struct.unpack_from(">I4s", data, pos)
        body = data[pos + 8:pos + 8 + length]
        if kind == b"IHDR":
            head = struct.unpack(">IIBBBBB", body)
        elif kind == b"IDAT":
            idat.append(body)
        pos += 12 + length
    w, h, depth, color, _, _, interlace = head
    if depth != 8 or color not in (2, 6) or interlace:
        raise ValueError("unsupported PNG layout")
    n = 3 if color == 2 else 4
    raw, rows, prev = zlib.decompress(b"".join(idat)), [], bytes(w * n)
    for y in range(h):
        start = y * (w * n + 1)
        mode, line = raw[start], bytearray(raw[start + 1:start + 1 + w * n])
        if mode:
            for i in range(len(line)):
                a = line[i - n] if i >= n else 0
                b = prev[i]
                c = prev[i - n] if i >= n else 0
                if mode == 1:
                    add = a
                elif mode == 2:
                    add = b
                elif mode == 3:
                    add = (a + b) >> 1
                else:
                    p = a + b - c
                    pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                    add = a if pa <= pb and pa <= pc else (b if pb <= pc else c)
                line[i] = (line[i] + add) & 255
        prev = line
        rows.append(line)
    return w, h, n, rows


def spread(path):
    """Standard deviation of the brightness over a sample grid in the middle half of the picture."""
    w, h, n, rows = png_pixels(path)
    values = [sum(rows[y][x * n:x * n + 3]) / 3.0
              for y in range(h // 4, 3 * h // 4, 4) for x in range(w // 4, 3 * w // 4, 4)]
    mean = sum(values) / len(values)
    return (sum((v - mean) ** 2 for v in values) / len(values)) ** 0.5


def judge(name, size, grid, log, info, picture_spread):
    """Reasons why a load does not count; empty list means passed."""
    reasons = []
    expected = "Gelaende: %s %dx%d" % (name, grid[0], grid[1])  # printed by client/view/terrain.gd
    if expected not in log.splitlines():
        reasons.append("client did not report %r" % expected)
    for mark in ("SCRIPT ERROR", "SHADER ERROR", "Shader compilation failed", "WARNING: Assets:"):
        if mark in log:
            reasons.append("log contains %r" % mark)
    if info is None:
        reasons.append("no picture")
    else:
        if info.get("terrain") is not True:
            reasons.append("client shows no terrain")
        if info.get("map") != name or info.get("map_size") != list(size):
            reasons.append("picture belongs to another map")
        if picture_spread is None or picture_spread < MIN_SPREAD:
            reasons.append("picture without structure (spread %s)" % picture_spread)
    return reasons


def check(godot, assets, folder, name, size, grid, limit=LIMIT):
    os.makedirs(folder, exist_ok=True)
    picture, meta = os.path.join(folder, VIEW + ".png"), os.path.join(folder, VIEW + ".json")
    for old in (picture, meta):
        if os.path.exists(old):
            os.remove(old)
    with tempfile.TemporaryDirectory() as home, tempfile.TemporaryFile("w+") as out:
        env = dict(os.environ, HOME=home, XDG_DATA_HOME=os.path.join(home, "data"),
                   XDG_CONFIG_HOME=os.path.join(home, "config"), XDG_CACHE_HOME=os.path.join(home, "cache"),
                   ZKG_SHOTS_ONLY=VIEW, ZKG_SHOTS_LIVE="1", ZKG_SHOTS_SIZE=SIZE)
        client = subprocess.Popen([godot, "--path", CLIENT, "--display-driver", "x11", "--rendering-driver",
                                   "opengl3", "--audio-driver", "Dummy", "--", "--assets=" + assets,
                                   "--shots=" + folder, "--port=%d" % PORT],
                                  env=env, stdout=out, stderr=subprocess.STDOUT)
        error = None
        try:
            bridge = bridge_for(name, size)
            mock_bridge.create = lambda *a, **k: bridge
            mock_bridge.run(PORT, limit * 10, 0.1, speed=0.0, wait=30.0)  # ends when the client leaves
            client.wait(timeout=10)
        except (OSError, subprocess.TimeoutExpired) as e:
            error = "%s: %s" % (type(e).__name__, e)
        finally:
            if client.poll() is None:
                client.kill()
                client.wait()
        out.seek(0)
        log = out.read()
    with open(os.path.join(folder, "client.log"), "w") as f:
        f.write(log)
    info = value = None
    if os.path.isfile(meta) and os.path.isfile(picture):
        with open(meta) as f:
            info = json.load(f)
        value = round(spread(picture), 1)
    reasons = judge(name, size, grid, log, info, value)
    if error:
        reasons.append(error)
    if client.returncode != 0:
        reasons.append("client exit code %s" % client.returncode)
    return {"ok": not reasons, "reasons": reasons, "spread": value, "picture": picture,
            "renderer": info.get("renderer") if info else None}


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--assets", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--only", action="append")
    ap.add_argument("--skip", type=int, default=0)
    ap.add_argument("--count", type=int)
    ap.add_argument("--limit", type=int, default=LIMIT, help="seconds per map")
    a = ap.parse_args(argv)
    godot = os.environ.get("GODOT", "godot")
    assets, folder = os.path.abspath(a.assets), os.path.abspath(a.out)
    with open(os.path.join(assets, "manifest.json"), "rb") as f:
        maps = json.load(f)["maps"]
    unknown = [n for n in a.only or [] if n not in maps]
    if unknown:
        raise SystemExit("not in the manifest: %s" % ", ".join(unknown))
    names = sorted(a.only or maps)[a.skip:][:a.count]
    result_path = os.path.join(folder, "loadcheck.json")
    os.makedirs(folder, exist_ok=True)
    results = {}
    if os.path.isfile(result_path):
        with open(result_path) as f:
            results = json.load(f)
    failed = 0
    for name in names:
        m = maps[name]
        sub = os.path.join(folder, os.path.basename(m["dir"].rstrip("/")))
        r = check(godot, assets, sub, name, m["size"], (m["heights"]["width"], m["heights"]["height"]), a.limit)
        failed += not r["ok"]
        results[name] = r
        with open(result_path, "w") as f:
            json.dump(results, f, indent=1, sort_keys=True)
        print("%s %s spread %s %s" % ("PASS" if r["ok"] else "FAIL", name, r["spread"], "; ".join(r["reasons"])),
              flush=True)
    print("%d checked, %d failed; %d of %d maps passed so far; %s"
          % (len(names), failed, sum(r["ok"] for n, r in results.items() if n in maps), len(maps), result_path))
    return 1 if failed or not names else 0


if __name__ == "__main__":
    sys.exit(main())
