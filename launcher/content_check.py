#!/usr/bin/env python3
"""Compares the game and map archive with the expected checksums before a headless engine is started (ZKG-159).

The engine does not refuse a differing game archive: it warns and goes on (ZKG-156), so the launcher must.

  python3 -I launcher/content_check.py --expected FILE --engine DIR --data DIR [--data DIR ...]
      [--game NAME] [--map NAME]

Name the engine folder, the engine's write folder and every folder of its SPRING_DATADIR. The folders the engine
adds from its environment are added by the check, so run it with the environment the engine will get. --game and --map
are the names the match asks for; when given, they must be the ones in the expected file.
Exit 0: "CONTENT OK" lines. Exit 1: "CONTENT REFUSED" lines, do not start the engine. Exit 2: wrong call.
Rules and limits: launcher/README.md."""
import argparse, gzip, hashlib, json, os, pwd, re, struct, sys, zlib

KINDS = ("game", "map")
PLACES = {"game": ("packages/", ".sdp"), "map": ("maps/", (".sd7", ".sdz"))}
# The values of the match file reach file paths, the engine's start script and the Mac start file, so only these
# characters pass. launcher/macos/zkg-spiel.command applies the same rules (MATCH_PL).
NAME = r"[A-Za-z0-9](?:[A-Za-z0-9 ._+()-]{0,78}[A-Za-z0-9._+()-])?"
FILE = r"[A-Za-z0-9][A-Za-z0-9._-]{0,99}"  # of an archive, ending included
VERSION = r"[0-9]{4}\.[0-9]{2}\.[0-9]{2}"
MAX_MATCH = 64 * 1024
MAX_OTHER_MAPS = 63  # further maps a launcher may offer besides "map"
SCANNED = ("base", "games", "maps", "packages")  # folders of a data folder in which the engine looks for archives
ARCHIVES = (".sd7", ".sdz", ".sdp")  # and folders ending in ".sdd"
MAX_INDEX = 16 * 1024 * 1024  # unpacked size of a package index
BLOCK = 1 << 20
ETC_DATADIR = "/etc/spring/datadir"  # data folders of the whole host, one or several (":") per line
REWRITTEN = "$`\"'\\*?["  # the engine expands folder names like a shell


class Refused(Exception):
    """The reasons why the engine must not be started, one text each."""

    def __init__(self, reasons):
        super().__init__("\n".join(reasons))
        self.reasons = list(reasons)


def unique(pairs):
    entry = dict(pairs)
    if len(entry) != len(pairs):
        raise ValueError("a key appears twice")
    return entry


def load_expected(path):
    """The match file: {"game" and "map": {"name", "archive", "sha256"}, "engine": {"version"}}, optionally
    "other_maps": [further map entries a launcher may offer instead of "map"]; checked strictly."""
    try:
        with open(path, "rb") as f:
            data = f.read(MAX_MATCH + 1)
        if len(data) > MAX_MATCH:
            raise ValueError("file too large")
        if re.search(rb"[^\t\n\r -~]", data):
            raise ValueError("only printable ASCII is allowed")
        expected = json.loads(data.decode("ascii"), object_pairs_hook=unique)
    except (OSError, ValueError, RecursionError) as error:
        raise Refused(["expected checksums not readable: %s: %s" % (path, error)])
    if not isinstance(expected, dict) or sorted(set(expected) - {"other_maps"}) != sorted(KINDS + ("engine",)):
        raise Refused(["expected checksums need exactly the entries game, map and engine (optional: other_maps): %s"
                       % path])
    others = expected.get("other_maps", [])
    if "other_maps" in expected and (not isinstance(others, list) or not 0 < len(others) <= MAX_OTHER_MAPS):
        raise Refused(["expected other_maps must be a list of 1 to %d map entries" % MAX_OTHER_MAPS])
    for kind, entry in [(kind, expected[kind]) for kind in KINDS] + [("map", entry) for entry in others]:
        if not isinstance(entry, dict) or sorted(entry) != ["archive", "name", "sha256"] \
                or not all(isinstance(value, str) and value for value in entry.values()):
            raise Refused(["expected %s needs exactly the texts name, archive and sha256" % kind])
        if not re.fullmatch(NAME, entry["name"]):
            raise Refused(["expected %s name has characters that are not allowed: %r" % (kind, entry["name"])])
        folder, endings = PLACES[kind]
        parts = entry["archive"].split("/")
        if not entry["archive"].startswith(folder) or not entry["archive"].endswith(endings) \
                or any(part in ("", ".", "..") for part in parts):
            raise Refused(["expected %s archive must be a file %s...%s, not %r"
                           % (kind, folder, " or ".join([endings] if isinstance(endings, str) else endings),
                              entry["archive"])])
        if len(parts) != 2:  # the engine takes pool/ from beside the folder of the index
            raise Refused(["expected %s archive must lie directly in %s, not %r" % (kind, folder, entry["archive"])])
        if not re.fullmatch(FILE, parts[1]):
            raise Refused(["expected %s archive file name has characters that are not allowed: %r" % (kind, parts[1])])
        if not re.fullmatch("[0-9a-f]{64}", entry["sha256"]):
            raise Refused(["expected %s sha256 must be 64 lower case hex digits" % kind])
    # a name picks one entry; file names count without case, as on the usual Mac file system
    for key, same in (("name", str), ("archive", str.lower)):
        values = [same(entry[key]) for entry in maps(expected)]
        if len(set(values)) != len(values):
            raise Refused(["expected maps need different %ss" % key])
    engine = expected["engine"]
    if not isinstance(engine, dict) or list(engine) != ["version"] or not isinstance(engine["version"], str):
        raise Refused(["expected engine needs exactly the text version"])
    if not re.fullmatch(VERSION, engine["version"]):
        raise Refused(["expected engine version must look like NNNN.NN.NN, not %r" % engine["version"]])
    return expected


