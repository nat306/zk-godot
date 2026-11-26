#!/usr/bin/env python3
"""Mock-Szene mit Baustellen in mehreren Baustaenden fuer client/nanoframe_test.gd (--nano-shots).
Der Baustand steht fest, nichts laeuft weiter. Vorgabe-Port 47890 (nicht der Port des Spielfensters)."""
import argparse

import mock_bridge as mock

# Reihe vorn: Solar bei 3, 30, 60, 90 % und fertig; dahinter Fabrik, Mex, Radar, Einheiten, Gegner.
class Sites(mock.Skirmish):
    def scene(self):
        def site(uid, defid, vis, x, z, build=None, **extra):
            if build is not None:
                extra.update(build=build, hp=max(0.05, build))
            return mock.unit(uid, defid, vis, x, z, 77.0, **extra)
        # Radar und Aspis fehlen im Mock-Katalog.
        self.types["staticradar"] = dict(self.types["energysolar"], human="Radar Tower", footprint=[32, 32])
        self.types["shieldshield"] = dict(self.types["shieldraid"], human="Aspis")
        row = [site(201 + i, "energysolar", "own", 760 + i * 130, 3300, b)
               for i, b in enumerate([0.03, 0.3, 0.6, 0.9, None])]
        return row + [
            site(210, "factoryshield", "own", 820, 3120, 0.45),
            site(211, "factoryshield", "own", 1230, 3120),
            site(212, "staticmex", "own", 990, 3140, 0.5),
            site(213, "staticradar", "own", 1070, 3110, 0.7),
            site(214, "shieldraid", "own", 900, 3420, 0.5),
            site(215, "shieldraid", "own", 980, 3420),
            site(216, "shieldshield", "own", 1070, 3420, 0.6),
            site(217, "energysolar", "enemy", 1210, 3420, 0.5),
        ]

    def step(self, dist):
        pass

if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--port", type=int, default=47890)
    ap.add_argument("--frames", type=int, default=100000)
    ap.add_argument("--wait", type=float, default=60.0)
    a = ap.parse_args()
    mock.Skirmish = Sites
    mock.run(a.port, a.frames, 0.1, 0.0, "skirmish", None, a.wait, None, "won", False)
