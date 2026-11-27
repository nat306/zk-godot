#!/usr/bin/env python3
"""Tests for the matchmaker map pipeline (tools/zk_assets/maps.py) with self-generated data: no network, no
7-Zip, no Zero-K files. Also covers the judging part of tests/map_load_check.py.

    python3 -I tests/test_maps.py
"""
import csv, hashlib, io, json, os, re, struct, sys, tempfile, urllib.error, zipfile, zlib

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "tools", "zk_assets"))
sys.path.insert(0, os.path.join(ROOT, "tests"))
import archive, fetch, images, luadata, map_load_check, mapdata, maps, metal, smf  # noqa: E402


def raises(kind, fn, *a, **k):
    try:
        fn(*a, **k)
    except kind:
        return True
    return False


def zip_file(folder, name, members, link=None):
    path = os.path.join(folder, name)
    with zipfile.ZipFile(path, "w") as z:
        for member, data in members.items():
            z.writestr(member, data)
        if link:
            info = zipfile.ZipInfo(link)
            info.external_attr = 0o120777 << 16
            z.writestr(info, "/etc/passwd")
    return path


# --- Lua text --------------------------------------------------------------------------------------------------

def test_lua_literals_and_arithmetic():
    t = luadata.find_table("""
        --[[ a block comment with mapinfo = { ]]
        local mapinfo = { name = "Test \\"A\\"", maxMetal = 0.5, flag = true, long = [==[two ]] lines]==],
          spots = { { x = 5120 - 240, z = (10 + 2) * 3 }, { x = -4, z = 9 / 2 }, },
          computed = math.floor(3), other = SIZE - 1, zero = 1 / 0, text = "a" .. "b", after = 7 }
        return mapinfo""", "mapinfo")
    assert t["name"] == 'Test "A"' and t["maxMetal"] == 0.5 and t["flag"] is True and t["long"] == "two ]] lines"
    assert (t["spots"][1], t["spots"][2]) == ({"x": 4880, "z": 36}, {"x": -4, "z": 4.5})
    assert all(t[k] is luadata.UNKNOWN for k in ("computed", "other", "zero", "text"))
    assert t["after"] == 7  # skipping a computed value keeps the following entries


def test_lua_is_never_run_and_code_is_rejected():
    marker = os.path.join(tempfile.gettempdir(), "zk_maps_lua_marker_%d" % os.getpid())
    for text in ('os.execute("touch %s") return {}' % marker, "local a = f() return a", "if x then end return {}",
                 "function f() end return {}", "return { } .. os", "return f()"):
        assert raises(luadata.NotLiteral, luadata.evaluate, text), text
    assert not os.path.exists(marker)
    assert luadata.evaluate("local half = 100; local t = { a = half * 2 }\nreturn t")["a"] == 200
    assert raises(luadata.NotLiteral, luadata.evaluate, "return " + "{" * 60 + "}" * 60)
    assert raises(luadata.NotLiteral, luadata.evaluate, "return " + "(" * 60 + "1" + ")" * 60)
    assert raises(ValueError, luadata.tokenize, " " * (luadata.MAX_TEXT + 1))


# --- archives --------------------------------------------------------------------------------------------------

