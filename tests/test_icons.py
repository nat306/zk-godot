#!/usr/bin/env python3
"""Build pictures and command icons in the client: loading, rejecting foreign data, fallback without pictures
(client/host_test/icons_run.gd, headless, no bridge). The fixture folder is generated here, without Zero-K.
Godot: environment variable GODOT or `godot` in PATH. Run: python3 tests/test_icons.py"""
import json, os, shutil, struct, subprocess, tempfile, unittest, zlib

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
GODOT = os.environ.get("GODOT") or shutil.which("godot") or shutil.which("godot4")


def png(width=96, height=96, shade=120, claim=None):
    """RGBA PNG; claim writes other dimensions into the header than the data has."""
    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
    rows = b"".join(b"\0" + bytes((shade, 90, 40, 255)) * width for _ in range(height))
    head = struct.pack(">II5B", *(claim or (width, height)), 8, 6, 0, 0, 0)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", head) + chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b"")


def make_fixture(base):
    """base/assets with manifest; base/outside.png lies next to it and must never be loaded."""
    root = os.path.join(base, "assets")

    def put(rel, data):
        path = os.path.join(root, rel)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "wb") as f:
            f.write(data)

    good = png()
    put("../outside.png", good)
    put("orig/unitpics/con.png", good)
    put("orig/unitpics/staticmex.png", png(shade=200))
    put("orig/unitpics/wide.png", png(600, 2))  # valid, but too wide
    put("orig/unitpics/empty_side.png", png(claim=(0, 96)))
    put("orig/unitpics/heavy.png", good + bytes(512 * 1024))
    put("orig/unitpics/text.png", b"no picture, just text " * 4)
    put("orig/unitpics/con.jpg", good)
    put("orig/unitpics/cut.png", good[:60])
    builds = {"con": "unitpics/con.png", "staticmex": "unitpics/staticmex.png", "outside": "../../outside.png",
              "backslash": "..\\..\\outside.png", "absolute": os.path.join(base, "outside.png"),
              "scheme": "user://outside.png", "number": 5}
    for name in ("wide", "empty_side", "heavy", "text", "cut", "missing"):
        builds[name] = "unitpics/%s.png" % name
    builds["suffix"] = "unitpics/con.jpg"
    commands = {}
    for name in ("bold/move", "bold/cancel", "bold/stopbuild", "states/retreat_off", "states/retreat_60",
                 "states/repeat_on", "states/fly_off", "states/move_hold"):
        commands[name] = "commands/%s.png" % name
        put("orig/" + commands[name], png(32, 32, shade=len(commands) * 30))
    manifest = {"format": 1, "maps": {}, "models": {},
                "icons": {"dir": "orig/", "builds": builds, "commands": commands}}
    put("manifest.json", json.dumps(manifest).encode())
    return root


class Icons(unittest.TestCase):
    def test_icons(self):
        self.assertTrue(GODOT, "Godot missing: set GODOT=<path>")
        with tempfile.TemporaryDirectory(prefix="zkg-icons-") as base:
            env = dict(os.environ, HOME=base, XDG_DATA_HOME=os.path.join(base, "data"),
                       XDG_CONFIG_HOME=os.path.join(base, "config"), XDG_CACHE_HOME=os.path.join(base, "cache"))
            run = subprocess.run([GODOT, "--headless", "--path", os.path.join(ROOT, "client"), "--script",
                                  "res://host_test/icons_run.gd", "--", "--fixture=" + make_fixture(base)],
                                 capture_output=True, text=True, timeout=120, env=env)
        out = run.stdout + run.stderr
        print("\n".join(l for l in out.splitlines() if l.startswith(("ICONS", "SCRIPT", "ERROR"))))
        self.assertEqual(run.returncode, 0, out[-3000:])
        self.assertIn("ICONS OK:", out)
        for bad in ("SCRIPT ERROR", "ICONS FAIL", "Parse Error", "ObjectDB instances leaked"):
            self.assertNotIn(bad, out)


if __name__ == "__main__":
    unittest.main()
