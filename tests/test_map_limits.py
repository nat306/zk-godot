#!/usr/bin/env python3
"""Limits of the client for textures: at the limit loads, over it is rejected, and of the DDS format only the
file the converter writes passes (client/host_test/map_limits_run.gd, headless, no bridge). The files are
generated here, without Zero-K; the largest case needs about 600 MB of memory and 600 MB of temporary disk
space (3 GB where files cannot be sparse). The rejected cases run under a memory cap.
Godot: environment variable GODOT or `godot` in PATH. Run: python3 tests/test_map_limits.py"""
import json, os, shutil, struct, subprocess, sys, tempfile, threading, unittest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "tools", "zk_assets"))
import images, maps  # noqa: E402

GODOT = os.environ.get("GODOT") or shutil.which("godot") or shutil.which("godot4")
MAX_PNG = 257 * 1024 * 1024  # as in client/view/external_assets.gd
MEMORY_CAP = 2 * 1024 ** 3   # address space of the run over the rejected files (Linux)
PEAK = 600 * 1024 ** 2       # resident peak of that run stays below: headless Godot alone takes about 370 MiB
REJECTED = [0, 0]


def dds(width, height):
    """A black DXT1 file as the converter writes it, with all mip levels."""
    levels, w, h = [], width, height
    while True:
        levels.append(bytes(max(1, (w + 3) // 4) * max(1, (h + 3) // 4) * 8))
        if w <= 1 and h <= 1:
            break
        w, h = max(1, w // 2), max(1, h // 2)
    return images.dds_dxt1(width, height, levels)


def patched(data, at, value):
    value = value if isinstance(value, bytes) else struct.pack("<I", value)
    return data[:at] + value + data[at + len(value):]


def small_dds(width=4, height=4, size=136, depth=0, mips=0, fourcc=b"DXT1", caps2=0, dx10=None):
    """A header with hardly any data behind it, as in the review of ZKG-135."""
    data = images.dds_dxt1(width, height, [b""])
    for at, value in ((24, depth), (28, mips), (84, fourcc), (112, caps2)):
        data = patched(data, at, value)
    if dx10:  # format BC1, dimension, flags, array size, flags
        data += struct.pack("<5I", 71, dx10[0], 0, dx10[1], 0)
    return data + bytes(size - len(data))


def rgba8_without_data():
    data = small_dds(16384, 16384, mips=1)
    return patched(patched(data, 80, struct.pack("<I4sI4I", 0x41, b"", 32, 0xFF, 0xFF00, 0xFF0000, 0xFF000000)),
                   20, 16384 * 4)


def dds_cases():
    base = dds(64, 32)
    levels = struct.unpack_from("<I", base, 28)[0]
    # One field wrong in an otherwise good file of the right length.
    fields = {
        "magic": (0, b"DDX "), "header_size": (4, 125), "flags_depth": (8, 0xA1007 | 0x800000),
        "height": (12, 64), "width": (16, 128), "height_zero": (12, 0), "width_zero": (16, 0),
        "height_huge": (12, 0xFFFFFFFF), "width_huge": (16, 0xFFFFFFFF), "linear_size": (20, 0xFFFFFFFF),
        "depth": (24, 2), "depth_huge": (24, 0xFFFFFFFF), "mips_none": (28, 0), "mips_less": (28, levels - 1),
        "mips_more": (28, levels + 1), "mips_huge": (28, 0xFFFFFFFF), "reserved": (32, 1), "format_size": (76, 33),
        "format_rgb": (80, 0x40), "fourcc_dx10": (84, b"DX10"), "fourcc_dxt5": (84, b"DXT5"), "bits": (88, 32),
        "mask": (92, 0xFF), "caps": (108, 0x1000), "cube": (112, 0xFE00), "volume": (112, 0x200000),
        "caps3": (116, 1), "last_reserved": (124, 1)}
    bad = {"field_" + name: patched(base, *change) for name, change in fields.items()}
    bad.update({
        "short": base[:-1], "long": base + b"\0", "header_only": base[:128], "under_header": base[:127], "empty": b"",
        # The files of the review: they crashed the client or made it allocate gigabytes.
        "layers": small_dds(size=156, fourcc=b"DX10", dx10=(3, 0x7FFFFFFF)),
        "layers_all": small_dds(size=156, fourcc=b"DX10", dx10=(3, 0xFFFFFFFF)),
        "volume_deep": small_dds(depth=0xFFFFFFFF, caps2=0x200000),
        "volume_dx10": small_dds(16384, 16384, size=156, depth=100000, fourcc=b"DX10", caps2=0x200000, dx10=(4, 1)),
        "mip_count": small_dds(mips=0xFFFFFFFF), "rgba8_no_data": rgba8_without_data(),
        "cube_no_data": small_dds(16384, 16384, mips=1, caps2=0xFE00)})
    # A side of zero with header and length to match (mip chain 4, 2, 1): only the lower side bound rejects it.
    for name, at in (("no_width", 16), ("no_height", 12)):
        bad[name] = patched(patched(patched(dds(4, 4), at, 0), 20, 0), 28, 3)
    return {name + ".dds": data for name, data in bad.items()}


def png(width, height):
    return images.png(width, height, [bytes(width)] * height, 1)


def claiming(width, height):
    """A tiny PNG whose header names other sides (with a correct checksum)."""
    data = png(1, 1)
    ihdr = b"IHDR" + struct.pack(">II", width, height) + data[24:29]
    return data[:12] + ihdr + struct.pack(">I", images.zlib.crc32(ihdr)) + data[33:]


def write(root, name, data, length=None):
    with open(os.path.join(root, "maps", name), "wb") as f:
        f.write(data)
        if length:
            f.truncate(length)  # zeros up to the length, sparse where the file system can


def make_fixture(root):
    os.makedirs(os.path.join(root, "maps"))
    # Accepted files and their neighbours over a limit; each of those is a valid file but for the limit.
    limits = {}
    for name, size in (("largest", (16384, 16384)), ("wide_edge", (16384, 4)), ("tall_edge", (4, 16384)),
                       ("smallest_map", (32, 32)), ("odd", (20, 12))):
        write(root, name + ".dds", dds(*size))
        limits[name + ".dds"] = list(size)
    for name, data in (("one_byte_over", dds(16384, 16384) + b"\0"), ("wide_over", dds(16388, 4)),
                       ("tall_over", dds(4, 16388))):
        write(root, name + ".dds", data)
        limits[name + ".dds"] = REJECTED
    for name, size, expected in (("wide_edge", (8192, 1), True), ("tall_edge", (1, 8192), True),
                                 ("wide_over", (8193, 1), False), ("tall_over", (1, 8193), False)):
        write(root, name + ".png", png(*size))
        limits[name + ".png"] = list(size) if expected else REJECTED
    write(root, "bytes_edge.png", png(3, 2), MAX_PNG)
    write(root, "bytes_over.png", png(3, 2), MAX_PNG + 1)
    limits.update({"bytes_edge.png": [3, 2], "bytes_over.png": REJECTED})

    hostile = dds_cases()
    hostile.update({"claims_huge.png": claiming(16000, 16000), "claims_all.png": claiming(0x7FFFFFFF, 0x7FFFFFFF),
                    "zero_width.png": claiming(0, 1), "zero_height.png": claiming(1, 0),
                    "magic.png": b"x" + png(1, 1)[1:], "short.png": png(1, 1)[:32],
                    # A good 1x1 image in a format the converter never writes: only PNG and DDS are read.
                    "other.bmp": struct.pack("<2sIII", b"BM", 58, 0, 54)
                    + struct.pack("<IiiHHIIiiII", 40, 1, 1, 1, 24, 0, 4, 0, 0, 0, 0) + bytes(4)})
    for name, data in hostile.items():
        write(root, name, data)
    for name in ("huge.dds", "huge.png"):  # good headers, 1 GiB long: reading them would pass the peak
        write(root, name, dds(4, 4) if name.endswith("dds") else png(1, 1), 1 << 30)
    hostile.update({"huge.dds": None, "huge.png": None})

    for name, cases in (("limits", limits), ("hostile", {n: REJECTED for n in hostile})):
        with open(os.path.join(root, name + ".json"), "w") as f:
            json.dump(cases, f)
    with open(os.path.join(root, "manifest.json"), "w") as f:
        json.dump({"format": 1, "maps": {}, "models": {}}, f)
    return {"limits": len(limits), "hostile": len(hostile)}


def run_godot(base, root, cases, cap=None):
    """(exit code, output, peak resident bytes or None) of one run over the named case list."""
    env = dict(os.environ, HOME=base, XDG_DATA_HOME=os.path.join(base, "data"),
               XDG_CONFIG_HOME=os.path.join(base, "config"), XDG_CACHE_HOME=os.path.join(base, "cache"))
    command = [GODOT, "--headless", "--path", os.path.join(ROOT, "client"), "--script",
               "res://host_test/map_limits_run.gd", "--", "--fixture=" + root, "--cases=" + cases]
    if cap and sys.platform.startswith("linux"):  # a wrapper sets the cap, then becomes Godot
        command = [sys.executable, "-I", "-c", "import os, resource, sys\n"
                   "resource.setrlimit(resource.RLIMIT_AS, (int(sys.argv[1]),) * 2)\n"
                   "os.execv(sys.argv[2], sys.argv[2:])", str(cap)] + command
    with open(os.path.join(base, cases + ".log"), "w+b") as log:
        process = subprocess.Popen(command, stdout=log, stderr=subprocess.STDOUT, env=env)
        timer = threading.Timer(90, process.kill)
        timer.start()
        try:
            if hasattr(os, "wait4"):
                _, status, usage = os.wait4(process.pid, 0)
                process.returncode = os.waitstatus_to_exitcode(status)
                peak = usage.ru_maxrss * (1 if sys.platform == "darwin" else 1024)
            else:
                process.wait()
                peak = None
        finally:
            timer.cancel()
        log.seek(0)
        return process.returncode, log.read().decode("utf-8", "replace"), peak


class MapLimits(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        assert GODOT, "Godot missing: set GODOT=<path>"
        cls.folder = tempfile.TemporaryDirectory(prefix="zkg-limits-")
        cls.addClassCleanup(cls.folder.cleanup)
        cls.root = os.path.join(cls.folder.name, "assets")
        cls.count = make_fixture(cls.root)

    def check(self, cases, cap=None):
        code, out, peak = run_godot(self.folder.name, self.root, cases, cap)
        print("\n".join(l for l in out.splitlines() if l.startswith(("LIMITS", "SCRIPT"))
                        and not l.startswith("LIMITS check")))
        print("LIMITS %s: peak resident memory %s MiB" % (cases, peak and peak >> 20))
        self.assertEqual(code, 0, out[-3000:])
        self.assertIn("LIMITS OK: %d checks" % self.count[cases], out)
        for bad in ("SCRIPT ERROR", "LIMITS FAIL", "Parse Error"):
            self.assertNotIn(bad, out)
        return peak

    def test_texture_limits(self):
        sizes = {n: os.path.getsize(os.path.join(self.root, "maps", n + ".dds")) for n in ("largest", "one_byte_over")}
        self.assertEqual(sizes, {"largest": maps.MAX_DDS, "one_byte_over": maps.MAX_DDS + 1})
        self.check("limits")

    def test_bad_files_are_rejected_without_allocating(self):
        peak = self.check("hostile", MEMORY_CAP)
        if peak is not None:
            self.assertLess(peak, PEAK)


if __name__ == "__main__":
    unittest.main()