def maps(expected):
    """Every map entry of a match file, the default "map" first."""
    return [expected["map"]] + expected.get("other_maps", [])


def sha256(path):
    digest = hashlib.sha256()
    with open(path, "rb") as f:
        for block in iter(lambda: f.read(BLOCK), b""):
            digest.update(block)
    return digest.hexdigest()


def archives(root):
    """Paths below root, with "/", of every archive the engine could find there."""
    found, visited = [], set()

    def failed(error):
        raise Refused(["folder not readable: %s: %s" % (error.filename, error.strerror)])

    for top in SCANNED:
        start = os.path.join(root, top)
        if not os.path.lexists(start):
            continue
        if not os.path.isdir(start):
            failed(OSError(0, "not a folder", start))
        for folder, folders, files in os.walk(start, onerror=failed, followlinks=True):
            real = os.path.realpath(folder)
            if real in visited:  # a link back to a folder already read
                folders[:] = []
                continue
            visited.add(real)
            unpacked = [name for name in folders if name.lower().endswith(".sdd")]
            folders[:] = sorted(name for name in folders if name not in unpacked)
            for name in unpacked + [name for name in files if name.lower().endswith(ARCHIVES)]:
                found.append(os.path.relpath(os.path.join(folder, name), root).replace(os.sep, "/"))
    return sorted(found)


def default_folders(env):
    """The folders an engine started with the environment env reads besides those the launcher names (Linux).

    As in the engine's DataDirLocater: the folder in SPRING_ISOLATED alone if that is set, else
    $XDG_CONFIG_HOME/spring (~/.config/spring if unset), ~/.spring and the folders in ETC_DATADIR. Only existing
    folders are returned. Raises Refused for a name the engine would read differently than it is written."""
    if "SPRING_ISOLATED" in env:
        named = [("SPRING_ISOLATED", env["SPRING_ISOLATED"])] if env["SPRING_ISOLATED"] else []
    else:
        home = env["HOME"] if "HOME" in env else pwd.getpwuid(os.getuid()).pw_dir
        config = env.get("XDG_CONFIG_HOME", home + "/.config")
        named = [("XDG_CONFIG_HOME or HOME", config + "/spring"), ("HOME", home + "/.spring")]
        try:
            with open(ETC_DATADIR, encoding="utf-8", errors="surrogateescape", newline="") as f:
                lines = f.read().split("\n")
        except FileNotFoundError:
            lines = []
        except OSError as error:
            raise Refused(["data folder list not readable: %s: %s" % (ETC_DATADIR, error.strerror)])
        named += [(ETC_DATADIR, part) for line in lines if line.strip(" \t") for part in line.split(":") if part]
    for source, folder in named:
        # ":" splits one name into several folders; "~" after a space starts a word the engine replaces
        if not folder.startswith("/") or any(c in REWRITTEN + ":" for c in folder) or " ~" in folder \
                or folder != " ".join(folder.split()):
            raise Refused(["folder from %s cannot be checked, the engine would not read it as written: %r"
                           % (source, folder)])
    return [folder for _, folder in named if os.path.isdir(folder)]


def package_entries(path):
    """(file name, md5, size) of every file a package index (.sdp) lists."""
    with gzip.open(path) as f:
        data = f.read(MAX_INDEX + 1)
    if len(data) > MAX_INDEX:
        raise ValueError("package index too large")
    entries, i = [], 0
    while i < len(data):
        end = i + 1 + data[i]
        if end + 24 > len(data):
            raise ValueError("package index cut off")
        entries.append((data[i + 1:end].decode("utf-8", "replace"), data[end:end + 16].hex(),
                        struct.unpack(">I", data[end + 20:end + 24])[0]))
        i = end + 24
    if not entries:
        raise ValueError("package index lists no file")
    return entries


