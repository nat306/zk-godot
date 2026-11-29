"""Static limit of the bridge widget that the mock tests do not see: Lua refuses to load a file whose main chunk
declares more than 200 local variables."""
import os, unittest

BRIDGE = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "bridge", "recoil",
                      "zkg_bridge.lua")


def main_chunk_locals(source):
    """Names declared by `local` statements at the start of a line, which is how the bridge writes its main chunk."""
    names = []
    for line in source.splitlines():
        if line.startswith("local function "):
            names.append(line.split()[2].split("(")[0])
        elif line.startswith("local "):
            names += [n.strip() for n in line[6:].split("=")[0].split("--")[0].split(",") if n.strip()]
    return names


class BridgeLimits(unittest.TestCase):
    def test_main_chunk_locals(self):
        with open(BRIDGE, encoding="utf-8") as f:
            count = len(main_chunk_locals(f.read()))
        self.assertLessEqual(count, 200, "the engine does not load the bridge")


if __name__ == "__main__":
    unittest.main()
