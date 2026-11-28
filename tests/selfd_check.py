#!/usr/bin/env python3
"""Judges the ZKGSD lines of tests/zkg_selfdprobe.lua (tests/couple_run.py selfd): does Stop cancel a running self
destruct through the Zero-K widget "Stop Self-D"? With --without-widget (counter run) it must not.
Exit 0 only for the expected result."""
import argparse, os, re, sys, time

WIDGET = "Stop Self-D"
LINE = re.compile(r"ZKGSD (\w+) unit=(\w+) alive=(\w+) selfd=(\S+)")


def judge(log):
    """Returns (verdict, detail): "works", "no effect", "broken" (widget removed) or "untestable"."""
    state = {(m, u): (alive == "true", value) for m, u, alive, value in LINE.findall(log)}
    removed = "Removed widget: " + WIDGET in log
    detail = "widget removed=%s; %s" % (removed, " ".join(
        "%s/%s=%s,%s" % (m, u, "alive" if v[0] else "dead", v[1]) for (m, u), v in sorted(state.items())))
    if removed:
        return "broken", detail

    def counting(moment, unit):
        alive, value = state.get((moment, unit), (False, "gone"))
        return alive and value not in ("nil", "0", "gone")

    ready = ("ZKGSD done" in log and counting("counting", "stopped") and counting("counting", "control")
             and not counting("idle_stop", "idle") and state.get(("end", "idle"), (False,))[0]
             and state.get(("end", "control"), (True,))[0] is False)
    if not ready:
        return "untestable", detail
    cancelled = state[("end", "stopped")][0] and not counting("after_stop", "stopped")
    return ("works" if cancelled else "no effect"), detail


def main():
    p = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    p.add_argument("--infolog", required=True)
    p.add_argument("--without-widget", action="store_true")
    p.add_argument("--wait", type=int, default=240)
    a = p.parse_args()
    end, log = time.monotonic() + a.wait, ""
    while time.monotonic() < end:
        if os.path.exists(a.infolog):
            with open(a.infolog, errors="replace") as f:
                log = f.read()
            if "ZKGSD done" in log:
                break
        time.sleep(1)
    verdict, detail = judge(log)
    loaded = re.search(r"Loaded widget:\s+" + WIDGET, log) is not None
    if not loaded:
        verdict = "untestable"
    print("RESULT stop_selfd: %s - widget loaded=%s; %s" % (verdict, loaded, detail), flush=True)
    return 0 if verdict == ("no effect" if a.without_widget else "works") else 1


if __name__ == "__main__":
    sys.exit(main())
