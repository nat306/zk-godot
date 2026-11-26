#!/usr/bin/env python3
"""ZKG-71: ein Messlauf mit zkg_probe.lua (Linux).
  python3 -B tests/probe/run.py window|headless --engine <Ordner> --data <Datenordner> --out <neuer Ordner> [--libs <Pfade>]
window startet die volle Engine auf eigenem Xvfb (Software-GL) und blendet das Fenster in der Phase 'minimiert' aus
(XUnmapWindow, kein Fenstermanager). headless haengt die Phase 'kick' an (Layout von Hand anstossen)."""
import argparse, ctypes as C, fcntl, os, shutil, subprocess, sys, time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(HERE))
from couple_run import AIS, SCRIPT, meminfo, rss  # noqa: E402

class Attr(C.Structure):  # XWindowAttributes, nur die ersten Felder werden gelesen
    _fields_ = [("x", C.c_int), ("y", C.c_int), ("width", C.c_int), ("height", C.c_int), ("pad", C.c_int * 19),
                ("map_state", C.c_int), ("rest", C.c_char * 128)]

class X:
    def __init__(self, display):
        x = self.x = C.CDLL("libX11.so.6")
        x.XOpenDisplay.restype = C.c_void_p
        x.XOpenDisplay.argtypes = [C.c_char_p]
        x.XDefaultRootWindow.restype = C.c_ulong
        x.XDefaultRootWindow.argtypes = [C.c_void_p]
        x.XQueryTree.argtypes = [C.c_void_p, C.c_ulong] + [C.c_void_p] * 4
        x.XGetWindowAttributes.argtypes = [C.c_void_p, C.c_ulong, C.c_void_p]
        for f in (x.XUnmapWindow, x.XMapWindow):
            f.argtypes = [C.c_void_p, C.c_ulong]
        x.XSync.argtypes = [C.c_void_p, C.c_int]
        x.XFree.argtypes = [C.c_void_p]
        self.d = x.XOpenDisplay(display.encode())
        assert self.d, "kein Display"

    def attr(self, w):
        a = Attr()
        self.x.XGetWindowAttributes(self.d, w, C.byref(a))
        return a

    def window(self):
        """Groesstes sichtbares Fenster direkt unter der Wurzel."""
        root, parent, n = C.c_ulong(), C.c_ulong(), C.c_uint()
        kids = C.POINTER(C.c_ulong)()
        self.x.XQueryTree(self.d, self.x.XDefaultRootWindow(self.d), C.byref(root), C.byref(parent), C.byref(kids),
                          C.byref(n))
        found = [(a.width * a.height, w) for w in (kids[i] for i in range(n.value)) for a in [self.attr(w)]
                 if a.map_state == 2]
        if kids:
            self.x.XFree(kids)
        return max(found)[1] if found else None

    def show(self, w, visible):
        (self.x.XMapWindow if visible else self.x.XUnmapWindow)(self.d, w)
        self.x.XSync(self.d, 0)
        time.sleep(0.5)
        return self.attr(w).map_state

