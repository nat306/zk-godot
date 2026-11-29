"""Every Lua file the repository ships must compile with a real Lua 5.1, the language version of the engine.

Covered: every .lua file of the checkout (git: tracked, or new and not ignored), every .lua file of the Mac package
(taken from the commit launcher/macos/paket.py packs) and the settings file the Mac start file writes into the game
folder. Compiling finds syntax errors and compiler limits, such as more than 200 local variables in one function;
nothing is executed. A missing or wrong interpreter is a failure, never a skip.

Interpreter: ZKG_LUAC=<path of luac 5.1>, default DEFAULT_LUAC (set-up: tests/README.md)."""
import os
import re
import subprocess
import sys
import unittest

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.append(os.path.join(REPO, "launcher", "macos"))
import paket  # noqa: E402

DEFAULT_LUAC = "/home/teamkit/zk-godot-test/lua51/usr/bin/luac5.1"


def checkout_files():
    out = subprocess.run(["git", "-C", REPO, "ls-files", "-z", "--cached", "--others", "--exclude-standard"],
                         check=True, capture_output=True).stdout
    names = (os.fsdecode(n) for n in out.split(b"\0"))
    return sorted(n for n in names if n.lower().endswith(".lua") and os.path.exists(os.path.join(REPO, n)))


class LuaLoad(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.luac = os.environ.get("ZKG_LUAC") or DEFAULT_LUAC
        try:
            run = subprocess.run([cls.luac, "-v"], capture_output=True, timeout=30)
        except OSError as e:
            raise AssertionError("Lua 5.1 compiler not usable: %s (set ZKG_LUAC, see tests/README.md)" % e)
        version = (run.stdout + run.stderr).decode(errors="replace")
        if run.returncode != 0 or not version.startswith("Lua 5.1"):
            raise AssertionError("%s is not a Lua 5.1 compiler (exit %d): %r" % (cls.luac, run.returncode, version))

    def compile(self, source):
        """Compiler messages for the source (bytes), None if it compiles."""
        run = subprocess.run([self.luac, "-p", "-"], input=source, capture_output=True, timeout=60)
        return None if run.returncode == 0 else run.stderr.decode(errors="replace").strip()

    def check(self, label, source):
        with self.subTest(file=label):
            error = self.compile(source)
            if error is not None:
                self.fail("%s does not load: %s" % (label, error))

    def test_compiler_rejects_broken_chunks(self):
        # guards against a stand-in that accepts everything
        locals_ = lambda n: "".join("local v%d\n" % i for i in range(n)).encode()
        self.assertIsNone(self.compile(locals_(200)))
        self.assertIn("more than 200 local variables", self.compile(locals_(201)) or "")
        self.assertIsNotNone(self.compile(b"return ("))

    def test_checkout(self):
        names = checkout_files()
        self.assertIn("bridge/recoil/zkg_bridge.lua", names)
        for name in names:
            with open(os.path.join(REPO, name), "rb") as f:
                self.check(name, f.read())

    def test_mac_package(self):
        files = {n: v for n, v in paket.programm(REPO).items() if n.lower().endswith(".lua")}
        self.assertIn("bridge/recoil/zkg_bridge.lua", files)
        for name, source in sorted(files.items()):
            self.check("%s at %s" % (name, paket.STAND), source)

    def test_settings_file_written_by_the_start_file(self):
        with open(os.path.join(REPO, paket.START), encoding="utf-8") as f:
            start = f.read()
        # the one printf command (with line continuations) that writes $Z
        commands = re.findall(r"""(?m)^ *(printf '%s\\n' (?:'[^'\n]*'|[ \t]|\\\n)+)> "\$Z" """, start)
        self.assertEqual(len(commands), 1, "the start file no longer writes $Z in the expected way")
        source = subprocess.run(["sh", "-c", commands[0]], check=True, capture_output=True).stdout
        self.assertIn(b"useLocalWidgets", source)
        self.check("LuaUI/Config/ZK_data.lua of " + paket.START, source)


if __name__ == "__main__":
    unittest.main()
