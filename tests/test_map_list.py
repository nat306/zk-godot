"""launcher/map_list.py: further maps of a match file, with checksums of existing files only."""
import contextlib
import hashlib
import io
import json
import os
import sys
import tempfile
import unittest

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(REPO, "launcher"))
import content_check  # noqa: E402
import map_list  # noqa: E402

MATCHMAKER = os.path.join(REPO, "launcher", "matchmaker_maps.json")


class MapList(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.T = folder.name
        self.content = {"game": {"name": "Game", "archive": "packages/g.sdp", "sha256": "1" * 64},
                        "map": {"name": "Default", "archive": "maps/default.sd7", "sha256": "2" * 64},
                        "other_maps": [{"name": "Old", "archive": "maps/old.sd7", "sha256": "3" * 64}],
                        "engine": {"version": "2026.07.04"}}
        self.put("content.json", json.dumps(self.content))
        for name in ("one", "two"):
            os.mkdir(self.T + "/" + name)
        self.rows = [{"name": "Default", "file": "default.sd7"}, {"name": "Here", "file": "here.sd7"},
                     {"name": "Away", "file": "away.sd7"}, {"name": "There", "file": "there.sdz"}]
        self.put("one/here.sd7", "here")
        self.put("two/there.sdz", "there")

    def put(self, name, text):
        with open(self.T + "/" + name, "w") as f:
            f.write(text)

    def run_tool(self, *more):
        self.put("list.json", json.dumps(self.rows))
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            code = map_list.main(["--content", self.T + "/content.json", "--list", self.T + "/list.json",
                                  "--maps", self.T + "/one", "--maps", self.T + "/two"] + list(more))
        return code, out.getvalue()

    def test_only_existing_files_get_a_checksum(self):
        out = self.T + "/new.json"
        code, text = self.run_tool("--out", out)
        self.assertEqual(code, 0, text)
        new = content_check.load_expected(out)
        self.assertEqual(new["other_maps"], [
            {"name": name, "archive": "maps/" + file, "sha256": hashlib.sha256(name.lower().encode()).hexdigest()}
            for name, file in (("Here", "here.sd7"), ("There", "there.sdz"))])
        for key in ("game", "map", "engine"):
            self.assertEqual(new[key], self.content[key])
        with open(out, "rb") as f:
            digest = hashlib.sha256(f.read()).hexdigest()
        self.assertIn("MISSING: Away (away.sd7)\n2 added, 1 missing; written: %s CONTENT_SUM=%s\n" % (out, digest),
                      text)

    def test_nothing_is_written_without_out(self):
        before = sorted(os.listdir(self.T))
        code, text = self.run_tool()
        self.assertEqual(code, 0, text)
        self.assertIn("nothing written", text)
        self.assertEqual(sorted(os.listdir(self.T)), sorted(before + ["list.json"]))

    def test_no_further_map_leaves_the_entry_out(self):
        self.rows = [self.rows[2]]
        self.assertEqual(self.run_tool("--out", self.T + "/content.json")[0], 0)
        self.assertNotIn("other_maps", content_check.load_expected(self.T + "/content.json"))

    def refused(self, reason):
        out = self.T + "/new.json"
        code, text = self.run_tool("--out", out)
        self.assertEqual(code, 1, text)
        self.assertIn("MAP LIST REFUSED: ", text)
        self.assertIn(reason, text)
        self.assertFalse(os.path.exists(out) or os.path.exists(out + ".new"))

    def test_refusals(self):
        good = list(self.rows)
        for rows, reason in (
                ([{"name": "x", "file": "../one/here.sd7"}], "map list needs"),
                ([{"name": "x", "file": "here.sd7", "sha256": "0" * 64}], "map list needs"),
                ({"name": "x"}, "map list needs"),
                ([{"name": "x;", "file": "here.sd7"}], "name has characters"),
                (good + [{"name": "Here", "file": "there.sdz"}], "different names")):
            with self.subTest(reason):
                self.rows = rows
                self.refused(reason)
        self.rows = good
        self.put("two/here.sd7", "another here")
        self.refused("different files named here.sd7")

    def test_matchmaker_list(self):
        rows = map_list.load_list(MATCHMAKER)
        self.assertEqual(len(rows), 26)
        entries = [{"name": r["name"], "archive": "maps/" + r["file"], "sha256": "4" * 64} for r in rows]
        self.put("all.json", json.dumps(dict(self.content, other_maps=entries)))
        content_check.load_expected(self.T + "/all.json")
        # the committed match file lists exactly these maps beside its default
        committed = content_check.load_expected(os.path.join(REPO, "launcher", "content.json"))
        self.assertEqual(committed["map"]["name"], "Red Comet")
        self.assertEqual([(m["name"], m["archive"]) for m in committed["other_maps"]],
                         [(r["name"], "maps/" + r["file"]) for r in rows])


if __name__ == "__main__":
    unittest.main()