def test_zip_reading_and_unsafe_entries():
    with tempfile.TemporaryDirectory() as d:
        ok = archive.Archive(zip_file(d, "ok.sdz", {"Maps/A.smf": b"abc", "mapinfo.lua": b"x"}))
        assert ok.find("maps/a.SMF") == "Maps/A.smf" and ok.read("maps/a.smf") == b"abc"
        assert raises(archive.ArchiveError, ok.read, "maps/a.smf", 2)  # larger than the caller allows
        for i, bad in enumerate(("../evil", "a/../../evil", "/abs", "c:/x", "a\\b", "a\nb")):
            path = zip_file(d, "bad%d.sdz" % i, {bad: b"x"})
            assert raises(archive.ArchiveError, archive.Archive, path), bad
        assert raises(archive.ArchiveError, archive.Archive, zip_file(d, "ln.sdz", {"a": b"x"}, link="maps/l"))
        assert raises(archive.ArchiveError, archive.Archive, zip_file(d, "two.sdz", {"A": b"1", "a": b"2"}))
        with open(os.path.join(d, "junk.sdz"), "wb") as f:
            f.write(b"not a zip")
        assert raises(archive.ArchiveError, archive.Archive, os.path.join(d, "junk.sdz"))
        old, archive.MAX_TOTAL = archive.MAX_TOTAL, 5
        try:
            assert raises(archive.ArchiveError, archive.Archive, zip_file(d, "big.sdz", {"a": b"123", "b": b"456"}))
        finally:
            archive.MAX_TOTAL = old
        assert sorted(os.listdir(d)) == sorted(n for n in os.listdir(d) if n.endswith(".sdz"))  # nothing unpacked


def fake_7z(folder, listing, content=b"", code=0):
    """A stand-in for 7-Zip: prints the listing for `l`, the content for `e`."""
    path = os.path.join(folder, "7z-%s" % hashlib.sha256(listing.encode() + content).hexdigest()[:12])
    with open(path, "w") as f:
        f.write("#!%s\nimport sys\nsys.stdout.buffer.write(%r if sys.argv[1] == 'l' else %r)\nsys.exit(%d)\n"
                % (sys.executable, listing.encode(), content, code))
    os.chmod(path, 0o700)
    return path


def entry(path, size=3, attributes="A -rw-r--r--", extra=""):
    return "Path = %s\nSize = %s\nAttributes = %s\n%s\n" % (path, size, attributes, extra)


def test_7z_listing_is_checked():
    with tempfile.TemporaryDirectory() as d:
        sd7 = os.path.join(d, "m.sd7")
        open(sd7, "wb").close()
        listing = entry("maps", 0, "D drwxr-xr-x") + "\n" + entry("maps/a.smf")
        a = archive.Archive(sd7, fake_7z(d, listing, b"abc"))
        assert a.names() == ["maps/a.smf"] and a.read("maps/a.smf") == b"abc"
        for content in (b"ab", b"abcd"):  # shorter or longer than listed
            assert raises(archive.ArchiveError, archive.Archive(sd7, fake_7z(d, listing, content)).read, "maps/a.smf")
        for bad in (entry("../x"), entry("/x"), entry("l", attributes="A lrwxrwxrwx"),
                    entry("h", extra="Hard Link = a\n"), entry("s", extra="Symbolic Link = /etc\n"),
                    entry("p", attributes="A prw-r--r--"), entry("n", size=""), "Size = 3\n",
                    entry("a") + "\n" + entry("A"), entry("x", archive.MAX_TOTAL + 1),
                    "Path = a\nPath = b\nSize = 1\n"):
            assert raises(archive.ArchiveError, archive.Archive, sd7, fake_7z(d, bad)), bad
        assert raises(archive.ArchiveError, archive.Archive, sd7, fake_7z(d, listing, code=2))
        assert raises(archive.ArchiveError, archive.Archive, sd7, None)


# --- metal spots -----------------------------------------------------------------------------------------------

def metal_map(width, height, blobs):
    """Metal map with 2x2 pixel blobs at the given pixel corners."""
    px = bytearray(width * height)
    for x, y in blobs:
        for j in (y, y + 1):
            for i in (x, x + 1):
                px[j * width + i] = 100
    return width, height, bytes(px)


BLOBS = [(2, 2), (20, 2), (40, 2), (2, 30), (20, 30), (40, 30)]
# Centre of a 2x2 blob starting at pixel (x, y), 16 elmos per pixel.
CENTRES = sorted([[(x + 1) * 16.0, (y + 1) * 16.0] for x, y in BLOBS], key=lambda s: (s[1], s[0]))
SIZE = (64 * 16, 48 * 16)


