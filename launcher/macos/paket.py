#!/usr/bin/env python3
"""Linux: baut das Auslieferungspaket fuer zkg-spiel.command (ZKG-57).

Aufruf: paket.py <neuer Ausgabeordner> [--rev HEAD] [--installiert <Ordner branch/ aus zkg-bundle.sh>]

Inhalt des Archivs: zkg-spiel.command (aus --rev) und programm/ (3D-Client, Widget, Asset-Liste und Icons aus dem
fest gebundenen Commit STAND) samt paket.sha256 und daten.sha256. Die grossen Grafikdaten sind nicht im Archiv:
sie liegen unveraendert im installierten Testaufbau und sind ueber daten.sha256 gebunden. Das Archiv ist
reproduzierbar. Bricht ab, wenn die Startdatei eine andere Dateiliste bindet.
"""
import argparse
import gzip
import hashlib
import io
import os
import re
import subprocess
import sys
import tarfile

REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
STAND = "7ade93731c6d9ef7cc395be5da07e3e1172bd030"
# Build pictures, command icons and the license notice of the package (manifest.json "icons"). The installed test
# setup does not have them, so they travel in the archive and not through DATEN (which must match that setup).
ICONS = tuple("assets-extern/original/zero-k-v1.14.10.3/" + p for p in ("unitpics", "luaui/images/commands", "legal.txt"))
PROGRAMM = ("client", "bridge/recoil/zkg_bridge.lua", "assets-extern/.gdignore", "assets-extern/HERKUNFT.csv",
            "assets-extern/README.md", "assets-extern/manifest.json") + ICONS
DATEN = ("assets-extern/abgeleitet", "assets-extern/original/maps")
START = "launcher/macos/zkg-spiel.command"
ANLEITUNG = "launcher/macos/README.md"
ARCHIV = "zkg-spiel-paket.tar.gz"
NAME = re.compile(r"[A-Za-z0-9._/-]+")


class Fehler(Exception):
    pass


def sha(data):
    return hashlib.sha256(data).hexdigest()


def git(repo, *args):
    return subprocess.run(["git", "-C", repo] + list(args), check=True, capture_output=True).stdout


def dateien(repo, rev, pfade):
    """{Pfad: Inhalt} aller Dateien unter pfade im Commit rev; nur normale Dateien mit einfachen Namen."""
    out = {}
    with tarfile.open(fileobj=io.BytesIO(git(repo, "archive", rev, "--", *pfade))) as t:
        for m in t:
            if m.isdir():
                continue
            if not m.isfile() or not NAME.fullmatch(m.name) or ".." in m.name.split("/"):
                raise Fehler("unzulaessiger Eintrag: %r" % m.name)
            out[m.name] = t.extractfile(m).read()
    return out


def liste(files):
    return "".join("%s  %s\n" % (sha(files[n]), n) for n in sorted(files)).encode()


def programm(repo):
    """Inhalt von programm/ samt Listen."""
    files = dateien(repo, STAND, PROGRAMM)
    daten = {n[len("assets-extern/"):]: v for n, v in dateien(repo, STAND, DATEN).items()}
    files["daten.sha256"] = liste(daten)
    files["paket.sha256"] = liste(files)
    return files


def archiv(entries):
    """Reproduzierbares tar.gz aus {Pfad: Inhalt}."""
    ordner = set()
    for n in entries:
        teile = n.split("/")[:-1]
        ordner.update("/".join(teile[:i + 1]) for i in range(len(teile)))
    buf = io.BytesIO()
    with gzip.GzipFile(filename="", mode="wb", fileobj=buf, mtime=0) as z:
        with tarfile.open(fileobj=z, mode="w", format=tarfile.USTAR_FORMAT) as t:
            for n in sorted(ordner | set(entries)):
                i = tarfile.TarInfo(n)
                i.mtime = 0
                if n in ordner:
                    i.type, i.mode = tarfile.DIRTYPE, 0o700
                    t.addfile(i)
                else:
                    i.size, i.mode = len(entries[n]), 0o600
                    t.addfile(i, io.BytesIO(entries[n]))
    return buf.getvalue()