def main():
    p = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    p.add_argument("mode", choices=("window", "headless"))
    p.add_argument("--engine", required=True)
    p.add_argument("--data", required=True)
    p.add_argument("--out", required=True)
    p.add_argument("--libs", default="")
    p.add_argument("--lock", default="")
    p.add_argument("--timeout", type=int, default=600)
    a = p.parse_args()
    lock = None
    if a.lock:
        lock = open(a.lock, "a")
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    if subprocess.run(["pgrep", "-x", "spring|spring-headless|spring-dedicate|Godot_v4.7.2-st"],
                      stdout=subprocess.DEVNULL).returncode == 0:
        sys.exit("fremder Engine- oder Godot-Lauf aktiv")
    if meminfo("MemAvailable") < 4500:
        sys.exit("zu wenig RAM: %d MB verfuegbar" % meminfo("MemAvailable"))
    out = os.path.abspath(a.out)
    w = os.path.join(out, "wd")
    os.makedirs(os.path.join(w, "LuaUI", "Widgets"))
    os.makedirs(os.path.join(w, "LuaUI", "Config"))
    for name in ("zkg_probe.lua", "zkg_probe_driver.lua"):
        shutil.copy(os.path.join(HERE, name), os.path.join(w, "LuaUI", "Widgets"))
    with open(os.path.join(w, "LuaUI", "Config", "ZK_data.lua"), "w") as f:
        f.write('return { ["Local Widgets Config"] = { useLocalWidgets = true, useLocalWidgetsFirst = true } }\n')
    with open(os.path.join(w, "springsettings.cfg"), "w") as f:
        f.write("LogFlushLevel = 0\nFullscreen = 0\nXResolution = 1280\nYResolution = 720\n"
                "XResolutionWindowed = 1280\nYResolutionWindowed = 720\nVSync = 0\nShadows = 0\nMSAALevel = 0\n"
                "Water = 0\nSound = 0\nsnd_volmaster = 0\n")
    if a.mode == "headless":
        open(os.path.join(w, "zkg_kick.flag"), "w").close()
    with open(os.path.join(w, "script.txt"), "w") as f:
        f.write(SCRIPT % AIS["CircuitAI"])
    env = dict(os.environ, SPRING_DATADIR=w + ":" + os.path.abspath(a.data) + ":" + os.path.abspath(a.engine))
    if a.libs:
        env["LD_LIBRARY_PATH"] = a.libs
    binary = "spring" if a.mode == "window" else "spring-headless"
    xvfb = engine = x = win = None
    peak, low, hidden, shown = 0, meminfo("MemAvailable"), False, False
    start = time.monotonic()
    with open(os.path.join(out, "engine.log"), "w") as el, open(os.path.join(out, "ram.txt"), "w") as ram:
        ram.write("vorher MemAvailable_MB=%d SwapFree_MB=%d\n" % (low, meminfo("SwapFree")))
        try:
            if a.mode == "window":
                r, wfd = os.pipe()
                xvfb = subprocess.Popen(["Xvfb", "-displayfd", str(wfd), "-screen", "0", "1280x720x24", "-nolisten",
                                         "tcp"], pass_fds=(wfd,), stdout=el, stderr=subprocess.STDOUT)
                os.close(wfd)
                display = ":" + os.read(r, 16).decode().strip()
                env.update(DISPLAY=display, LIBGL_ALWAYS_SOFTWARE="1", SDL_AUDIODRIVER="dummy", ALSOFT_DRIVERS="null",
                           SDL_VIDEODRIVER="x11")
                env.pop("WAYLAND_DISPLAY", None)
                x = X(display)
            engine = subprocess.Popen(["nice", "-n", "5", os.path.join(os.path.abspath(a.engine), binary),
                                       "--write-dir", w, "--config", os.path.join(w, "springsettings.cfg"),
                                       os.path.join(w, "script.txt")], cwd=w, env=env, stdout=el,
                                      stderr=subprocess.STDOUT)
            while engine.poll() is None and time.monotonic() - start < a.timeout:
                free, size = meminfo("MemAvailable"), rss(engine.pid)
                low, peak = min(low, free), max(peak, size)
                ram.write("t=%d engine_MB=%d MemAvailable_MB=%d SwapFree_MB=%d\n" % (
                    time.monotonic() - start, size, free, meminfo("SwapFree")))
                ram.flush()
                if free < 350:
                    ram.write("ABBRUCH: Speicher knapp\n")
                    break
                info = os.path.join(w, "infolog.txt")
                if x and os.path.exists(info):
                    with open(info, errors="replace") as f:
                        log = f.read()
                    if not hidden and "ZKGPROBE PHASE minimiert" in log:
                        win = x.window()
                        ram.write("t=%d ausgeblendet win=%s map_state=%s\n" % (
                            time.monotonic() - start, win, win and x.show(win, False)))
                        hidden = True
                    if win and not shown and "ZKGPROBE PHASE wieder" in log:
                        ram.write("t=%d eingeblendet map_state=%s\n" % (time.monotonic() - start, x.show(win, True)))
                        shown = True
                time.sleep(1)
        finally:
            for process in (engine, xvfb):  # nur die eigenen Prozesse
                if process and process.poll() is None:
                    process.terminate()
                    try:
                        process.wait(20)
                    except subprocess.TimeoutExpired:
                        process.kill()
                        process.wait()
            ram.write("Spitze engine_MB=%d, MemAvailable minimal %d MB\n" % (peak, low))
    for name in ("infolog.txt", "zkg_probe.jsonl"):
        if os.path.exists(os.path.join(w, name)):
            shutil.copy(os.path.join(w, name), out)
    done = os.path.exists(os.path.join(out, "infolog.txt")) and "ZKGPROBE ENDE" in open(
        os.path.join(out, "infolog.txt"), errors="replace").read()
    print("Engine-Exit %s, alle Phasen %s, Dauer %d s" % (engine and engine.returncode, done, time.monotonic() - start))
    return 0 if done else 1

if __name__ == "__main__":
    sys.exit(main())