def test_metal_map_clusters():
    r = metal.resolve(SIZE, metal_map(64, 48, BLOBS), 2.0, 90.0)
    assert r["source"] == "metal map" and [s[:2] for s in r["spots"]] == CENTRES
    # 4 pixels of 100, times maxMetal 2.0, times 0.001.
    assert all(s[2] == 0.8 for s in r["spots"])
    few = metal.resolve(SIZE, metal_map(64, 48, BLOBS[:5]), 2.0, 90.0)
    assert few["source"] == "none" and few["spots"] == [] and "5 clusters" in few["notes"][0]
    flat = metal.resolve(SIZE, (64, 48, bytes([5]) * (64 * 48)), 2.0, 90.0)  # metal everywhere: no spots
    assert flat["source"] == "none" and "100% of the metal" in flat["notes"][0]


def layout(spots, extra=""):
    return "return { %s spots = { %s } }" % (extra, ", ".join(spots))


def test_metal_precedence_and_spot_files():
    mm = metal_map(64, 48, BLOBS)
    game = layout(["{x = 100, z = 120, metal = 1.5}"])
    own = layout(["{x = 300 - 100, z = 40, metal = 2}", "{x = 5000, z = 1}"])
    r = metal.resolve(SIZE, mm, 2.0, 90.0, game, own, "mapconfig/x.lua")
    assert r["source"] == "game config" and r["spots"] == [[100.0, 120.0, 1.5]]
    r = metal.resolve(SIZE, mm, 2.0, 90.0, None, own, "mapconfig/x.lua")
    assert r["source"] == "map file mapconfig/x.lua" and r["spots"] == [[200.0, 40.0, 2.0]]
    assert any("outside the map" in n for n in r["notes"])
    r = metal.resolve(SIZE, mm, 2.0, 90.0, layout(["{x = 1, z = 1}"], "metalValueOverride = 3,"), own, "m")
    assert r["spots"] == [[1.0, 1.0, 3.0]]
    # One computed entry rejects the whole list (a part of it would look complete) and the next source counts.
    partial = layout(["{x = 100, z = 100}", "{x = Game.mapSizeX - 5, z = 100}"])
    r = metal.resolve(SIZE, mm, 2.0, 90.0, None, partial, "m")
    assert r["source"] == "metal map" and len(r["spots"]) == 6 and "not usable" in r["notes"][0]
    for code in ("local s = {} for i = 1, 3 do end return s", layout([]), "return { spots = makeSpots() }"):
        assert raises(luadata.NotLiteral, metal.parse_layout, code), code
    assert metal.parse_layout("return { metalValueOverride = 2 }") == (None, 2.0)


def test_metal_map_pointer_is_checked():
    data = bytearray(100)
    struct.pack_into("<i", data, 68, 98)
    assert raises(ValueError, metal.read_metal_map, bytes(data), 8, 4)  # 8 bytes needed, 2 left
    struct.pack_into("<i", data, 68, 92)
    assert metal.read_metal_map(bytes(data), 8, 4) == (4, 2, bytes(8))


# --- settings and credits --------------------------------------------------------------------------------------

MAPINFO = """local mapinfo = {
  name = "Tiny", version = "v2", author = "Painter <painter@example.org>", maxMetal = 1.5,
  extractorRadius = 80, voidWater = false,
  smf = { minheight = -10, maxheight = 90, smtFileName0 = "x.smt" },
  lighting = { sunDir = { 1, 2, 3 }, groundAmbientColor = someFunction() },
  teams = { [0] = { startPos = { x = 8, z = 16 } } },
}
return mapinfo"""


