#!/usr/bin/env python3
"""All Zero-K matchmaker maps in one command: fetch the list, download, read and convert every map.

    python3 -I tools/zk_assets/maps.py --dir <data folder outside Git> --sevenzip <7zz> \\
        [--install <rapid folder> --sdp <game package>] [--only <map name>] [--max-new <n>] [--offline] [--dry-run]

The data folder receives archives/ (downloads, reused), assets/ (client assets with manifest.json and
HERKUNFT.csv) and report.json (one record per map). --out writes the assets elsewhere; an existing manifest
there keeps its other entries. Exit 0: every listed map is converted, 1: failures or maps still open,
3: stopped because free disk space would fall below the reserve.

Archives are untrusted data: start with `python3 -I`; Lua in them is only parsed, never run. A map that takes
too long (--map-seconds, where the system has SIGALRM) or too much memory, or whose data the client could not
read, fails on its own; the other maps stay usable.
"""
import argparse, contextlib, csv, hashlib, io, json, os, re, shutil, signal, struct, sys, time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import archive as archives, convert, fetch, images, luadata, mapdata, metal, rapid, smf  # noqa: E402

TOOL = "tools/zk_assets/maps.py"
VERSION = 2          # raise when the output of a map changes: earlier results are then converted again
DRAW_RADIUS = 40.0   # elmos, radius of a metal spot painted by the client
RESERVE_GB = 10.0
MAP_ESTIMATE = 256 * 1024 * 1024  # more than the assets of the largest map (32x32: about 210 MiB)
MAX_MANIFEST = 1024 * 1024  # as in client/view/external_assets.gd
MAX_ENTRY = 64 * 1024       # manifest bytes of one map (the largest real one needs about 10 KB)
# Colour texture, both as in client/view/external_assets.gd: 16384 pixels per side (a 32x32 map) is the largest
# texture of the target GPUs and of a square Godot image; MAX_DDS is that DXT1 texture with all mip levels.
MAX_TEXTURE_SIDE = 16384
MAX_DDS = 178957112
MAX_HEIGHT = 1e5            # elmos above or below zero
MAP_SECONDS = 900
MAX_MEMORY = 4 * 1024 ** 3
FOLDER = re.compile(r"abgeleitet/terrain/([a-z0-9_]+)/")


class MapTimeout(BaseException):
    """Not an Exception: no handler inside the conversion may swallow it."""


@contextlib.contextmanager
def deadline(seconds):
    """Raises MapTimeout in the block after the given time (main thread, systems with SIGALRM)."""
    if not (seconds and hasattr(signal, "SIGALRM")):
        yield
        return

    def expired(*_):
        raise MapTimeout("map conversion took longer than %g s" % seconds)

    before = signal.signal(signal.SIGALRM, expired)
    signal.setitimer(signal.ITIMER_REAL, seconds)
    try:
        yield
    finally:
        signal.setitimer(signal.ITIMER_REAL, 0)
        signal.signal(signal.SIGALRM, before)


def limit_memory(limit=MAX_MEMORY):
    """Caps the address space of this process where the system allows it: a MemoryError fails one map."""
    try:
        import resource
        soft, hard = resource.getrlimit(resource.RLIMIT_AS)
        if soft == resource.RLIM_INFINITY or soft > limit:
            resource.setrlimit(resource.RLIMIT_AS, (limit, hard))
    except (ImportError, OSError, ValueError):
        pass


def encode(value):
    """JSON as written to disk; ValueError for numbers the client's parser rejects (inf, nan)."""
    return json.dumps(value, indent=1, sort_keys=True, allow_nan=False).encode()


