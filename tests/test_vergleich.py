#!/usr/bin/env python3
"""Vergleichsaufnahme (ZKG-62): die erzeugten Dateien passen zu mock_bridge.py und shots.gd."""
import os, sys, unittest
sys.dont_write_bytecode = True
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "tools", "vergleich"))
import szene

class Szene(unittest.TestCase):
    def test_erzeugte_dateien_aktuell(self):
        for name, text in szene.files().items():
            with open(os.path.join(szene.HERE, name), encoding="utf-8") as f:
                self.assertEqual(f.read(), text, name + ": python3 tools/vergleich/szene.py ausfuehren")

    def test_inhalt(self):
        s = szene.scene()
        self.assertEqual(len(s["units"]), 39)  # 40 der Showcase-Szene ohne den Radarpunkt
        raid = next(u for u in s["units"] if u["id"] == 101)
        self.assertEqual((raid["defid"], raid["team"], raid["x"], raid["z"]), ("shieldraid", 0, 898.0, 3314.0))
        names = [v["name"] for v in s["views"]]
        self.assertEqual((len(names), len(set(names))), (30, 30))  # 7 feste Kameras, 23 Nahaufnahmen
        self.assertEqual(s["views"][0]["eye"], [611.7, 415.2, 1952.8])
        defs = {u["defid"] for u in s["units"]}
        self.assertEqual([v["close"] for v in s["views"] if "close" in v and v["close"] not in defs], [])

if __name__ == "__main__":
    unittest.main()