def test_settings_from_mapinfo_and_smd():
    with tempfile.TemporaryDirectory() as d:
        a = archive.Archive(zip_file(d, "a.sdz", {"mapinfo.lua": MAPINFO, "maps/old.smd": "MaxMetal=9;",
                                                  "mapconfig/mapinfo/extra.lua": "x"}))
        s = mapdata.settings(a)
        assert (s["source"], s["min"], s["max"], s["max_metal"], s["extractor_radius"]) \
            == ("mapinfo.lua", -10.0, 90.0, 1.5, 80.0)  # mapinfo.lua wins over .smd
        assert s["smt"] == ["x.smt"] and s["light"]["SunDir"] == [1.0, 2.0, 3.0] and s["name"] == "Tiny v2"
        assert "GroundAmbientColor" not in s["light"] and s["light"]["StartPositions"] == [[8.0, 16.0]]
        assert any("lighting.groundambientcolor" in n for n in s["notes"])
        assert any("mapconfig/mapinfo/" in n for n in s["notes"])
        assert s["author"] == "Painter <[mail removed]>"
        smd = archive.Archive(zip_file(d, "b.sdz", {"maps/old.smd": "// MaxMetal=7;\nMaxMetal=2.5;\nVoidWater=1;"}))
        s = mapdata.settings(smd)
        assert (s["source"], s["smf"], s["max_metal"], s["void_water"]) == ("maps/old.smd", "maps/old.smf", 2.5, True)
        for members in ({"readme.txt": "x"}, {"mapinfo.lua": "return build()"},
                        {"maps/a.smd": "", "maps/b.smd": ""}):
            assert raises(ValueError, mapdata.settings, archive.Archive(zip_file(d, "c.sdz", members))), members


def test_credits_state_a_license_only_when_declared():
    with tempfile.TemporaryDirectory() as d:
        def credits(members, site=""):
            a = archive.Archive(zip_file(d, "c.sdz", members))
            return mapdata.credits(a, mapdata.settings(a), site)

        c = credits({"mapinfo.lua": "return { }", "readme.txt": "Textures CC-BY by someone@example.org"}, "SiteName")
        assert (c["author"], c["license"], c["license_source"]) == ("SiteName", "unresolved", "")
        assert c["license_hints"] == ["readme.txt: Textures CC-BY by [mail removed]"]
        c = credits({"mapinfo.lua": 'return { author = "A", license = "GPL v2" }'}, "B")
        assert (c["author"], c["license"], c["license_source"]) == ("A", "GPL v2", "mapinfo.lua: license field")
        assert c["author_sources"] == {"zero-k.info map list": "B", "mapinfo.lua": "A"}
        c = credits({"mapinfo.lua": "return { }", "LICENSE.txt": "\nPublic domain\nmore",
                     "libs/x/license": "of a library"})
        assert (c["author"], c["license"], c["license_source"]) \
            == ("unresolved", "see file: Public domain", "LICENSE.txt")
        c = credits({"mapinfo.lua": "return { }", "libs/x/LICENSE": "MIT License"})  # a bundled library only
        assert (c["license"], c["license_source"]) == ("unresolved", "")
        assert c["license_hints"] == ["libs/x/LICENSE: license file of a folder, not of the map"]


def test_smf_features_and_tile_file_names():
    data = bytearray(76) + struct.pack("<ii", 2, 3) + b"rock\0tree\0"
    for kind in (0, 1, 1):
        data += struct.pack("<i5f", kind, 0, 0, 0, 0, 0)
    struct.pack_into("<i", data, 72, 76)
    assert mapdata.features(bytes(data)) == {"rock": 1, "tree": 2}
    assert raises(ValueError, mapdata.features, bytes(data[:-1]))
    with tempfile.TemporaryDirectory() as d:
        a = archive.Archive(zip_file(d, "a.sdz", {"maps/a.smf": "", "maps/Tiles.smt": ""}))
        assert mapdata.smf_path(a, None) == "maps/a.smf"
        assert mapdata.smt_paths(a, "maps/a.smf", ["wrong.smt"], ["tiles.smt"]) == ["maps/Tiles.smt"]
        assert raises(ValueError, mapdata.smt_paths, a, "maps/a.smf", ["wrong.smt"], [])


