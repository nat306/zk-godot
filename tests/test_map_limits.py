#!/usr/bin/env python3
"""Size limits of the client for colour textures: at the limit loads, over it is rejected
(client/host_test/map_limits_run.gd, headless, no bridge). The DDS files are generated here, without Zero-K;
the largest case needs about 600 MB of memory and 360 MB of temporary disk space.
Godot: environment variable GODOT or `godot` in PATH. Run: python3 tests/test_map_limits.py"""
import json, os, shutil, struct, subprocess, sys, tempfile, unittest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "tools", "zk_assets"))
import images, maps  # noqa: E402

GODOT = os.environ.get("GODOT") or shutil.which("godot") or shutil.which("godot4")


def dds(width, height, extra=0, claim=None):
    """A black DXT1 file with all mip levels; extra appends bytes, claim writes other sides into the header."""
    levels, w, h = [], width, height
    while True:
        levels.append(bytes(max(1, (w + 3) // 4) * max(1, (h + 3) // 4) * 8))
        if w <= 1 and h <= 1:
            break
        w, h = max(1, w // 2), max(1, h // 2)
    data = bytearray(images.dds_dxt1(width, height, levels))
    if claim:
        struct.pack_into("<II", data, 12, claim[1], claim[0])
    return bytes(data) + bytes(extra)


def make_fixture(root):
    os.makedirs(os.path.join(root, "maps"))
    # One side over the limit stays a valid, small file: only the side check can reject it.
    cases = {"largest": lambda: dds(16384, 16384), "one_byte_over": lambda: dds(16384, 16384, extra=1),
             "wide_edge": lambda: dds(16384, 4), "wide_over": lambda: dds(16388, 4),
             "tall_edge": lambda: dds(4, 16384), "tall_over": lambda: dds(4, 16388),
             "claims_huge": lambda: dds(4, 4, claim=(65536, 65536)), "zero_side": lambda: dds(4, 4, claim=(0, 4))}
    for name, make in cases.items():
        with open(os.path.join(root, "maps", name + ".dds"), "wb") as f:
            f.write(make())
    with open(os.path.join(root, "manifest.json"), "w") as f:
        json.dump({"format": 1, "maps": {}, "models": {}}, f)
    return root


class MapLimits(unittest.TestCase):
    def test_texture_limits(self):
        self.assertTrue(GODOT, "Godot missing: set GODOT=<path>")
        with tempfile.TemporaryDirectory(prefix="zkg-limits-") as base:
            root = make_fixture(os.path.join(base, "assets"))
            sizes = {n: os.path.getsize(os.path.join(root, "maps", n + ".dds")) for n in ("largest", "one_byte_over")}
            self.assertEqual(sizes, {"largest": maps.MAX_DDS, "one_byte_over": maps.MAX_DDS + 1})
            env = dict(os.environ, HOME=base, XDG_DATA_HOME=os.path.join(base, "data"),
                       XDG_CONFIG_HOME=os.path.join(base, "config"), XDG_CACHE_HOME=os.path.join(base, "cache"))
            run = subprocess.run([GODOT, "--headless", "--path", os.path.join(ROOT, "client"), "--script",
                                  "res://host_test/map_limits_run.gd", "--", "--fixture=" + root],
                                 capture_output=True, text=True, timeout=90, env=env)
        out = run.stdout + run.stderr
        print("\n".join(l for l in out.splitlines() if l.startswith(("LIMITS", "SCRIPT", "ERROR"))))
        self.assertEqual(run.returncode, 0, out[-3000:])
        self.assertIn("LIMITS OK: 8 checks", out)
        for bad in ("SCRIPT ERROR", "LIMITS FAIL", "Parse Error"):
            self.assertNotIn(bad, out)


if __name__ == "__main__":
    unittest.main()
