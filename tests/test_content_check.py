#!/usr/bin/env python3
"""ZKG-159: launcher/content_check.py on small made-up archives. No engine, no game data."""
import contextlib, gzip, hashlib, io, json, os, struct, sys, tempfile, unittest
from unittest import mock

sys.path.append(os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "launcher"))
import content_check

GAME_FILES = {"modinfo.lua": b"return {}", "units/a.lua": b"unit a"}


def write(path, data):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as f:
        f.write(data)


def pool_path(root, data):
    md5 = hashlib.md5(data).hexdigest()
    return "%s/pool/%s/%s.gz" % (root, md5[:2], md5[2:])


def package(root, files, size_error=0):
    """Writes a rapid package (index and pool); returns the bytes of the index file.

    size_error: added to every size the index names."""
    index = b""
    for name, data in files.items():
        write(pool_path(root, data), gzip.compress(data))
        index += bytes([len(name)]) + name.encode() + hashlib.md5(data).digest() + struct.pack(">II", 0, len(data) + size_error)
    packed = gzip.compress(index, mtime=0)
    write(root + "/packages/game.sdp", packed)
    return packed


def content(root, game, map_name):
    """A data folder with one game package and one map; returns the matching expected entries."""
    index = package(root, GAME_FILES)
    write(root + "/maps/map.sd7", b"map archive")
    return {"game": {"name": game, "archive": "packages/game.sdp", "sha256": hashlib.sha256(index).hexdigest()},
            "engine": {"version": "2026.07.04"},
            "map": {"name": map_name, "archive": "maps/map.sd7",
                    "sha256": hashlib.sha256(b"map archive").hexdigest()}}