def test_smt_with_empty_tile_count():
    blob = b"spring tilefile\0" + struct.pack("<4i", 1, 0, 32, 1) + bytes(2 * 680)
    assert smf.parse_smt(blob)["tiles"] == 2
    assert raises(ValueError, smf.parse_smt, blob[:-1])


def test_ground_made_at_game_start_is_named():
    with tempfile.TemporaryDirectory() as d:
        a = archive.Archive(zip_file(d, "a.sdz", {
            "LuaRules/Gadgets/gen.lua": "Spring.SetHeightMapFunc(f)", "luagaia/gadgets/paint.lua":
            "Spring.SetMapSquareTexture(0, 0, t)", "luarules/gadgets/other.lua": "Spring.GetHeightMap()",
            "luaui/widgets/w.lua": "Spring.SetHeightMap(1)"}))
        assert mapdata.runtime_changes(a) == [("heights", "LuaRules/Gadgets/gen.lua"),
                                              ("texture", "luagaia/gadgets/paint.lua")]
        assert mapdata.runtime_changes(archive.Archive(zip_file(d, "b.sdz", {"maps/a.smf": "x"}))) == []


# --- downloads -------------------------------------------------------------------------------------------------

class Reply(io.BytesIO):
    def __init__(self, data, length=None):
        super().__init__(data)
        self.headers = {"Content-Length": str(len(data) if length is None else length)}


class FakeWeb:
    """Answers the URLs of fetch.Site from a table; remembers what was asked."""
    def __init__(self, pages):
        self.pages, self.asked = pages, []

    def __call__(self, url, timeout=None):
        self.asked.append(url)
        if url not in self.pages:
            raise urllib.error.URLError("not found")
        value = self.pages[url]
        return Reply(*value) if isinstance(value, tuple) else Reply(value)


def test_only_map_archives_of_known_sources():
    good = "http://zero-k.info/content/maps/My%20Map%20v1.sd7"
    assert fetch.allowed_archive(good) == "https://zero-k.info/content/maps/My%20Map%20v1.sd7"
    for bad in ("https://example.org/content/maps/a.sd7", "https://zero-k.info.example.org/content/maps/a.sd7",
                "https://user@zero-k.info/content/maps/a.sd7", "https://zero-k.info/other/a.sd7",
                "https://zero-k.info/content/maps/../a.sd7", "https://zero-k.info/content/maps/%2e%2e%2fa.sd7",
                "https://zero-k.info/content/maps/a/b.sd7", "https://zero-k.info/content/maps/.a.sd7",
                "https://zero-k.info/content/maps/a.exe", "https://zero-k.info/content/maps/a.sd7?x=1",
                "ftp://zero-k.info/content/maps/a.sd7", "file:///etc/passwd"):
        assert fetch.allowed_archive(bad) is None, bad
    handler = fetch._Redirects()
    for target in ("https://example.org/a.sd7", "http://zero-k.info/content/maps/a.sd7"):
        assert raises(fetch.FetchError, handler.redirect_request, None, None, 302, "", {}, target), target


def test_map_list_and_links():
    page = lambda *n: json.dumps([{"InternalName": x, "AuthorName": "a"} for x in n]).encode()
    web = FakeWeb({fetch.LIST_URL % 0: page("A", "B"), fetch.LIST_URL % 2: page("B", "C"),
                   fetch.LIST_URL % 3: page()})
    assert [m["name"] for m in fetch.Site(web, 0).map_list()] == ["A", "B", "C"]
    for bad in (b"{}", b'[{"InternalName": 5}]', b'[{"InternalName": "a\\u0001"}]'):
        assert raises(fetch.FetchError, fetch.Site(FakeWeb({fetch.LIST_URL % 0: bad}), 0).map_list), bad
    detail = fetch.DETAIL_URL % "A%20B"
    html = (b'<a href="https://springfiles.springrts.com/files/maps/a.sd7">m</a>'
            b"<a href='https://evil.example/content/maps/a.sd7'>x</a>"
            b'<a href="https://zero-k.info/content/maps/a.sd7">z</a>')
    assert fetch.Site(FakeWeb({detail: html}), 0).archive_links("A B") == [
        "https://zero-k.info/content/maps/a.sd7", "https://springfiles.springrts.com/files/maps/a.sd7"]
    assert raises(fetch.FetchError, fetch.Site(FakeWeb({detail: b"nothing"}), 0).archive_links, "A B")
    assert raises(fetch.FetchError, fetch.Site(FakeWeb({detail: b"x" * (fetch.MAX_PAGE + 1)}), 0).page, detail)


