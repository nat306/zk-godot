#!/usr/bin/env python3
"""Erzeugt Szenendatei und Startskript der Aufnahme aus den Quellen des Clients: Einheiten aus
tests/mock_bridge.py (Showcase), Kameras aus client/shots.gd. Ausgabe: tools/vergleich/zkg_szene.lua, script.txt."""
import json, os, re, sys

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, os.path.join(REPO, "tests"))
sys.dont_write_bytecode = True
import mock_bridge

TEAMS = {"own": 0, "ally": 1, "enemy": 2}
CLOSE_FACTOR, CLOSE_PITCH = 3.4, 20.0

def scene():
    gd = open(os.path.join(REPO, "client", "shots.gd"), encoding="utf-8").read()
    vec = r"Vector3\(([-\d.]+), ([-\d.]+), ([-\d.]+)\)"
    views = [{"name": m[0], "eye": [float(x) for x in m[1:4]], "target": [float(x) for x in m[4:7]]}
             for m in re.findall(r'"([^"]+)": \[%s, %s\]' % (vec, vec), gd)]
    close = re.findall(r'"(\w+)"', re.search(r"const CLOSE := \[(.*?)\]", gd, re.S).group(1))
    views += [{"name": "n-" + d, "close": d, "factor": CLOSE_FACTOR, "pitch": CLOSE_PITCH,
               "turn": -60.0 if d == "energysolar" else 30.0} for d in close]
    show = mock_bridge.Showcase()
    # Der Radarpunkt hat keinen Einheitentyp und laesst sich nicht per Cheat erzeugen.
    units = [{"id": u["id"], "defid": u["defid"], "team": TEAMS[u["visibility"]], "visibility": u["visibility"],
              "x": float(u["pos"][0]), "z": float(u["pos"][2])}
             for u in show.units.values() if u["visibility"] in TEAMS]
    return {"map": "Red Comet", "fov": 45.0, "quit": True, "units": units, "views": views}

def lua(v):
    if isinstance(v, dict):
        return "{" + ", ".join("%s = %s" % (k, lua(x)) for k, x in v.items()) + "}"
    if isinstance(v, list):
        return "{" + ",\n  ".join(map(lua, v)) + "}" if v and isinstance(v[0], dict) else "{" + ", ".join(map(lua, v)) + "}"
    return "true" if v is True else "false" if v is False else json.dumps(v)

def start_script(port=8453):
    teams = [(0, 0, "0.2 0.5 1", 5600, 400), (1, 0, "0.2 0.85 0.35", 5600, 700), (2, 1, "1 0.25 0.2", 5600, 1000)]
    out = ["[GAME]", "{", "  GameType=zk:stable;", "  MapName=Red Comet;", "  IsHost=1;", "  HostIP=127.0.0.1;",
           "  HostPort=%d;" % port, "  MyPlayerName=Aufnahme;", "  StartPosType=3;",
           "  [PLAYER0] { Name=Aufnahme; Team=0; Spectator=0; }"]
    for ai, team in enumerate((1, 2)):
        out.append("  [AI%d] { Name=Leer%d; ShortName=NullAI; Team=%d; Host=0; }" % (ai, team, team))
    for team, ally, color, x, z in teams:
        out.append("  [TEAM%d] { TeamLeader=0; AllyTeam=%d; RgbColor=%s; Side=Cybernetic; StartPosX=%d; StartPosZ=%d; }"
                   % (team, ally, color, x, z))
    out += ["  [ALLYTEAM0] { NumAllies=0; }", "  [ALLYTEAM1] { NumAllies=0; }", "}"]
    return "\n".join(out) + "\n"

def files():
    head = "-- Erzeugt von tools/vergleich/szene.py, nicht von Hand aendern.\n"
    return {"zkg_szene.lua": head + "return " + lua(scene()) + "\n", "script.txt": start_script()}

if __name__ == "__main__":
    for name, text in files().items():
        with open(os.path.join(HERE, name), "w", encoding="utf-8", newline="\n") as f:
            f.write(text)
        print(name, len(text))