def wert(start, name):
    m = re.findall(r"(?m)^%s=(.*)$" % name, start)
    if len(m) != 1:
        raise Fehler("%s fehlt oder steht mehrfach in der Startdatei" % name)
    return m[0]


def pruefe_installiert(ordner, start, prog):
    """Alle Daten, die die Startdatei aus dem Testaufbau nimmt, stehen mit gleicher Summe in dessen Manifest."""
    with open(os.path.join(ordner, "zkg-manifest.sha256"), "rb") as f:
        manifest = f.read()
    if sha(manifest) != wert(start, "MANIFEST_SUM"):
        raise Fehler("installiertes Manifest passt nicht zu MANIFEST_SUM")
    da = set(manifest.decode().splitlines())
    for zeile in prog["daten.sha256"].decode().splitlines():
        summe, name = zeile.split("  ", 1)
        if "%s  assets-extern/%s" % (summe, name) not in da:
            raise Fehler("nicht unveraendert im Testaufbau: " + name)
    return len(prog["daten.sha256"].splitlines())


def block(anleitung, start_sum, paket_sum):
    m = re.findall(r"```bash\n(\(\n.*?\n\))\n```", anleitung, re.S)
    if len(m) != 1:
        raise Fehler("Einrichtungsblock in der Anleitung nicht eindeutig")
    text = m[0]
    for platz, v in (("S=PRUEFSUMME_STARTDATEI\n", "S=" + start_sum), ("P=PRUEFSUMME_PAKET\n", "P=" + paket_sum)):
        if text.count(platz) != 1:
            raise Fehler("Platzhalter fehlt: " + platz.strip())
        text = text.replace(platz, v + "\n")
    return text + "\n"


def bauen(repo, rev, out, installiert=None):
    prog = programm(repo)
    quelle = dateien(repo, rev, (START, ANLEITUNG))
    start = quelle[START]
    summe = sha(prog["paket.sha256"])
    if wert(start.decode(), "PAKET_SUM") != summe:
        raise Fehler("Startdatei bindet eine andere Dateiliste; PAKET_SUM=%s" % summe)
    geprueft = pruefe_installiert(installiert, start.decode(), prog) if installiert else None
    entries = {"programm/" + n: v for n, v in prog.items()}
    entries["zkg-spiel.command"] = start
    paket = archiv(entries)
    nutzer = block(quelle[ANLEITUNG].decode(), sha(start), sha(paket)).encode()
    os.mkdir(out)
    ausgabe = {ARCHIV: paket, "zkg-spiel.command": start, "paket.sha256": prog["paket.sha256"],
               "daten.sha256": prog["daten.sha256"], "nutzer-block.sh": nutzer, "ANLEITUNG.md": quelle[ANLEITUNG]}
    ausgabe["SHA256SUMS"] = liste(ausgabe)
    for n, v in ausgabe.items():
        with open(os.path.join(out, n), "wb") as f:
            f.write(v)
        os.chmod(os.path.join(out, n), 0o644)
    return {"rev": git(repo, "rev-parse", rev + "^{commit}").decode().strip(), "PAKET_SUM": summe,
            "startdatei": sha(start), "paket": sha(paket), "bytes": len(paket), "programmdateien": len(prog),
            "daten_geprueft": geprueft}


def main():
    a = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    a.add_argument("out")
    a.add_argument("--rev", default="HEAD")
    a.add_argument("--repo", default=REPO)
    a.add_argument("--installiert")
    o = a.parse_args()
    try:
        for k, v in bauen(o.repo, o.rev, o.out, o.installiert).items():
            print("%s=%s" % (k, v))
    except (Fehler, OSError, subprocess.CalledProcessError) as e:
        sys.exit("FEHLER: %s" % e)


if __name__ == "__main__":
    main()
