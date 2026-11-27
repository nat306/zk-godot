#!/usr/bin/env python3
"""Runs one Godot or engine command under the lock shared by all runs on a host.

Usage: python3 tools/zkg_run.py [--wait N] [--timeout M] [--long] -- <command> [args...]

Starts `flock -w N -E 75 <lock> timeout -k 5 M <command>`: waits blocking for the lock, the time limit applies to
the command only. When the command ends, times out or the wrapper gets SIGINT, SIGTERM or SIGHUP, every process
the run left behind is ended (Linux), so that none keeps the lock. Details: tests/README.md."""
import os, shutil, signal, subprocess, sys, time

SHARED_DIR = "/home/teamkit/tmp"  # shared host: one lock for all users and sessions, whatever their HOME
LOCK_NAME = "zkg-run.lock"
LOCK_VARIABLE = "ZKG_RUN_LOCK"
WAIT = 60
TIMEOUT = 105
FOREGROUND_LIMIT = 180  # without --long: wait + timeout stays below this
GRACE = 5  # seconds between SIGTERM and SIGKILL
EXIT_BUSY = 75  # lock not obtained within the waiting time
EXIT_WRAPPER = 125  # wrong call or missing tool, the command did not run
SIGNALS = (signal.SIGINT, signal.SIGTERM, signal.SIGHUP)


class Stopped(Exception):
    pass


def lock_path(environ=os.environ, shared_dir=SHARED_DIR):
    given = environ.get(LOCK_VARIABLE)
    if given:
        return given
    # Elsewhere /tmp, not TMPDIR or HOME: those differ between sessions, which would then not exclude each other.
    return os.path.join(shared_dir if os.path.isdir(shared_dir) else "/tmp", LOCK_NAME)


def parse(argv):
    """Returns (wait, timeout, command); raises ValueError with the reason."""
    if "--" not in argv:
        raise ValueError("the command must follow '--'")
    split = argv.index("--")
    options, command = list(argv[:split]), list(argv[split + 1:])
    values = {"--wait": WAIT, "--timeout": TIMEOUT}
    long_run = False
    while options:
        name = options.pop(0)
        if name == "--long":
            long_run = True
        elif name in values and options:
            text = options.pop(0)
            # 0 is refused: `flock -w 0` does not wait and `timeout 0` sets no limit.
            if not (text.isascii() and text.isdigit() and int(text) > 0):
                raise ValueError("%s needs a whole number of seconds of at least 1, not %r" % (name, text))
            values[name] = int(text)
        else:
            raise ValueError("unknown option or missing value: %s" % name)
    if not command or command[0].startswith("-"):
        raise ValueError("no command after '--'")
    total = values["--wait"] + values["--timeout"]
    if total >= FOREGROUND_LIMIT and not long_run:
        raise ValueError("wait + timeout is %d s, must be below %d s; longer runs belong in the background and need "
                         "--long" % (total, FOREGROUND_LIMIT))
    return values["--wait"], values["--timeout"], command


def become_subreaper():
    """Orphaned processes of the run become children of the wrapper and stay findable, even after setsid."""
    if sys.platform.startswith("linux"):
        import ctypes
        ctypes.CDLL(None).prctl(36, 1, 0, 0, 0)  # PR_SET_CHILD_SUBREAPER


def descendants():
    """Living processes below this one, from /proc (empty without /proc)."""
    children = {}
    for name in os.listdir("/proc") if os.path.isdir("/proc/self") else ():
        if not name.isdigit():
            continue
        try:
            with open("/proc/%s/stat" % name, "rb") as stream:
                state, parent = stream.read().rsplit(b")", 1)[1].split()[:2]
        except OSError:
            continue
        if state != b"Z":
            children.setdefault(int(parent), []).append(int(name))
    found, todo = [], [os.getpid()]
    while todo:
        below = children.get(todo.pop(), [])
        found += below
        todo += below
    return found


def end_descendants():
    for number, seconds in ((signal.SIGTERM, GRACE), (signal.SIGKILL, GRACE)):
        end = time.monotonic() + seconds
        signalled = set()
        while True:
            alive = descendants()
            if not alive:
                return
            for pid in alive:
                if pid not in signalled or number == signal.SIGKILL:
                    signalled.add(pid)
                    try:
                        os.kill(pid, number)
                    except (ProcessLookupError, PermissionError):
                        pass
            if time.monotonic() >= end:
                break
            time.sleep(0.05)
    print("zkg_run: processes still alive, the lock may stay held: %s" % descendants(), file=sys.stderr)


def stop(number, frame):
    for other in SIGNALS:
        signal.signal(other, signal.SIG_IGN)  # a second signal must not interrupt the clean-up
    raise Stopped(number)


def main(argv):
    if argv[:1] in (["-h"], ["--help"]):
        print(__doc__)
        return 0
    try:
        wait, limit, command = parse(argv)
        missing = [tool for tool in ("flock", "timeout") if not shutil.which(tool)]
        if missing:
            raise ValueError("not found on PATH: %s" % ", ".join(missing))
        lock = lock_path()
        if not os.path.isabs(lock):
            raise ValueError("%s must be an absolute path, not %r" % (LOCK_VARIABLE, lock))
    except ValueError as error:
        print("zkg_run: %s" % error, file=sys.stderr)
        return EXIT_WRAPPER
    become_subreaper()
    try:
        for number in SIGNALS:
            if number != signal.SIGHUP or signal.getsignal(number) != signal.SIG_IGN:  # keep `nohup` working
                signal.signal(number, stop)
        try:
            process = subprocess.Popen(["flock", "-w", str(wait), "-E", str(EXIT_BUSY), lock,
                                        "timeout", "-k", str(GRACE), str(limit)] + command)
            code = process.wait()
        finally:
            for number in SIGNALS:
                signal.signal(number, signal.SIG_IGN)
            end_descendants()
    except Stopped as stopped:
        return 128 + stopped.args[0]
    return code if code >= 0 else 128 - code


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