def test_download_size_limits_reserve_and_reuse():
    url = "https://zero-k.info/content/maps/a.sd7"
    with tempfile.TemporaryDirectory() as d:
        site = lambda value: fetch.Site(FakeWeb({url: value}), 0)
        for value in ((b"abc", 4), (b"abc", fetch.MAX_ARCHIVE + 1), b""):
            assert raises(fetch.FetchError, site(value).download, url, d, 0), value
        assert raises(fetch.DiskFull, site(b"abc").download, url, d, 10 ** 18)
        old, fetch.MAX_ARCHIVE = fetch.MAX_ARCHIVE, 2
        try:
            reply = Reply(b"abc")
            reply.headers = {}  # no length announced: the limit still holds while reading
            assert raises(fetch.FetchError, fetch.Site(lambda u, timeout=None: reply, 0).download, url, d, 0)
        finally:
            fetch.MAX_ARCHIVE = old
        assert os.listdir(d) == []  # no partial files
        got = site(b"abc").download(url, d, 0)
        assert got == {"file": "a.sd7", "url": url, "size": 3, "sha256": hashlib.sha256(b"abc").hexdigest()}
        offline = fetch.Site(FakeWeb({}), 0)
        assert fetch.obtain(offline, "A", d, got, 0, offline=True) == got and offline.open_url.asked == []
        with open(os.path.join(d, "a.sd7"), "wb") as f:
            f.write(b"abd")  # same size, changed content
        assert raises(fetch.FetchError, fetch.obtain, offline, "A", d, got, 0, True)
        web = FakeWeb({fetch.DETAIL_URL % "A": b'<a href="%s">' % url.encode(), url: b"abc"})
        assert fetch.obtain(fetch.Site(web, 0), "A", d, got, 0) == got and web.asked[-1] == url
        del web.asked[:]
        fetch.obtain(fetch.Site(web, 0), "A", d, got, 0)
        assert web.asked == [fetch.DETAIL_URL % "A"]  # intact file is not loaded again


# --- the one command -------------------------------------------------------------------------------------------

def map_archive():
    """A complete synthetic map as .sdz bytes: 8x4 squares, one metal spot file, water, no textures of anyone."""
    mapx, mapy = 8, 4
    heights = struct.pack("<%dH" % 45, *range(0, 45 * 1000, 1000))
    head = b"spring map file\0" + struct.pack("<7i2f7i", 1, 0, mapx, mapy, 8, 8, 32, 0.0, 100.0, 0, 0, 0, 0, 0, 0, 0)
    tiles = struct.pack("<ii", 1, 1) + struct.pack("<i", 1) + b"t.smt\0" + struct.pack("<2i", 0, 0)
    data = bytearray(head + heights + tiles + bytes(8))
    struct.pack_into("<i", data, 16 + 9 * 4, len(head))
    struct.pack_into("<i", data, 16 + 11 * 4, len(head) + len(heights))
    struct.pack_into("<i", data, 68, len(data) - 8)
    tile = struct.pack("<HHI", 0x07E0, 0x07E0, 0) * 85
    blob = io.BytesIO()
    with zipfile.ZipFile(blob, "w") as z:
        z.writestr("mapinfo.lua", 'return { smf = { minheight = -20, maxheight = 80 } }')
        z.writestr("maps/t.smf", bytes(data))
        z.writestr("maps/t.smt", b"spring tilefile\0" + struct.pack("<4i", 1, 1, 32, 1) + tile)
        z.writestr("mapconfig/map_metal_layout.lua", layout(["{x = 10, z = 20, metal = 2}"]))
    return blob.getvalue()


