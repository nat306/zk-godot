#!/usr/bin/env python3
"""Fills "other_maps" of a match file from a map list and the archives that really exist (ZKG-168).

  python3 -I launcher/map_list.py --content FILE --list FILE --maps DIR [--maps DIR ...] [--out FILE]

--list: JSON list of {"name": <name in the start script>, "file": <archive file name>}; launcher/matchmaker_maps.json
for Zero-K, another project passes its own. Checksums are computed from the files in the --maps folders only; a map
without a file is named as MISSING and left out. "other_maps" of --content is replaced, "game", "map" and "engine"
stay. Without --out nothing is written. Exit 0: done (missing maps included). Exit 1: refused, nothing written."""
import argparse
import hashlib
import json
import os
import sys

sys.path.append(os.path.dirname(os.path.abspath(__file__)))
import content_check  # noqa: E402


def load_list(path):
    try:
        with open(path, "rb") as f:
            data = f.read(content_check.MAX_MATCH + 1)
        if len(data) > content_check.MAX_MATCH:
            raise ValueError("file too large")
        rows = json.loads(data.decode("ascii"), object_pairs_hook=content_check.unique)
    except (OSError, ValueError, RecursionError) as error:
        raise content_check.Refused(["map list not readable: %s: %s" % (path, error)])
    # a file name with a folder would read an archive from outside the given folders
    if not isinstance(rows, list) or not all(
            isinstance(row, dict) and sorted(row) == ["file", "name"]
            and all(isinstance(value, str) for value in row.values())
            and "/" not in row["file"] and "\0" not in row["file"] for row in rows):
        raise content_check.Refused(['map list needs entries of exactly the texts "name" and "file" (no folders): %s'
                                     % path])
    return rows


def build(content, rows, folders):
    """(new match file data, names of the added maps, (name, file) of the missing ones)."""
    others, missing = [], []
    for row in rows:
        if row["name"] == content["map"]["name"]:
            continue
        paths = [os.path.join(folder, row["file"]) for folder in folders]
        try:
            sums = {content_check.sha256(path) for path in paths if os.path.isfile(path)}
        except OSError as error:
            raise content_check.Refused(["map archive not readable: %s" % error])
        if len(sums) > 1:
            raise content_check.Refused(["different files named %s in the map folders" % row["file"]])
        if sums:
            others.append({"name": row["name"], "archive": "maps/" + row["file"], "sha256": sums.pop()})
        else:
            missing.append((row["name"], row["file"]))
    new = {key: content[key] for key in ("game", "map")}
    if others:
        new["other_maps"] = others
    new["engine"] = content["engine"]
    return new, [entry["name"] for entry in others], missing


def write(path, data):
    """Writes the match file only if it passes the rules every reader applies; returns its checksum."""
    text = (json.dumps(data, indent=2) + "\n").encode()
    part = path + ".new"
    with open(part, "xb") as f:
        f.write(text)
    try:
        content_check.load_expected(part)
        os.replace(part, path)
    finally:
        if os.path.exists(part):
            os.remove(part)
    return hashlib.sha256(text).hexdigest()


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--content", required=True)
    parser.add_argument("--list", required=True)
    parser.add_argument("--maps", required=True, action="append")
    parser.add_argument("--out")
    a = parser.parse_args(argv)
    try:
        for folder in a.maps:
            if not os.path.isdir(folder):
                raise content_check.Refused(["folder not found: %s" % folder])
        new, added, missing = build(content_check.load_expected(a.content), load_list(a.list), a.maps)
        result = "written: %s CONTENT_SUM=%s" % (a.out, write(a.out, new)) if a.out else "nothing written"
    except (content_check.Refused, OSError) as error:
        print("MAP LIST REFUSED: %s" % error)
        return 1
    for name in added:
        print("ADDED: %s" % name)
    for name, file in missing:
        print("MISSING: %s (%s)" % (name, file))
    print("%d added, %d missing; %s" % (len(added), len(missing), result))
    return 0


if __name__ == "__main__":
    sys.exit(main())