class Content(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.data, self.engine, self.wd = (folder.name + "/" + name for name in ("data", "engine", "wd"))
        os.makedirs(self.wd)
        write(self.engine + "/base/springcontent.sdz", b"base")
        write(self.engine + "/base/spring/bitmaps.sdz", b"base")
        self.expected = content(self.data, "Game 1", "Map")
        self.home, self.etc = folder.name + "/home", folder.name + "/etc-datadir"
        self.env = {"HOME": self.home}
        patch = mock.patch.object(content_check, "ETC_DATADIR", self.etc)
        patch.start()
        self.addCleanup(patch.stop)
        self.file = folder.name + "/expected.json"
        self.save(self.expected)

    def save(self, expected):
        write(self.file, json.dumps(expected).encode())

    def run_main(self, *more):
        out = io.StringIO()
        with contextlib.redirect_stdout(out), mock.patch.dict(os.environ, self.env, clear=True):
            code = content_check.main(["--expected", self.file, "--engine", self.engine, "--data", self.wd,
                                       "--data", self.data] + list(more))
        return code, out.getvalue()

    def accepted(self, *more):
        code, text = self.run_main(*more)
        self.assertEqual(code, 0, text)
        self.assertNotIn("REFUSED", text)
        return text

    def refused(self, *parts, more=()):
        """Exit 1 with exactly one reason per given part."""
        code, text = self.run_main(*more)
        self.assertEqual(code, 1, text)
        reasons = [line for line in text.splitlines() if line.startswith("CONTENT REFUSED: ")]
        self.assertEqual(len(reasons), len(parts), text)
        for part, reason in zip(parts, reasons):
            self.assertIn(part, reason)
        self.assertNotIn("CONTENT OK", text)

    def test_matching_content_is_accepted(self):
        text = self.accepted("--game", "Game 1", "--map", "Map")
        self.assertIn("game 'Game 1' (2 pool files verified)", text)
        self.assertIn("map 'Map': ", text)

    def second_map(self):
        """A further map entry with its archive beside the default map, in a second data folder state."""
        entry = {"name": "Second", "archive": "maps/second.sd7", "sha256": hashlib.sha256(b"second").hexdigest()}
        self.expected["other_maps"] = [entry]
        self.save(self.expected)
        return entry

    def test_further_map_is_checked_instead_of_the_default(self):
        entry = self.second_map()
        self.assertIn("map 'Map': ", self.accepted())
        os.remove(self.data + "/maps/map.sd7")
        write(self.data + "/maps/second.sd7", b"second")
        self.assertIn("map 'Second': ", self.accepted("--map", "Second"))
        write(self.data + "/maps/second.sd7", b"secone")
        self.refused("map 'Second': checksum of", more=("--map", "Second"))
        self.assertEqual(content_check.maps(content_check.load_expected(self.file))[1], entry)

    def test_map_that_the_file_does_not_list(self):
        self.second_map()
        self.refused("'Other'", more=("--map", "Other"))

    def test_further_maps_follow_the_rules(self):
        good = self.second_map()
        default = self.expected["map"]
        for others in ([], good, None, ["x"], [dict(good, name=default["name"])], [dict(good, archive="maps/MAP.sd7")],
                       [good, good], [dict(good, archive="maps/../x.sd7")], [dict(good, sha256="1")],
                       [dict(good, name="M%d" % i, archive="maps/m%d.sd7" % i) for i in range(64)]):
            with self.subTest(str(others)[:80]):
                self.expected["other_maps"] = others
                self.save(self.expected)
                with self.assertRaises(content_check.Refused):
                    content_check.load_expected(self.file)

    def test_other_map_content(self):
        write(self.data + "/maps/map.sd7", b"map archivf")  # same size
        self.refused("map 'Map': checksum of %s/maps/map.sd7 differs: expected sha256 %s, found %s" % (
            os.path.realpath(self.data), self.expected["map"]["sha256"], hashlib.sha256(b"map archivf").hexdigest()))

    def test_other_game_package(self):
        package(self.data, dict(GAME_FILES, **{"units/a.lua": b"unit b"}))
        self.refused("game 'Game 1': checksum of ")

    def test_both_differ(self):
        write(self.data + "/maps/map.sd7", b"x")
        write(self.data + "/packages/game.sdp", b"x")
        self.refused("game 'Game 1': checksum of ", "map 'Map': checksum of ")

    def test_pool_file_with_other_content(self):
        for data in (b"unit b", b"unit a longer", b"unit"):
            with self.subTest(data):
                write(pool_path(self.data, b"unit a"), gzip.compress(data))
                self.refused("content differs: 'units/a.lua'")

    def test_pool_file_missing_or_damaged(self):
        path = pool_path(self.data, b"unit a")
        packed = gzip.compress(b"unit a")
        for data in (b"no gzip", packed[:-5], packed[:10] + b"\xff" * 8 + packed[18:], None):
            with self.subTest(data):
                os.remove(path) if data is None else write(path, data)
                self.refused("'units/a.lua': pool file ")

    def test_pool_file_shorter_or_longer_than_the_index_says(self):
        for error in (1, -1):
            with self.subTest(error):
                self.expected["game"]["sha256"] = hashlib.sha256(package(self.data, GAME_FILES, error)).hexdigest()
                self.save(self.expected)
                self.refused(*["has other content"] * len(GAME_FILES))

    def test_broken_package_index_with_expected_checksum(self):
        for raw in (b"no gzip", gzip.compress(b"\x05ab"), gzip.compress(b"")):
            with self.subTest(raw):
                write(self.data + "/packages/game.sdp", raw)
                self.expected["game"]["sha256"] = hashlib.sha256(raw).hexdigest()
                self.save(self.expected)
                self.refused("not readable")

    def test_missing_archive(self):
        for kind in ("game", "map"):
            with self.subTest(kind):
                path = self.data + "/" + self.expected[kind]["archive"]
                os.rename(path, path + ".away")
                self.refused("archive %s is missing" % self.expected[kind]["archive"])
                os.rename(path + ".away", path)

    def test_same_archive_in_two_folders(self):
        write(self.wd + "/maps/map.sd7", b"map archive")
        self.refused("exists in more than one folder")

    def test_other_archive_anywhere_the_engine_looks(self):
        extras = [(self.wd, "maps/copy.sd7"), (self.data, "games/other.sdz"), (self.data, "games/deep/er/o.SD7"),
                  (self.data, "packages/second.sdp"), (self.data, "base/x.sdz"), (self.engine, "maps/m.sd7"),
                  (self.engine, "games/g.sdz"), (self.wd, "base/x.sdz")]
        for root, name in extras:
            with self.subTest(name=name, root=root):
                write(root + "/" + name, b"x")
                self.refused("unexpected archive, remove it: %s/%s" % (os.path.realpath(root), name))
                os.remove(root + "/" + name)
        self.accepted()

    def blocked(self, folder):
        """An archive in folder is refused, by that reason alone."""
        write(folder + "/games/other.sdz", b"x")
        self.refused("unexpected archive, remove it: %s/games/other.sdz" % os.path.realpath(folder))
        os.remove(folder + "/games/other.sdz")
        self.accepted()

    def test_home_folders_of_the_engine_are_checked(self):
        self.blocked(self.home + "/.spring")
        self.blocked(self.home + "/.config/spring")
        config = self.home + "-config dir"
        self.env["XDG_CONFIG_HOME"] = config
        self.blocked(config + "/spring")
        write(self.home + "/.config/spring/games/unread.sdz", b"x")  # replaced by XDG_CONFIG_HOME
        self.accepted()

    def test_home_of_the_account_without_home_variable(self):
        del self.env["HOME"]
        account = mock.Mock(pw_dir=self.home)
        with mock.patch.object(content_check.pwd, "getpwuid", return_value=account):
            self.blocked(self.home + "/.spring")
            self.blocked(self.home + "/.config/spring")

    def test_expected_archive_in_a_home_folder(self):
        write(self.home + "/.spring/maps/map.sd7", b"map archive")
        self.refused("exists in more than one folder")

    def test_pool_in_a_home_folder(self):
        os.makedirs(self.home + "/.spring/pool")
        self.refused("the pool/ folder must exist once")

    def test_folders_of_the_host_list(self):
        one, two, three = (self.home + "-" + name for name in ("one", "two", "three"))
        write(self.etc, ("\n \t\n%s:%s\n%s" % (one, two, three)).encode())
        self.accepted()  # none of them exists
        for folder in (one, two, three):
            with self.subTest(folder):
                self.blocked(folder)

    def test_host_list_not_readable(self):
        os.makedirs(self.etc)
        self.refused("data folder list not readable")

    def test_isolated_engine(self):
        alone = self.home + "-alone"
        self.env["SPRING_ISOLATED"] = alone
        self.blocked(alone)
        write(self.home + "/.spring/games/unread.sdz", b"x")
        self.accepted()
        self.env["SPRING_ISOLATED"] = ""
        self.accepted()

    def test_folder_names_the_engine_rewrites(self):
        cases = [("HOME", value) for value in ("relative", "/a/$B", "/a/`b`", '/a/"b', "/a/'b", "/a\\b", "/a/*",
                                               "/a/?", "/a/[b]", "/a  b", "/a\tb")]
        cases += [("XDG_CONFIG_HOME", value) for value in ("$HOME/c", "~/c")]
        # ZKG-166 (ZKG-159 H1, H2): the engine splits at ":" and replaces "~" after a space
        cases += [(name, value) for name in ("HOME", "XDG_CONFIG_HOME", "SPRING_ISOLATED")
                  for value in ("/a:/b", "/a:", "/a ~", "/a ~/b", "/a ~root")]
        cases += [("SPRING_ISOLATED", "$X")]
        for name, value in cases:
            with self.subTest(name=name, value=value):
                self.env = {"HOME": self.home, name: value}
                code, text = self.run_main()
                self.assertEqual(code, 1, text)
                self.assertIn("cannot be checked", text)
        self.env = {"HOME": self.home}
        for line in ("$HOME/x", "relative", " /leading"):
            with self.subTest(line):
                write(self.etc, line.encode())
                self.refused("folder from %s cannot be checked" % self.etc)

    def test_isolated_list_with_a_foreign_archive_is_refused(self):
        one, two = self.home + "-one", self.home + "-two"
        os.makedirs(one)
        write(two + "/games/other.sdz", b"x")
        self.env["SPRING_ISOLATED"] = one + ":" + two
        self.refused("folder from SPRING_ISOLATED cannot be checked")

    def test_tilde_without_a_space_before_it_is_a_name(self):
        for name in ("~a", "a~", "a b~"):
            with self.subTest(name):
                self.env["SPRING_ISOLATED"] = self.home + "/" + name
                self.blocked(self.home + "/" + name)

    def test_empty_variables_name_folders_at_the_root(self):
        with mock.patch.object(content_check.os.path, "isdir", return_value=True):
            self.assertEqual(content_check.default_folders({"HOME": "", "XDG_CONFIG_HOME": ""}),
                             ["/spring", "/.spring"])
            self.assertEqual(content_check.default_folders({"HOME": ""}), ["/.config/spring", "/.spring"])

    def test_unpacked_archive_folder(self):
        write(self.data + "/games/other.sdd/modinfo.lua", b"x")
        self.refused("unexpected archive, remove it: %s/games/other.sdd" % os.path.realpath(self.data))

    def test_linked_folders_are_read(self):
        other = self.wd + "-elsewhere"
        write(other + "/o.sdz", b"x")
        os.makedirs(self.data + "/games")
        os.symlink(other, self.data + "/games/link")
        os.symlink(self.data + "/games", other + "/back")  # a loop ends
        self.refused("unexpected archive")

    def test_files_that_are_no_archives(self):
        write(self.data + "/maps/map.sd7.md5.gz", b"x")
        self.accepted()

    def test_second_or_misplaced_pool(self):
        os.makedirs(self.wd + "/pool")
        self.refused("the pool/ folder must exist once")
        os.rmdir(self.wd + "/pool")
        os.rename(self.data + "/pool", self.wd + "/pool")
        self.refused("the pool/ folder must exist once")

    def test_linked_data_folder(self):
        view = self.wd + "-view"
        os.makedirs(view)
        for name in ("maps", "packages", "pool"):
            os.symlink(self.data + "/" + name, view + "/" + name)
        self.data = view
        self.accepted()

    def test_requested_names(self):
        self.refused("asks for game 'Game 2'", more=("--game", "Game 2", "--map", "Map"))
        self.refused("asks for map 'map'", more=("--game", "Game 1", "--map", "map"))

    def test_folder_not_found(self):
        self.refused("folder not found", more=("--data", self.wd + "/none"))

    def test_expected_file(self):
        good = self.expected
        bad = [(value, "need exactly the entries") for value in
               (None, [], {"game": good["game"]}, dict(good, extra=good["map"]))]
        bad.append((dict(good, map="x"), "needs exactly the texts"))
        for key, value, reason in (
                ("sha256", "A" * 64, "64 lower case hex"), ("sha256", "a" * 63, "64 lower case hex"),
                ("sha256", "", "needs exactly the texts"), ("name", 1, "needs exactly the texts"),
                ("extra", "x", "needs exactly the texts"), ("archive", "maps/../x.sd7", "must be a file"),
                ("archive", "/maps/map.sd7", "must be a file"), ("archive", "maps//map.sd7", "must be a file"),
                ("archive", "games/map.sd7", "must be a file"), ("archive", "maps/map.sdd", "must be a file")):
            bad.append((dict(good, map=dict(good["map"], **{key: value})), reason))
        for archive in ("packages/sub/game.sdp", "packages/a/b/game.sdp"):
            bad.append((dict(good, game=dict(good["game"], archive=archive)), "directly in packages/"))
        for expected, reason in bad:
            with self.subTest(expected=expected):
                self.save(expected)
                self.refused(reason)
        write(self.file, b"{")
        self.refused("not readable")

    def test_match_file_values(self):
        good = self.expected
        bad = [(dict(good, engine=value), "needs exactly the text version") for value in
               ({}, "2026.07.04", {"version": 2026}, {"version": "2026.07.04", "path": "x"})]
        bad += [(dict(good, engine={"version": value}), "version must look like NNNN.NN.NN")
                for value in ("", "2026.7.4", "2026.07.04\n", "2026.07.04;")]
        bad += [({k: good[k] for k in ("game", "map")}, "need exactly the entries")]
        for kind in ("game", "map"):
            for value in ("a;b", "a}", "$(x)", 'a"', "a\nb", "a ", " a", "x" * 81):
                bad.append((dict(good, **{kind: dict(good[kind], name=value)}), "name has characters"))
        for value, reason in (("maps/sub/map.sd7", "must lie directly in maps/"),
                              ("maps/a b.sd7", "file name has characters"), ("maps/a;b.sd7", "file name has"),
                              ("maps/-a.sd7", "file name has")):
            bad.append((dict(good, map=dict(good["map"], archive=value)), reason))
        for expected, reason in bad:
            with self.subTest(expected=expected):
                self.save(expected)
                self.refused(reason)
        text = json.dumps(good)
        for raw, reason in ((text[:-1] + ', "engine": {"version": "2026.07.04"}}', "a key appears twice"),
                            (text + " " * 65536, "file too large"), ("\ufeff" + text, "printable ASCII"),
                            ("[" * 60000, "not readable")):
            with self.subTest(reason=reason):
                write(self.file, raw.encode())
                self.refused(reason)

    def test_nested_package_is_refused_though_checksum_matches(self):
        # the engine would take the pool from packages/pool, the check from pool/
        os.makedirs(self.data + "/packages/sub")
        os.rename(self.data + "/packages/game.sdp", self.data + "/packages/sub/game.sdp")
        self.expected["game"]["archive"] = "packages/sub/game.sdp"
        self.save(self.expected)
        self.refused("must lie directly in packages/")

    def test_committed_expected_file_is_valid(self):
        path = os.path.join(os.path.dirname(content_check.__file__), "content.json")
        expected = content_check.load_expected(path)
        self.assertEqual((expected["game"]["name"], expected["map"]["name"], expected["engine"]["version"]),
                         ("Zero-K v1.14.10.3", "Red Comet", "2026.07.04"))


if __name__ == "__main__":
    unittest.main()