def dds_size(width, height):
    """Bytes of a DXT1 file with all mip levels."""
    size = 128
    while True:
        size += max(1, (width + 3) // 4) * max(1, (height + 3) // 4) * 8
        if width <= 1 and height <= 1:
            return size
        width, height = max(1, width // 2), max(1, height // 2)


def check_entry(entry):
    size = len(encode(entry))
    if size > MAX_ENTRY:
        raise ValueError("manifest entry of %d bytes, at most %d" % (size, MAX_ENTRY))


def slug(name):
    base = re.sub(r"[^a-z0-9]+", "_", name.lower()).strip("_")[:60] or "map"
    return base


def keys_for(names, taken=None):
    """Unique folder name per map. taken {map name: key} of existing folders: they keep theirs."""
    taken = taken or {}
    out, used = {n: taken[n] for n in names if n in taken}, set(taken.values())
    for name in sorted(set(names) - set(out)):
        key = slug(name)
        if key in used:
            key += "_" + hashlib.sha256(name.encode()).hexdigest()[:8]
        used.add(key)
        out[name] = key
    return out


def write_atomic(path, data):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path + ".part", "wb") as f:
        f.write(data)
    os.replace(path + ".part", path)


def load_json(path, default):
    try:
        with open(path, "rb") as f:
            return json.loads(f.read())
    except FileNotFoundError:
        return default


class GameSpots:
    """Spot lists the game ships per map (rapid installation); without one, only map data counts."""
    def __init__(self, install=None, sdp=None):
        self.package = rapid.Rapid(install, sdp) if sdp else None

    def read(self, name):
        if not self.package:
            return None
        key = "luarules/configs/metalspots/%s.lua" % name.lower()
        if key not in self.package.entries:
            return None
        return self.package.read(key)[1].decode("latin-1")


def convert_map(arc, name, key, site_author, record, game):
    """(files as convert.Out, manifest entry, report fields) of one map."""
    found = mapdata.settings(arc)
    smf_name = mapdata.smf_path(arc, found["smf"])
    data = arc.read(smf_name, 256 * 1024 * 1024)
    m = smf.parse_smf(data)
    width, height = m["mapx"] * 8, m["mapy"] * 8  # pixels of the colour texture
    if max(width, height) > MAX_TEXTURE_SIDE or dds_size(width, height) > MAX_DDS:  # known before the costly part
        raise ValueError("map of %dx%d squares is too large for the client" % (m["mapx"], m["mapy"]))
    # Heights in the settings override those of the SMF header.
    for field, k in (("min", "min"), ("max", "max")):
        if found[field] is not None:
            m[k] = found[field]
    if m["max"] < m["min"]:
        raise ValueError("maximum height below minimum height")
    if not max(abs(m["min"]), abs(m["max"])) <= MAX_HEIGHT:
        raise ValueError("heights %g to %g out of range" % (m["min"], m["max"]))
    tile_files = mapdata.smt_paths(arc, smf_name, [n for _, n in m["tile_files"]], found["smt"])
    tiles = [smf.parse_smt(arc.read(n)) for n in tile_files]
    credit = mapdata.credits(arc, found, site_author)
    map_spot_file = next((arc.find(n) for n in ("mapconfig/map_metal_layout.lua",
                                               "mapconfig/map_resource_spot_layout.lua") if arc.find(n)), None)
    size = [m["mapx"] * 8, m["mapy"] * 8]
    spots = metal.resolve(size, metal.read_metal_map(data, m["mapx"], m["mapy"]), found["max_metal"],
                          found["extractor_radius"], game.read(name),
                          arc.read(map_spot_file, luadata.MAX_TEXT).decode("latin-1") if map_spot_file else None,
                          map_spot_file)

    out = convert.Out(None, True)
    d = "abgeleitet/terrain/%s/" % key
    source = "%s (%s)" % (record["url"], name)
    origin = "%s sha256:%s" % (record["file"], record["sha256"])

    def put(file, content, how, member=smf_name):
        out.put(d + file, content, quelle=source, autor=credit["author"] + " (derived)", lizenz=credit["license"],
                art="abgeleitet", abgeleitet_von="%s#%s" % (origin, member), werkzeug=TOOL + ": " + how,
                originalpfad=member)

    sx, sz = m["mapx"] + 1, m["mapy"] + 1
    put("heights.u16", struct.pack("<%dH" % (sx * sz), *m["heights_raw"]), "raw SMF heights (uint16 LE, row = z)")
    dds, (pw, ph, preview) = smf.color_dds(m, tiles)
    put("color.dds", dds, "SMT tiles to DXT1 (mip 0-3 copied, rest encoded)", ",".join(tile_files))
    put("preview.png", images.png(pw, ph, preview, 3), "tile mip 3 decoded", ",".join(tile_files))
    heights = smf.heights(m)
    put("normal.png", images.png(sx, sz, smf.normal_map(heights, sx, sz), 3), "normals from heights")
    put("occlusion.png", images.png(sx, sz, smf.occlusion(heights, sx, sz), 1), "occlusion from heights")

    placed = mapdata.features(data)
    under = sum(1 for h in heights if h < 0) / len(heights)
    extra_features = [n for n in arc.names() if n.lower().startswith(("features/", "objects3d/", "mapconfig/featureplacer/"))]
    missing = ["ground %s made by Lua at game start (%s): only the stored base is shown"
               % (what, member) for what, member in mapdata.runtime_changes(arc)]
    if found["void_water"]:
        if under:
            missing.append("void water: the holes in the ground are not cut out")
    elif under:
        missing.append("water not drawn (%d%% of the ground below sea level)" % max(1, round(under * 100)))
    if not spots["spots"]:
        missing.append("no metal spots painted: " + ("the map computes them with Lua at game start"
                                                      if map_spot_file else "none found in the map data"))
    if placed or extra_features:
        missing.append("map objects not drawn (%d placed by the SMF, %d object files in the archive)"
                       % (sum(placed.values()), len(extra_features)))
    entry = {"dir": d, "size": size, "color": "color.dds", "normal": "normal.png", "occlusion": "occlusion.png",
             "preview": "preview.png",
             "heights": {"file": "heights.u16", "width": sx, "height": sz, "min": m["min"], "max": m["max"], "step": 8},
             "light": found["light"], "source": origin,
             "spots": [[x, z, DRAW_RADIUS] for x, z, _ in spots["spots"]],
             "metal": {"source": spots["source"], "spots": spots["spots"]},
             "credits": credit, "download": record["url"], "missing": missing}
    notes = found["notes"] + spots["notes"]
    if spots["source"] == "metal map" and map_spot_file:
        notes.append("spot positions and values from the metal map; the map's own spot file could differ")
    if found["name"] and found["name"] != name:
        notes.append("name in settings differs: %s" % found["name"])
    fields = {"squares": "%dx%d" % (m["mapx"] // 64, m["mapy"] // 64), "settings": found["source"],
              "heights": [round(min(heights), 1), round(max(heights), 1)], "metal_source": spots["source"],
              "metal_spots": len(spots["spots"]), "author": credit["author"], "license": credit["license"],
              "license_source": credit["license_source"], "license_hints": credit["license_hints"],
              "missing": missing, "notes": notes}
    # Member names of the archive appear in many texts; none may carry a mail address into a written file.
    out.rows = mapdata.scrub(out.rows)
    return out, mapdata.scrub(entry), mapdata.scrub(fields)


class Assets:
    """Asset folder: manifest.json and HERKUNFT.csv, extended map by map.

    Entries of an earlier run that the client could not read (see check_entry) are dropped and so converted again.
    """
    def __init__(self, root, say=print):
        self.root = os.path.abspath(root)
        self.manifest = load_json(os.path.join(self.root, "manifest.json"), None) or {
            "format": 1, "game": "Zero-K", "generator": TOOL, "maps": {}, "models": {}, "units": {},
            "note": "Foreign assets for the private prototype; remove or clear them before any publication."}
        self.rows = {}
        try:
            with open(os.path.join(self.root, "HERKUNFT.csv"), encoding="utf-8", newline="") as f:
                self.rows = {r["pfad"]: r for r in csv.DictReader(f)}
        except FileNotFoundError:
            pass
        for name, entry in list(self.manifest["maps"].items()):
            try:
                check_entry(entry)
            except ValueError as e:
                say("drop  %s: unusable manifest entry (%s)" % (mapdata.clean(name), e))
                del self.manifest["maps"][name]

    def keys(self):
        """{map name: folder name} of the maps in the manifest."""
        found = {n: FOLDER.fullmatch(str(e.get("dir"))) for n, e in self.manifest["maps"].items()}
        return {n: m.group(1) for n, m in found.items() if m}

    def add(self, name, out, entry):
        # Everything is checked before the first file changes.
        check_entry(entry)
        size = len(encode(dict(self.manifest, maps=dict(self.manifest["maps"], **{name: entry}))))
        if size > MAX_MANIFEST:
            raise ValueError("manifest would grow to %d bytes, the client reads at most %d" % (size, MAX_MANIFEST))
        old = self.manifest["maps"].get(name, {}).get("dir")
        for folder in {old, entry["dir"]} - {None}:
            if not FOLDER.fullmatch(folder):
                raise ValueError("unexpected map folder in manifest: %r" % folder)
            for path in [p for p in self.rows if p.startswith(folder)]:
                del self.rows[path]
            shutil.rmtree(os.path.join(self.root, folder), ignore_errors=True)
        for rel, data in out.files.items():
            write_atomic(os.path.join(self.root, rel), data)
        self.rows.update({r["pfad"]: r for r in out.rows})
        self.manifest["maps"][name] = entry
        self.save()

    def save(self):
        data = encode(self.manifest)
        listing = convert.Out(None, True)
        listing.put("manifest.json", data, quelle="own", autor="zk-godot", lizenz="same as repository", art="eigen",
                    werkzeug=TOOL)
        self.rows["manifest.json"] = listing.rows[0]
        write_atomic(os.path.join(self.root, "manifest.json"), data)
        text = io.StringIO()
        w = csv.DictWriter(text, convert.FIELDS, lineterminator="\n")
        w.writeheader()
        w.writerows(self.rows[p] for p in sorted(self.rows))
        write_atomic(os.path.join(self.root, "HERKUNFT.csv"), text.getvalue().encode())

    def intact(self, name):
        entry = self.manifest["maps"].get(name)
        if not entry:
            return False
        paths = [p for p in self.rows if p.startswith(entry["dir"])]
        return bool(paths) and all(
            os.path.isfile(os.path.join(self.root, p))
            and fetch.file_digest(os.path.join(self.root, p)) == self.rows[p]["sha256"] for p in paths)

    def size_of(self, name):
        folder = os.path.join(self.root, self.manifest["maps"][name]["dir"])
        return sum(os.path.getsize(os.path.join(folder, n)) for n in os.listdir(folder))


def run(a, site, say=print):
    data_dir = os.path.abspath(a.dir)
    downloads = os.path.join(data_dir, "archives")
    out_dir = os.path.abspath(a.out or os.path.join(data_dir, "assets"))
    reserve = int(a.reserve_gb * 1e9)
    list_path, report_path = os.path.join(data_dir, "list.json"), os.path.join(data_dir, "report.json")
    maps = load_json(list_path, None) if a.offline else site.map_list()
    if not maps:
        raise SystemExit("no map list (offline without an earlier run, or the site returned nothing)")
    # Author texts of the site are foreign data: no mail addresses in anything written below.
    maps = [{"name": m["name"], "author": mapdata.clean(m["author"])} for m in maps]
    assets = Assets(out_dir, say)
    keys = keys_for([m["name"] for m in maps], assets.keys())
    unknown = [n for n in a.only or [] if n not in keys]
    if unknown:
        raise SystemExit("not in the matchmaker list: %s" % ", ".join(unknown))
    report = load_json(report_path, {"maps": {}})
    records = report["maps"]
    if a.dry_run:
        for m in maps:
            say("plan %-32s %s" % (m["name"], records.get(m["name"], {}).get("status", "open")))
        say("%d maps listed, nothing written" % len(maps))
        return 0
    os.makedirs(downloads, exist_ok=True)
    write_atomic(list_path, json.dumps(maps, indent=1).encode())
    game = GameSpots(a.install, a.sdp)
    sevenzip = a.sevenzip or shutil.which("7zz") or shutil.which("7z") or shutil.which("7za")
    new = 0

    def save():
        listed = [records[m["name"]] for m in maps if m["name"] in records]
        report.update(listed=len(maps), ok=sum(r["status"] == "ok" for r in listed),
                      failed=sum(r["status"] == "error" for r in listed),
                      open=len(maps) - len(listed),
                      archive_bytes=sum(r.get("archive", {}).get("size", 0) for r in listed),
                      asset_bytes=sum(r.get("asset_bytes", 0) for r in listed if r["status"] == "ok"),
                      removed_from_list=sorted(set(records) - set(keys)))
        write_atomic(report_path, encode(report))

    for m in maps:
        name = m["name"]
        if a.only and name not in a.only:
            continue
        if a.max_new is not None and new >= a.max_new:
            break
        old = records.get(name, {})
        started = time.monotonic()
        record = {"status": "error", "key": keys[name]}
        try:
            # A cached archive that could not be read is loaded again, unless there are no requests at all.
            known = None if old.get("archive_unreadable") and not a.offline else old.get("archive")
            got = fetch.obtain(site, name, downloads, known, reserve, a.offline)
            record["archive"] = got
            if (not a.force and old.get("status") == "ok" and old.get("version") == VERSION
                    and old["archive"].get("sha256") == got["sha256"] and old.get("game_spots") == bool(game.package)
                    and assets.intact(name)):
                say("keep  %s" % name)
                continue
            new += 1
            fetch.need_space(data_dir, MAP_ESTIMATE, reserve)
            os.makedirs(out_dir, exist_ok=True)
            fetch.need_space(out_dir, MAP_ESTIMATE, reserve)
            with deadline(a.map_seconds):
                arc = archives.Archive(os.path.join(downloads, got["file"]), sevenzip)
                out, entry, fields = convert_map(arc, name, keys[name], m["author"], got, game)
            encode(fields)  # a report that cannot be written must fail this map, not the run
            assets.add(name, out, entry)
            record.update(fields, status="ok", version=VERSION, game_spots=bool(game.package),
                          asset_bytes=assets.size_of(name))
            say("ok    %s: %s, %d metal spots (%s), archive %.1f MB, assets %.1f MB, %.0f s"
                % (name, record["squares"], record["metal_spots"], record["metal_source"], got["size"] / 1e6,
                   record["asset_bytes"] / 1e6, time.monotonic() - started))
        except fetch.DiskFull as e:
            say("STOP  %s" % e)
            save()
            return 3
        except (Exception, MapTimeout) as e:  # one broken map must not end the run; the reason goes into the report
            record["reason"] = mapdata.clean("%s: %s" % (type(e).__name__, e), 300)
            record.setdefault("archive", old.get("archive", {}))
            if isinstance(e, archives.ArchiveError):
                record["archive_unreadable"] = True
            say("ERROR %s: %s" % (name, record["reason"]))
        records[name] = record
        save()
    save()
    say("%d listed, %d ok, %d failed, %d open; archives %.1f MB, assets %.1f MB; report %s"
        % (report["listed"], report["ok"], report["failed"], report["open"], report["archive_bytes"] / 1e6,
           report["asset_bytes"] / 1e6, report_path))
    return 0 if report["ok"] == report["listed"] else 1


def arguments(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--dir", required=True, help="data folder outside Git")
    ap.add_argument("--out", help="asset folder (default <dir>/assets)")
    ap.add_argument("--sevenzip", help="7-Zip program for .sd7 archives (default: 7zz, 7z or 7za in PATH)")
    ap.add_argument("--install", help="rapid folder with pool/ (for the game's metal spot lists)")
    ap.add_argument("--sdp", help="package index of the game")
    ap.add_argument("--only", action="append", help="map name as listed (repeatable)")
    ap.add_argument("--max-new", type=int, help="convert at most this many maps in this call")
    ap.add_argument("--force", action="store_true", help="convert again even if unchanged")
    ap.add_argument("--offline", action="store_true", help="no requests: cached list and archives only")
    ap.add_argument("--reserve-gb", type=float, default=RESERVE_GB, help="free disk space to keep")
    ap.add_argument("--map-seconds", type=float, default=MAP_SECONDS, help="time limit per map, 0: none")
    ap.add_argument("--dry-run", action="store_true", help="fetch the list only and show the plan")
    a = ap.parse_args(argv)
    if bool(a.install) != bool(a.sdp):
        ap.error("--install and --sdp belong together")
    return a


if __name__ == "__main__":
    limit_memory()
    sys.exit(run(arguments(), fetch.Site()))