def pool_faults(root, entries, limit=3):
    """Files of a package whose content in the pool is missing or not the one the index names."""
    faults = []
    for name, md5, size in entries:
        path = os.path.join(root, "pool", md5[:2], md5[2:] + ".gz")
        digest, length = hashlib.md5(), 0
        try:
            with gzip.open(path) as f:
                while length <= size:
                    block = f.read(BLOCK)
                    if not block:
                        break
                    digest.update(block)
                    length += len(block)
        except (OSError, EOFError, zlib.error) as error:
            faults.append("%r: pool file %s not readable (%s)" % (name, path, type(error).__name__))
        else:
            if length != size or digest.hexdigest() != md5:
                faults.append("%r: pool file %s has other content" % (name, path))
        if len(faults) == limit:
            break
    return faults


def check(expected, engine, data, game=None, map_name=None, *, env):
    """Returns one line per accepted archive; raises Refused with every reason found.

    expected: as load_expected() returns it. data: the engine's write folder and the folders of its SPRING_DATADIR.
    env: the environment the engine will get; the folders it adds from it are checked too (default_folders).
    The base/ folder of the engine folder belongs to the engine and is not checked.
    map_name may be the name of any map entry of the file; that one is then expected instead of "map"."""
    chosen = next((entry for entry in maps(expected) if entry["name"] == map_name), expected["map"])
    expected = dict(expected, map=chosen)
    reasons = ["the match asks for %s %r, the expected checksums are for %r" % (kind, asked, expected[kind]["name"])
               for kind, asked in zip(KINDS, (game, map_name)) if asked is not None and asked != expected[kind]["name"]]
    engine = os.path.realpath(engine)
    roots = []
    for folder in list(data) + default_folders(env) + [engine]:
        if not os.path.isdir(folder):
            reasons.append("folder not found: %s" % folder)
        elif os.path.realpath(folder) not in roots:
            roots.append(os.path.realpath(folder))
    found = {kind: [] for kind in KINDS}
    pools = [root for root in roots if os.path.lexists(os.path.join(root, "pool"))]
    for root in roots:
        for archive in archives(root):
            kind = next((kind for kind in KINDS if expected[kind]["archive"] == archive), None)
            if kind:
                found[kind].append(root)
            elif not (root == engine and archive.startswith("base/")):
                # it could carry the name of the game or map, and the engine would choose between the two
                reasons.append("unexpected archive, remove it: %s" % os.path.join(root, archive))
    accepted = []
    for kind in KINDS:
        entry, places = expected[kind], found[kind]
        label = "%s %r" % (kind, entry["name"])
        if len(places) != 1:
            reasons.append("%s: archive %s %s" % (label, entry["archive"], "is missing" if not places else
                                                  "exists in more than one folder: %s" % ", ".join(places)))
            continue
        path = os.path.join(places[0], entry["archive"])
        try:
            actual = sha256(path)
            if actual != entry["sha256"]:
                reasons.append("%s: checksum of %s differs: expected sha256 %s, found %s"
                               % (label, path, entry["sha256"], actual))
                continue
            if path.endswith(".sdp"):
                if pools != places:
                    reasons.append("%s: the pool/ folder must exist once, next to packages/ in %s; found in: %s"
                                   % (label, places[0], ", ".join(pools) or "no folder"))
                    continue
                entries = package_entries(path)
                faults = pool_faults(places[0], entries)
                if faults:
                    reasons.extend("%s: content differs: %s" % (label, fault) for fault in faults)
                    continue
                label += " (%d pool files verified)" % len(entries)
        except (OSError, EOFError, ValueError, zlib.error) as error:
            reasons.append("%s: archive %s not readable: %s" % (label, path, error))
            continue
        accepted.append("%s: %s sha256 %s" % (label, path, actual))
    if reasons:
        raise Refused(reasons)
    return accepted


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--expected", required=True)
    parser.add_argument("--engine", required=True)
    parser.add_argument("--data", required=True, action="append")
    parser.add_argument("--game")
    parser.add_argument("--map")
    a = parser.parse_args(argv)
    try:
        lines = check(load_expected(a.expected), a.engine, a.data, a.game, a.map, env=os.environ)
    except Refused as refused:
        for reason in refused.reasons:
            print("CONTENT REFUSED: %s" % reason)
        print("The engine must not be started. Restore the expected game and map files.")
        return 1
    for line in lines:
        print("CONTENT OK: %s" % line)
    return 0


if __name__ == "__main__":
    sys.exit(main())
