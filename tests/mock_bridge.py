#!/usr/bin/env python3
"""Mock der Bridge: verbindet zu 127.0.0.1:PORT, sendet hello und Frames (Zeilen-JSON)."""
import argparse, json, socket, time

def line(obj):
    return (json.dumps(obj, separators=(",", ":")) + "\n").encode()

def run(port, frames, interval):
    with socket.create_connection(("127.0.0.1", port), timeout=5) as s:
        s.sendall(line({"protocol_version": 0, "msg": "hello", "protocol": 0,
                        "engine": "Recoil-mock", "game": "Zero-K", "map": "Mock Map"}))
        for f in range(frames):
            s.sendall(line({"protocol_version": 0, "msg": "status",
                            "text": "frame %d" % (f * 30), "frame": f * 30}))
            time.sleep(interval)

if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--port", type=int, default=47800)
    ap.add_argument("--frames", type=int, default=3)
    ap.add_argument("--interval", type=float, default=1.0)
    a = ap.parse_args()
    run(a.port, a.frames, a.interval)