def website(good=True):
    url = "https://zero-k.info/content/maps/%s.sdz"
    pages = {fetch.LIST_URL % 0: json.dumps([
        {"InternalName": "Good Map", "AuthorName": "Painter painter@example.org"},
        {"InternalName": "Broken Map", "AuthorName": ""}]).encode(), fetch.LIST_URL % 2: b"[]"}
    for name, file, content in (("Good%20Map", "good", map_archive()),
                                ("Broken%20Map", "broken", map_archive() if good else b"damaged")):
        pages[fetch.DETAIL_URL % name] = b'<a href="%s">' % (url % file).encode()
        pages[url % file] = content
    return FakeWeb(pages)


def test_whole_run_resume_failure_and_reserve():
    with tempfile.TemporaryDirectory() as d:
        said = []
        args = lambda *extra: maps.arguments(["--dir", d, "--reserve-gb", "0"] + list(extra))
        assert maps.run(args("--dry-run"), fetch.Site(website(), 0), said.append) == 0 and os.listdir(d) == []
        assert maps.run(args(), fetch.Site(website(good=False), 0), said.append) == 1
        report = json.load(open(os.path.join(d, "report.json")))
        assert (report["listed"], report["ok"], report["failed"], report["open"]) == (2, 1, 1, 0)
        assert report["maps"]["Broken Map"]["status"] == "error"
        assert "broken zip archive" in report["maps"]["Broken Map"]["reason"]
        good = report["maps"]["Good Map"]
        assert (good["metal_source"], good["metal_spots"], good["license"]) \
            == ("map file mapconfig/map_metal_layout.lua", 1, "unresolved")
        assert good["heights"][0] == -20.0 and any(m.startswith("water not drawn") for m in good["missing"])
        out = os.path.join(d, "assets")
        manifest = json.load(open(os.path.join(out, "manifest.json")))
        assert list(manifest["maps"]) == ["Good Map"]
        entry_ = manifest["maps"]["Good Map"]
        assert entry_["spots"] == [[10.0, 20.0, maps.DRAW_RADIUS]] and entry_["size"] == [64, 32]
        rows = list(csv.DictReader(open(os.path.join(out, "HERKUNFT.csv"), newline="")))
        found = sorted(os.path.relpath(os.path.join(f, n), out) for f, _, ns in os.walk(out) for n in ns)
        assert sorted(r["pfad"] for r in rows) == [p for p in found if p != "HERKUNFT.csv"]  # every file listed
        for r in rows:
            with open(os.path.join(out, r["pfad"]), "rb") as f:
                assert hashlib.sha256(f.read()).hexdigest() == r["sha256"], r["pfad"]
        for name in ("list.json", "report.json", "assets/manifest.json", "assets/HERKUNFT.csv"):
            assert "painter@example.org" not in open(os.path.join(d, name)).read(), name

        # Next run: the finished map is kept, only the open one is converted.
        del said[:]
        web = website()
        assert maps.run(args(), fetch.Site(web, 0), said.append) == 0
        assert said[0] == "keep  Good Map" and said[1].startswith("ok    Broken Map")
        assert "https://zero-k.info/content/maps/good.sdz" not in web.asked
        assert "https://zero-k.info/content/maps/broken.sdz" in web.asked  # unreadable archives are loaded again
        # A damaged asset is noticed and rebuilt, offline.
        damaged = os.path.join(out, entry_["dir"], "heights.u16")
        with open(damaged, "ab") as f:
            f.write(b"x")
        del said[:]
        assert maps.run(args("--offline"), fetch.Site(FakeWeb({}), 0), said.append) == 0
        assert said[0].startswith("ok    Good Map") and said[1] == "keep  Broken Map"
        assert os.path.getsize(damaged) == 90
        assert raises(SystemExit, maps.run, args("--only", "Nope"), fetch.Site(website(), 0), said.append)
    with tempfile.TemporaryDirectory() as d:
        full = maps.arguments(["--dir", d, "--reserve-gb", "1000000000"])
        assert maps.run(full, fetch.Site(website(), 0), lambda s: None) == 3
        assert os.listdir(os.path.join(d, "archives")) == []


