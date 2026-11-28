"""Counterpart for tests/couple_run.py features: checks snapshot.features of the real bridge against the engine.
Applies the differences like the client and compares the result with the feature list the probe widget logs after
destroying units and after reclaiming one remain. Ends with the line "ZKGF done" of the probe."""
import argparse, json, re, socket, sys, time, os

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_protocol as tp


def infolog(path):
    try:
        with open(path, errors="replace") as f:
            return f.read()
    except OSError:
        return ""


def run(port, log, timeout):
    failures, items, messages, history = [], {}, [], []
    server = socket.socket()
    server.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    server.bind(("127.0.0.1", port))
    server.listen(1)
    server.settimeout(timeout)
    end, done, buf = time.monotonic() + timeout, None, b""
    conn, _ = server.accept()
    conn.settimeout(30)
    with conn:
        while time.monotonic() < end and (done is None or time.monotonic() < done):
            chunk = conn.recv(65536)
            if not chunk:
                break
            buf += chunk
            *lines, buf = buf.split(b"\n")
            for raw in lines:
                m = json.loads(raw)
                errors = tp.check(m, m.get("msg"))
                if errors:
                    failures.append(str(errors))
                f = m.get("features") if m["msg"] == "snapshot" else None
                if f is None:
                    continue
                if not messages and not f["full"]:
                    failures.append("first report is not full")
                if f["full"]:
                    items.clear()
                for i in f["remove"]:
                    if items.pop(i, None) is None:
                        failures.append("removed unknown id %d" % i)
                for e in f["add"]:
                    items[e[0]] = e[1]
                    history.append(e)
                messages.append(len(raw) + 1)
            if done is None and re.search(r"ZKGF (done|untestable)", infolog(log)):
                done = time.monotonic() + 3  # the last report may still be on its way
    text = infolog(log)
    for line in text.splitlines():
        if "ZKGF" in line:
            print(line)
    result = re.search(r"ZKGF done target=(\d+) gone=(\w+)", text)
    if not result:
        failures.append("probe did not finish")
    else:
        target = int(result.group(1))
        want = {int(i): n.rsplit(".", 1)[0] for i, n in re.findall(r"ZKGF end feature id=(\d+) model=(\S+)", text)}
        remains = {int(i) for i in re.findall(r"ZKGF destroyed feature id=(\d+)", text)} \
            - {int(i) for i in re.findall(r"ZKGF start feature id=(\d+)", text)}
        print("new remains after the destruction: %d, reported to the client: %s" % (
            len(remains), [e for e in history if e[0] in remains][:8]))
        if not remains:
            failures.append("untestable: the destruction left no feature")
        if not remains <= {e[0] for e in history}:
            failures.append("remains never reported: %s" % (remains - {e[0] for e in history}))
        if result.group(2) != "true":
            failures.append("untestable: target was not reclaimed")
        elif target in items:
            failures.append("reclaimed feature still known to the client")
        missing = {i: n for i, n in want.items() if items.get(i) not in (n, None) or i not in items}
        extra = {i: n for i, n in items.items() if i not in want}
        print("engine at the end: %d features, client: %d, missing %s, extra %s" % (len(want), len(items),
              missing, extra))
        if missing or extra:
            failures.append("client list differs from the engine")
    print("feature reports %d, bytes of their snapshot lines max %d" % (len(messages), max(messages, default=0)))
    for f in failures:
        print("FAIL", f)
    print("FAILURES %d" % len(failures))
    return 1 if failures else 0


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--port", type=int, default=47800)
    ap.add_argument("--infolog", required=True)
    ap.add_argument("--timeout", type=float, default=600)
    a = ap.parse_args()
    sys.exit(run(a.port, a.infolog, a.timeout))
