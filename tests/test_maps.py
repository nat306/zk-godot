#!/usr/bin/env python3
"""Tests for the matchmaker map pipeline (tools/zk_assets/maps.py) with self-generated data: no network, no
7-Zip, no Zero-K files. Also covers the judging part of tests/map_load_check.py.

    python3 -I tests/test_maps.py
"""
import contextlib, csv, hashlib, io, json, os, re, signal, struct, subprocess, sys, tempfile, time, urllib.error
import zipfile, zlib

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

def map_archive(mapinfo='return { smf = { minheight = -20, maxheight = 80 } }', spots="{x = 10, z = 20, metal = 2}",
                metal_pixels=None, settings="mapinfo.lua", extra=None, squares=(8, 4)):
    """A complete synthetic map as .sdz bytes: 8x4 SMF squares (or `squares`), one metal spot file, water, no textures of anyone."""
    mapx, mapy = squares
    points = (mapx + 1) * (mapy + 1)
    heights = struct.pack("<%dH" % points, *(i * 1000 % 45000 for i in range(points)))
    metal_pixels = metal_pixels or bytes(mapx // 2 * (mapy // 2))
    head = b"spring map file\0" + struct.pack("<7i2f7i", 1, 0, mapx, mapy, 8, 8, 32, 0.0, 100.0, 0, 0, 0, 0, 0, 0, 0)
    index = bytes(4 * (mapx // 4) * (mapy // 4))  # every place shows tile 0
    tiles = struct.pack("<ii", 1, 1) + struct.pack("<i", 1) + b"t.smt\0" + index
    data = bytearray(head + heights + tiles + metal_pixels)
    struct.pack_into("<i", data, 16 + 9 * 4, len(head))
    struct.pack_into("<i", data, 16 + 11 * 4, len(head) + len(heights))
    struct.pack_into("<i", data, 68, len(data) - len(metal_pixels))
    tile = struct.pack("<HHI", 0x07E0, 0x07E0, 0) * 85
    blob = io.BytesIO()
    with zipfile.ZipFile(blob, "w") as z:
        z.writestr(settings, mapinfo)
        z.writestr("maps/t.smf", bytes(data))
        z.writestr("maps/t.smt", b"spring tilefile\0" + struct.pack("<4i", 1, 1, 32, 1) + tile)
        z.writestr("mapconfig/map_metal_layout.lua", layout([spots]))
        for member, content in (extra or {}).items():
            z.writestr(member, content)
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
    # A folder that exists stays with its map, also when a new name with the same slug sorts first.
    later = maps.keys_for(["A b", "a_b"], {"a_b": "a_b"})
    assert later["a_b"] == "a_b" and later["A b"] != "a_b"


def test_client_holds_the_spots_of_a_map():
    gd = open(os.path.join(ROOT, "client", "view", "terrain.gd")).read()
    shader = open(os.path.join(ROOT, "client", "view", "terrain.gdshader")).read()
    count = int(re.search(r"const MAX_SPOTS := (\d+)", gd).group(1))
    assert count == int(re.search(r"uniform vec4 spots\[(\d+)\]", shader).group(1)) and count >= 82


# --- bad data from archives (review rv57) -----------------------------------------------------------------------

class TooSlow(BaseException):
    pass


@contextlib.contextmanager
def within(seconds):
    """Fails the test if the block takes longer, also when it would never end."""
    def expired(*_):
        raise TooSlow("took longer than %g s" % seconds)
    before = signal.signal(signal.SIGALRM, expired) if hasattr(signal, "SIGALRM") else None
    if before is not None:
        signal.setitimer(signal.ITIMER_REAL, seconds)
    start = time.monotonic()
    try:
        yield
    finally:
        if before is not None:
            signal.setitimer(signal.ITIMER_REAL, 0)
            signal.signal(signal.SIGALRM, before)
    assert time.monotonic() - start < seconds, "took longer than %g s" % seconds


def strict_json(path):
    def reject(word):
        raise AssertionError("%s in %s" % (word, path))
    with open(path, "rb") as f:
        return json.loads(f.read().decode(), parse_constant=reject)


def site_of(archives):
    """A fake site offering {map name: .sdz bytes}."""
    url = "https://zero-k.info/content/maps/m%d.sdz"
    pages = {fetch.LIST_URL % 0: json.dumps([{"InternalName": n, "AuthorName": ""} for n in archives]).encode(),
             fetch.LIST_URL % len(archives): b"[]"}
    for i, (name, content) in enumerate(archives.items()):
        pages[fetch.DETAIL_URL % name.replace(" ", "%20")] = b'<a href="%s">' % (url % i).encode()
        pages[url % i] = content
    return fetch.Site(FakeWeb(pages), 0)


def run_maps(folder, archives, *extra):
    said = []
    code = maps.run(maps.arguments(["--dir", folder, "--reserve-gb", "0"] + list(extra)), site_of(archives), said.append)
    report = strict_json(os.path.join(folder, "report.json"))
    manifest = os.path.join(folder, "assets", "manifest.json")
    if not os.path.exists(manifest):  # no map converted
        return code, report["maps"], {}, said
    assert os.path.getsize(manifest) <= maps.MAX_MANIFEST
    return code, report["maps"], strict_json(manifest)["maps"], said


def test_one_bad_map_does_not_spoil_the_others():
    smf_range = "smf = { minheight = -20, maxheight = 80 }"
    starts = ",".join("[%d]={startPos={x=%d,z=1}}" % (i, i % 64) for i in range(30000))
    many = "return { %s, teams = { %s } }" % (smf_range, starts)
    assert 800000 < len(many) < mapdata.MAX_SETTINGS
    smd = ("MinHeight=-20; MaxHeight=80; SunDir=1e999 0 0; GroundAmbientColor=1 1 1;\n"
           "[TEAM0] { StartPosX=%s; StartPosZ=5; } [TEAM1] { StartPosX=7; StartPosZ=8; }" % ("9" * 400))
    archives = {
        "Good Map": map_archive(),
        "Huge Metal": map_archive("return { maxMetal = 1e308, %s }" % smf_range, "{x = 10, z = 20}", b"\xff" * 8),
        "Rich Metal": map_archive("return { maxMetal = 1000000, %s }" % smf_range, "{x = 16, z = 16}", b"\xff" * 8),
        "High Ground": map_archive("return { smf = { minheight = -1e308, maxheight = 1e308 } }"),
        "Many Starts": map_archive(many),
        "Old Settings": map_archive(smd, settings="maps/t.smd"),
        "Last Map": map_archive()}
    with tempfile.TemporaryDirectory() as d, within(60):
        code, report, manifest, _ = run_maps(d, archives)
        bad = {"Huge Metal": "out of range", "Rich Metal": "metal value", "High Ground": "heights"}
        assert code == 1 and sorted(manifest) == sorted(set(archives) - set(bad)), sorted(manifest)
        for name, words in bad.items():
            assert report[name]["status"] == "error" and words in report[name]["reason"], report[name]
        assert len(manifest["Many Starts"]["light"]["StartPositions"]) == smf.MAX_STARTS == 256
        light = manifest["Old Settings"]["light"]
        assert "SunDir" not in light and light["GroundAmbientColor"] == [1.0, 1.0, 1.0]
        assert light["StartPositions"] == [[7.0, 8.0]]
        with open(os.path.join(d, "assets", manifest["Good Map"]["dir"], "color.dds"), "rb") as f:
            assert len(f.read()) == maps.dds_size(64, 32)


def test_values_at_their_limits():
    assert smf.parse_smd("SunDir=1000000000000;")["SunDir"] == [smf.MAX_VALUE]
    assert smf.parse_smd("SunDir=0 1 2 1e+9;".replace("+", ""))["SunDir"] == [0.0, 1.0, 2.0, 1e9]  # as in real maps
    for text in ("SunDir=1000000000001;", "SunDir=-1e999;", "SunDir=1-2;", "SunDir=1 2 3 4 5;", "SunDir=;"):
        assert "SunDir" not in smf.parse_smd(text), text
    assert smf.parse_smd("SunDir =\n 1 2\t3 ;")["SunDir"] == [1.0, 2.0, 3.0]
    assert smf.parse_smd("StartPosX=1-2; StartPosZ=3;")["StartPositions"] == []
    assert len(smf.parse_smd("StartPosX=1; StartPosZ=2;" * 300)["StartPositions"]) == 256
    with within(5):
        assert "SunDir" not in smf.parse_smd("SunDir=" + " " * 400000 + "x")
    assert mapdata._numbers([0, 1, 2, 1e9]) == [0.0, 1.0, 2.0, 1e9]  # sunDir of FrostyCove
    assert mapdata._numbers([1e12]) == [1e12] and mapdata._numbers([1000000000001.0]) is None
    flat = (4, 2, bytes(8))
    resolve = lambda max_metal=1.0, radius=80.0, value="1": metal.resolve(
        (64, 32), flat, max_metal, radius, None, layout(["{x = 1, z = 1, metal = %s}" % value]), "m.lua")
    for good in (dict(max_metal=1e6), dict(radius=2000.0), dict(value="1000000")):
        assert resolve(**good)["spots"], good
    for bad in (dict(max_metal=1000001.0), dict(radius=2000.5), dict(radius=0.0), dict(radius=float("inf")),
                dict(max_metal=float("nan")), dict(value="1000001")):
        assert raises(ValueError, resolve, **bad), bad
    outside = layout(["{x = 1e300, z = 1}"] * 100 + ["{x = 1, z = 1, metal = 1}"])
    result = metal.resolve((64, 32), flat, 1.0, 80.0, None, outside, "m.lua")
    assert len(result["spots"]) == 1 and len(result["notes"]) == metal.MAX_NOTES + 1
    assert "100 spots outside" in result["notes"][-1] and all(len(n) < 200 for n in result["notes"])


def test_height_limit():
    with tempfile.TemporaryDirectory() as d:
        high = lambda value: map_archive("return { smf = { minheight = 0, maxheight = %d } }" % value)
        code, report, manifest, _ = run_maps(d, {"At": high(maps.MAX_HEIGHT), "Over": high(maps.MAX_HEIGHT + 1)})
        assert code == 1 and list(manifest) == ["At"] and "heights" in report["Over"]["reason"], report


def test_too_many_metal_areas():
    old, metal.MAX_CLUSTERS = metal.MAX_CLUSTERS, len(BLOBS)
    try:
        assert len(metal.clusters(metal_map(64, 48, BLOBS), 40)[0]) == len(BLOBS)
        metal.MAX_CLUSTERS -= 1
        assert raises(ValueError, metal.clusters, metal_map(64, 48, BLOBS), 40)
        result = metal.resolve(SIZE, metal_map(64, 48, BLOBS), 1.0, 40.0, None, None, None)
        assert result["source"] == "none" and "separate metal areas" in result["notes"][-1]
    finally:
        metal.MAX_CLUSTERS = old


def test_manifest_stays_readable_for_the_client():
    gd = open(os.path.join(ROOT, "client", "view", "external_assets.gd")).read()
    for name, value in (("MAX_MANIFEST", maps.MAX_MANIFEST), ("MAX_DDS", maps.MAX_DDS),
                        ("MAX_DDS_SIDE", maps.MAX_TEXTURE_SIDE), ("MAX_PNG_SIDE", maps.images.MAX_SIDE)):
        factors = re.search(r"const %s := ([0-9 *]+)" % name, gd).group(1).split("*")
        product = 1
        for f in factors:
            product *= int(f)
        assert product == value, name
    entry_ = lambda key, size=0, **extra: dict(dir="abgeleitet/terrain/%s/" % key, pad="x" * size, **extra)
    with tempfile.TemporaryDirectory() as d:
        assets = maps.Assets(d)
        out = maps.convert.Out(d, False)
        base = len(maps.encode(entry_("a")))
        assets.add("A", out, entry_("a", maps.MAX_ENTRY - base))
        kept = open(os.path.join(d, "manifest.json"), "rb").read()
        os.makedirs(os.path.join(d, "abgeleitet/terrain/a"))
        marker = os.path.join(d, "abgeleitet/terrain/a/marker")
        open(marker, "w").close()
        for bad in (entry_("a", maps.MAX_ENTRY - base + 1), entry_("a", light=float("inf")),
                    entry_("a", light=[float("nan")])):
            assert raises(ValueError, assets.add, "A", out, bad)
        assert os.path.exists(marker) and open(os.path.join(d, "manifest.json"), "rb").read() == kept
        # The whole file: filled up to the client's limit, the next map fails and nothing changes.
        for count in range(1, 100):
            try:
                assets.add("M%d" % count, out, entry_("m%d" % count, 60000))
            except ValueError as e:
                assert "client reads at most" in str(e)
                break
        size = os.path.getsize(os.path.join(d, "manifest.json"))
        assert maps.MAX_MANIFEST - 70000 < size <= maps.MAX_MANIFEST and "M%d" % count not in assets.manifest["maps"]
        room = maps.MAX_MANIFEST - len(maps.encode(dict(assets.manifest, maps=dict(assets.manifest["maps"],
                                                                                   Z=entry_("z")))))
        assert raises(ValueError, assets.add, "Z", out, entry_("z", room + 1))
        assets.add("Z", out, entry_("z", room))
        assert os.path.getsize(os.path.join(d, "manifest.json")) == maps.MAX_MANIFEST


def test_a_new_map_does_not_take_the_folder_of_an_older_one():
    with tempfile.TemporaryDirectory() as d:
        old = run_maps(d, {"a_b": map_archive()})[2]["a_b"]["dir"]
        manifest = run_maps(d, {"A b": map_archive(), "a_b": map_archive()})[2]  # "A b" sorts first
        assert manifest["a_b"]["dir"] == old != manifest["A b"]["dir"], manifest
        for entry_ in manifest.values():
            assert os.path.isfile(os.path.join(d, "assets", entry_["dir"], "color.dds"))


def test_unusable_entry_of_an_earlier_run_is_rebuilt():
    archives = {"Good Map": map_archive(), "Other Map": map_archive()}
    with tempfile.TemporaryDirectory() as d:
        assert run_maps(d, archives)[0] == 0
        path = os.path.join(d, "assets", "manifest.json")
        manifest = json.load(open(path))
        manifest["maps"]["Other Map"]["light"]["SunDir"] = [float("inf")]
        with open(path, "w") as f:
            json.dump(manifest, f)
        code, report, manifest, said = run_maps(d, archives, "--offline")
        assert code == 0 and sorted(manifest) == ["Good Map", "Other Map"], said
        assert said[0].startswith("drop  Other Map") and "keep  Good Map" in said
        assert any(line.startswith("ok    Other Map") for line in said)


def test_a_slow_map_fails_alone():
    real = maps.convert_map

    def slow(arc, name, *a):
        end = time.monotonic() + 10  # without a working time limit the map succeeds and the test fails
        while name == "Slow Map" and time.monotonic() < end:
            try:
                sum(range(1000))
            except Exception:  # the time limit must pass handlers like this one
                pass
        return real(arc, name, *a)

    maps.convert_map = slow
    try:
        with tempfile.TemporaryDirectory() as d, within(30):
            code, report, manifest, _ = run_maps(d, {"Slow Map": map_archive(), "Good Map": map_archive()},
                                                 "--map-seconds", "1")
            assert code == 1 and list(manifest) == ["Good Map"]
            assert "took longer than 1 s" in report["Slow Map"]["reason"], report["Slow Map"]
        assert signal.getitimer(signal.ITIMER_REAL)[0] <= 30 and maps.MAP_SECONDS > 0
    finally:
        maps.convert_map = real


def test_memory_of_the_command_is_capped():
    code = ("import sys; sys.path.insert(0, sys.argv[1]); import maps; maps.limit_memory(600 << 20)\n"
            "try:\n    bytearray(900 << 20)\nexcept MemoryError:\n    sys.exit(7)")
    done = subprocess.run([sys.executable, "-I", "-B", "-c", code, os.path.join(ROOT, "tools", "zk_assets")],
                          timeout=60)
    assert done.returncode == 7 or not sys.platform.startswith("linux"), done.returncode
    source = open(os.path.join(ROOT, "tools", "zk_assets", "maps.py")).read()
    assert "    limit_memory()\n    sys.exit(run(" in source


def test_a_map_too_large_for_the_client():
    # The limit is the colour texture of a 32x32 map (2048 SMF squares per side), all mip levels, to the byte.
    assert maps.MAX_DDS == maps.dds_size(16384, 16384) == 178957112 and maps.MAX_TEXTURE_SIDE == 32 * 64 * 8
    assert maps.dds_size(12288, 12288) <= maps.MAX_DDS < maps.dds_size(16416, 16384)
    # The files of a 32x32 map, pictures as if they did not compress (one filter byte per PNG row).
    png = lambda side, channels: (side * channels + 1) * side
    heights, normal, occlusion, preview = 2 * 2049 * 2049, png(2049, 3), png(2049, 1), png(2048, 3)
    assert maps.MAP_ESTIMATE > maps.MAX_DDS + heights + normal + occlusion + preview
    # Byte limit: exactly at it converts, one byte over fails.
    size, old = maps.dds_size(64, 32), maps.MAX_DDS
    try:
        for limit, expected in ((size, 0), (size - 1, 1)):
            maps.MAX_DDS = limit
            with tempfile.TemporaryDirectory() as d:
                code, report, manifest, _ = run_maps(d, {"Good Map": map_archive()})
                assert code == expected and list(manifest) == ["Good Map"][expected:], report
                assert not expected or "too large for the client" in report["Good Map"]["reason"]
    finally:
        maps.MAX_DDS = old
    # Side limit, each axis: 2048 squares convert, the next valid size fails although its bytes would fit.
    archives = {"Wide Edge": map_archive(squares=(2048, 4)), "Tall Edge": map_archive(squares=(4, 2048)),
                "Wide Over": map_archive(squares=(2052, 4)), "Tall Over": map_archive(squares=(4, 2052))}
    assert maps.dds_size(16416, 32) < maps.MAX_DDS
    with tempfile.TemporaryDirectory() as d:
        code, report, manifest, _ = run_maps(d, archives)
        assert code == 1 and sorted(manifest) == ["Tall Edge", "Wide Edge"], report
        for name in ("Wide Over", "Tall Over"):
            assert "too large for the client" in report[name]["reason"], report[name]
        for name, size in (("Wide Edge", (16384, 32)), ("Tall Edge", (32, 16384))):
            with open(os.path.join(d, "assets", manifest[name]["dir"], "color.dds"), "rb") as f:
                head = f.read(20)
            assert struct.unpack_from("<II", head, 12) == (size[1], size[0]), (name, head)
            assert os.path.getsize(f.name) == maps.dds_size(*size)


def test_shared_tables_are_converted_once():
    text = "local a0 = { X = 1 }\n" + "".join("local a%d = { a%d, a%d }\n" % (i + 1, i, i) for i in range(30))
    with within(5):
        out = luadata.lower_keys(luadata.evaluate(text + "return a30"))
    assert out[1] is out[2]
    leaf = out
    for _ in range(30):
        leaf = leaf[1]
    assert leaf == {"x": 1.0}
    spots = text + "return { spots = { { x = 1, z = 1, metal = 1 } }, other = a30 }"
    with within(5):
        assert metal.parse_layout(spots)[0] == [(1.0, 1.0, 1.0)]
    mapinfo = text + "local mapinfo = { name = 'N', teams = a30, smf = a30 }"
    with within(5), tempfile.TemporaryDirectory() as d:
        mapdata.settings(archive.Archive(zip_file(d, "a.sdz", {"mapinfo.lua": mapinfo.replace("local a", "a")})))
    deep = "local a = {}\n" + "local a = { a }\n" * 200 + "return a"
    assert raises(luadata.NotLiteral, lambda: luadata.lower_keys(luadata.evaluate(deep)))


def test_numbers_do_not_grow_without_bound():
    with within(5):
        assert luadata.evaluate("local x = 0xffffffffffffffff\n" + "local x = x * x\n" * 5000 + "return x") \
            == float("inf")
        assert luadata.evaluate("local x = 10\n" + "x = x * x\n" * 40 + "return x") == float("inf")
    assert luadata.evaluate("return 0x" + "f" * 16) == float(2 ** 64)
    assert raises(luadata.NotLiteral, luadata.evaluate, "return 0x" + "f" * 17)


def test_unclosed_long_brackets_are_rejected_at_once():
    for opener in ("--[=[ x\n", "--[[ x\n", "[==[ x\n"):
        with within(5):
            assert raises(luadata.NotLiteral, luadata.tokenize, opener * (luadata.MAX_TEXT // len(opener))), opener
    with within(5):
        assert luadata.tokenize("--[=[ a ]] ]=]" * 50000 + "--[= line\n1") == [("num", 1.0)]
    assert luadata.tokenize("[=[a]]b]=] --[[c]] 2") == [("str", "a]]b"), ("num", 2.0)]


def test_cleaning_long_texts_is_quick():
    with within(5):
        for text in ("a" * 1000000, "a." * 500000, "a@" * 500000, "a@a." * 250000, "x " * 500000):
            mapdata.clean(text)
            mapdata.no_mail(text)  # linear without the cut as well
    for text in ("a@b.co+c@d.de", "<first.last+x@sub.example.org>"):
        assert "@" not in mapdata.clean(text), mapdata.clean(text)
    assert mapdata.clean("v@2 and a @ b.c") == "v@2 and a @ b.c"
    for before in range(mapdata.MAX_CLEAN - 14, mapdata.MAX_CLEAN + 2):  # no half address at the cut
        text = "\x01" * (before - 1) + " someone@example.org tail"
        assert "someone" not in mapdata.clean(text, 10 ** 6), before


def test_only_a_few_note_files_are_extracted():
    with tempfile.TemporaryDirectory() as d:
        members = {"mapinfo.lua": "return { }", "LICENSE": "\n" * 60000 + "Free"}
        members.update({"readme%02d.txt" % i: "licence %d" % i for i in range(40)})
        a = archive.Archive(zip_file(d, "a.sdz", members))
        found, read, real = mapdata.settings(a), [], a.read
        a.read = lambda name, *x: read.append(name) or real(name, *x)
        assert mapdata.credits(a, found, "")["license"] == "see file: Free"
        assert read == ["LICENSE", "LICENSE"] + ["readme%02d.txt" % i for i in range(4)], read  # five notes
        long = "m/" + "n" * (archive.MAX_NAME - 2)
        assert archive.Archive(zip_file(d, "b.sdz", {long: "x"})).names() == [long]
        assert raises(archive.ArchiveError, archive.Archive, zip_file(d, "c.sdz", {long + "n": "x"}))


def test_no_mail_address_from_member_names():
    mail = "someone@example.org"
    with zipfile.ZipFile(io.BytesIO(map_archive())) as z:
        tiles = z.read("maps/t.smt")
    archive_ = map_archive(
        'return { smf = { minheight = -20, maxheight = 80, smtFileName0 = "by_%s.smt" } }' % mail,
        extra={"maps/by_%s.smt" % mail: tiles, "LuaRules/Gadgets/by_%s.lua" % mail: "Spring.SetHeightMap(1)",
               "LICENSE_by_%s.txt" % mail: "Public domain", "readme_%s.txt" % mail: "Textures licence CC0"})
    with tempfile.TemporaryDirectory() as d:
        code, report, manifest, said = run_maps(d, {"Good Map": archive_})
        assert code == 0, said
        assert any("[mail removed]" in m for m in manifest["Good Map"]["missing"])
        assert report["Good Map"]["license_source"] == "[mail removed]", report["Good Map"]
        with open(os.path.join(d, "assets", "HERKUNFT.csv"), encoding="utf-8") as f:
            assert "maps/[mail removed]" in f.read()
        for name in ("report.json", "assets/manifest.json", "assets/HERKUNFT.csv", "list.json"):
            with open(os.path.join(d, name), encoding="utf-8") as f:
                assert mail not in f.read(), name
    assert mapdata.scrub({"a": ["x@y.org", ("z", 1.5, None)]}) == {"a": ["[mail removed]", ["z", 1.5, None]]}


def test_broken_links_and_slow_downloads():
    assert fetch.allowed_archive("http://[x") is None
    detail = fetch.DETAIL_URL % "A"
    html = b'<a href="http://[x">a</a><a href="https://zero-k.info/content/maps/a.sd7">z</a>'
    assert fetch.Site(FakeWeb({detail: html}), 0).archive_links("A") == ["https://zero-k.info/content/maps/a.sd7"]
    url = "https://zero-k.info/content/maps/a.sd7"
    old, fetch.MAX_SECONDS = fetch.MAX_SECONDS, -1
    try:
        with tempfile.TemporaryDirectory() as d:
            assert raises(fetch.FetchError, fetch.Site(FakeWeb({url: b"abc"}), 0).download, url, d, 0)
            assert os.listdir(d) == []
    finally:
        fetch.MAX_SECONDS = old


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