def test_folder_names_are_unique_and_plain():
    keys = maps.keys_for(["A b", "a_b", "../..", "x" * 200])
    assert len(set(keys.values())) == 4
    assert all(re.fullmatch(r"[a-z0-9_]+", k) and len(k) <= 70 for k in keys.values()), keys


def test_client_holds_the_spots_of_a_map():
    gd = open(os.path.join(ROOT, "client", "view", "terrain.gd")).read()
    shader = open(os.path.join(ROOT, "client", "view", "terrain.gdshader")).read()
    count = int(re.search(r"const MAX_SPOTS := (\d+)", gd).group(1))
    assert count == int(re.search(r"uniform vec4 spots\[(\d+)\]", shader).group(1)) and count >= 82


# --- load check ------------------------------------------------------------------------------------------------

def test_load_check_judgement():
    log = "hello\nGelaende: M 65x33\n"
    info = {"terrain": True, "map": "M", "map_size": [512, 256]}
    judge = lambda log=log, info=info, spread=30.0: map_load_check.judge("M", [512, 256], (65, 33), log, info, spread)
    assert judge() == []
    assert judge(log="Gelaende: M 65x65\n") and judge(log="")
    for mark in ("SCRIPT ERROR: x", "SHADER ERROR: x", "WARNING: Assets: heights missing"):
        assert judge(log=log + mark), mark
    assert judge(log=log + "Assets: /x (0 Modelle, 1 Karten)\n") == []  # the normal info line
    assert judge(info=None) and judge(info=dict(info, terrain=False)) and judge(info=dict(info, map="N"))
    assert judge(info=dict(info, map_size=[512, 512])) and judge(spread=1.0) and judge(spread=None)


def test_load_check_picture_reading():
    flat = [bytes((90, 90, 90, 255)) * 32 for _ in range(32)]
    board = [b"".join(bytes((255 if (x // 4 + y // 4) % 2 else 0,)) * 3 + b"\xff" for x in range(32))
             for y in range(32)]
    with tempfile.TemporaryDirectory() as d:
        path = os.path.join(d, "p.png")
        for rows, low, high in ((flat, 0.0, 0.01), (board, 100.0, 128.0)):
            with open(path, "wb") as f:
                f.write(images.png(32, 32, rows, 3))
            assert low <= map_load_check.spread(path) <= high
        # All five PNG line filters, encoded here from known pixels.
        raw = [bytes((x * 37 + y * 11 + c * 90) % 256 for x in range(6) for c in range(3)) for y in range(5)]
        body, prev = b"", bytes(18)
        for mode, line in enumerate(raw):
            out = bytearray()
            for i, v in enumerate(line):
                a, b, c = (line[i - 3] if i >= 3 else 0), prev[i], (prev[i - 3] if i >= 3 else 0)
                paeth = min((a, b, c), key=lambda q: abs(a + b - c - q))
                out.append((v - (0, a, b, (a + b) // 2, paeth)[mode]) & 255)
            body += bytes((mode,)) + out
            prev = line
        chunk = lambda t, b: struct.pack(">I", len(b)) + t + b + struct.pack(">I", zlib.crc32(t + b))
        with open(path, "wb") as f:
            f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", 6, 5, 8, 2, 0, 0, 0))
                    + chunk(b"IDAT", zlib.compress(body)) + chunk(b"IEND", b""))
        assert [bytes(r) for r in map_load_check.png_pixels(path)[3]] == raw


if __name__ == "__main__":
    for n, f in list(globals().items()):
        if n.startswith("test_") and f() is not False: print("ok", n)
