#!/usr/bin/env python3
"""Reads a Recoil demo file (.sdfz): where the recording ends, and builds a known-bad copy of it (first written for
ZKG-149; ZKG-156 uses it in tests/join_run.py).

  python3 -I tests/demo_file.py info IN
  python3 -I tests/demo_file.py checksum IN OUT --at F [F ...]   flip one bit in the recorded checksum of the first
                                                                  echo at frame >= F; OUT must not exist

Prints counts only, never player names or chat."""
import argparse, gzip, struct, sys, zlib

HEADER = "<16sii256s16sQ12i"
# demoStreamSize: the second int after unixTime
STREAM_SIZE_AT = struct.calcsize("<16sii256s16sQi")
KEYFRAME, NEWFRAME, SYNCRESPONSE = 1, 2, 33
LIMIT = 2**30


def load(path):
    """The parts of a demo; "complete" means the header states a stream size and exactly that much was readable."""
    try:
        with gzip.open(path, "rb") as f:
            raw = f.read(LIMIT + 1)
        if len(raw) > LIMIT:
            sys.exit("demo too large")
        header = struct.unpack_from(HEADER, raw, 0)
    except (OSError, EOFError, zlib.error, struct.error) as error:
        sys.exit("not a demo file: %s" % error)
    magic, version, header_size, script_size, stream_size = header[0], header[1], header[2], header[6], header[7]
    if magic.rstrip(b"\0") != b"spring demofile" or header_size < struct.calcsize(HEADER) or script_size < 0:
        sys.exit("not a demo file")
    begin = header_size + script_size
    end = begin + stream_size if stream_size > 0 else len(raw)
    chunks, at = [], begin
    while at + 8 <= min(end, len(raw)):
        stamp, length = struct.unpack_from("<fI", raw, at)
        if at + 8 + length > min(end, len(raw)):
            break
        chunks.append((stamp, raw[at + 8:at + 8 + length]))
        at += 8 + length
    return {"raw": raw, "version": version, "engine": header[3].split(b"\0")[0].decode("ascii", "replace"),
            "begin": begin, "stream": stream_size, "end": end, "complete": stream_size > 0 and at == end,
            "chunks": chunks}


def recorded(demo):
    """(last game frame, [(player, frame, checksum)]): frame packets count the frames, a key frame states its own."""
    frame, last, echoes = -1, -1, []
    for _, data in demo["chunks"]:
        if data and data[0] == NEWFRAME:
            frame += 1
        elif len(data) >= 5 and data[0] == KEYFRAME:
            frame = struct.unpack_from("<i", data, 1)[0]
        elif len(data) >= 10 and data[0] == SYNCRESPONSE:
            echoes.append(struct.unpack_from("<BiI", data, 1))
        last = max(last, frame)
    return last, echoes


def save(demo, chunks, path):
    stream = b"".join(struct.pack("<fI", stamp, len(data)) + data for stamp, data in chunks)
    raw = bytearray(demo["raw"][:demo["begin"]]) + stream + demo["raw"][demo["end"]:]
    if demo["stream"] > 0:
        struct.pack_into("<i", raw, STREAM_SIZE_AT, len(stream))
    with open(path, "xb") as f:
        f.write(gzip.compress(bytes(raw), mtime=0))


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("mode", choices=("info", "checksum"))
    parser.add_argument("input")
    parser.add_argument("output", nargs="?")
    parser.add_argument("--at", type=int, nargs="+")
    a = parser.parse_args()
    if a.mode == "checksum" and not (a.output and a.at):
        parser.error("checksum needs OUT and --at")
    demo = load(a.input)
    if a.mode == "info":
        last, echoes = recorded(demo)
        frames = [frame for _, frame, _ in echoes]
        print("engine %s, demo version %d, stream %s" % (demo["engine"], demo["version"],
              "complete" if demo["complete"] else "INCOMPLETE"))
        print("last frame %d, checksum echoes %d%s" % (last, len(echoes),
              " (frames %d to %d)" % (min(frames), max(frames)) if frames else ""))
        return
    wanted, chunks = sorted(a.at), list(demo["chunks"])
    for i, (stamp, data) in enumerate(chunks):
        if wanted and len(data) >= 10 and data[0] == SYNCRESPONSE:
            player, frame, checksum = struct.unpack_from("<BiI", data, 1)
            if frame >= wanted[0]:
                chunks[i] = (stamp, data[:6] + struct.pack("<I", checksum ^ 1) + data[10:])
                print("frame %d player %d checksum %x -> %x" % (frame, player, checksum, checksum ^ 1))
                wanted.pop(0)
    if wanted:
        sys.exit("no echo at or after frame %s" % wanted)
    save(demo, chunks, a.output)


if __name__ == "__main__":
    main()
