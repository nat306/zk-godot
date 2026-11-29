#!/usr/bin/env python3
"""Linux: baut das Auslieferungspaket fuer zkg-spiel.command (ZKG-57).

Aufruf: paket.py <neuer Ausgabeordner> --engine <spring-headless-...-macos-arm64.tar.gz> [--rev HEAD]
        [--installiert <Ordner branch/ aus zkg-bundle.sh>]

The archive also holds content.json, the match file, from --rev like the start file.

Inhalt des Archivs: zkg-spiel.command (aus --rev), engine/ (Programm, Bibliotheken und engine.patch aus dem fest
gebundenen Engine-Archiv ENGINE_ARCHIV, ZKG-80; Lizenz und Quellstand aus --rev; engine.sha256) und programm/ (3D-Client, Widget, Asset-Liste und Icons aus dem
fest gebundenen Commit STAND) samt paket.sha256 und daten.sha256. Die grossen Grafikdaten sind nicht im Archiv:
sie liegen unveraendert im installierten Testaufbau und sind ueber daten.sha256 gebunden. Das Archiv ist
reproduzierbar. Bricht ab, wenn die Startdatei eine andere Dateiliste bindet.
Game, map and engine version are the ones of launcher/content.json of --rev. The build aborts if that file is not
valid, if the start file binds another one (CONTENT_SUM), if the packaged map data holds another file of one of its maps, or if engine/SOURCE.txt names another engine version.
Aus dem Engine-Archiv wird nur gelesen, nichts ausgefuehrt. Seine Grunddaten (base/) bleiben weg: die Simulation
nimmt die aus Zero-K.app, zwei Fassungen lehnt die Engine ab. toolchain.txt (Paketliste des Bau-Macs) bleibt weg.
programm/ also holds the ground textures (TEXTURES), the wreck models (WRECKS) and the
unit sounds (SOUNDS) from STAND.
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
import tempfile

REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.append(os.path.join(REPO, "launcher"))
import content_check  # noqa: E402

STAND = "9efbe2ed90c51d2381a71d66a4a460fb12fbc9cc"
# Build pictures, command icons, rank icons and the license notice of the package (manifest.json "icons"). The
# installed test setup does not have them, so they travel in the archive and not through DATEN (it must match it).
ICONS = tuple("assets-extern/original/zero-k-v1.14.10.3/" + p
              for p in ("unitpics", "luaui/images/commands", "luaui/images/ranks", "legal.txt"))
# CC0 ground textures (ambientCG) read by client/view/ground_layers.gd. Without them the client silently draws the
# plain ground. Like the icons they travel in the archive, because the installed test setup does not have them.
TEXTURES = ("assets-extern/original/ambientcg",)
# Converted wreck and debris models (manifest.json "wrecks"), also newer than the installed test setup.
WRECKS = ("assets-extern/abgeleitet/wrecks",)
# Reply and alert sounds of the units (manifest.json "sounds"), newer than the installed test setup. Without them the
# warning and reply sound widgets are silent.
SOUNDS = ("assets-extern/original/zero-k-v1.14.10.3/sounds",)
PROGRAMM = ("client", "bridge/recoil/zkg_bridge.lua", "assets-extern/.gdignore", "assets-extern/HERKUNFT.csv",
            "assets-extern/README.md", "assets-extern/manifest.json") + ICONS + TEXTURES + WRECKS + SOUNDS
DATEN = ("assets-extern/abgeleitet", "assets-extern/original/maps")
# Headless engine built by the team (ZKG-80). The archive is bound by its checksum.
ENGINE_ARCHIV = "89916d2cdaccca205452269e44952e40c9030d2fd428fbe2ad81c8573961c8cb"
ENGINE_ORDNER = "spring-headless-%s-macos-arm64"  # top folder in the engine archive; % engine version
ENGINE_PROGRAMM = "spring-headless"
LIZENZ = ("launcher/macos/engine/COPYING", "launcher/macos/engine/SOURCE.txt")
START = "launcher/macos/zkg-spiel.command"
ANLEITUNG = "launcher/macos/README.md"
ARCHIV = "zkg-spiel-paket.tar.gz"
CONTENT = "launcher/content.json"
NAME = re.compile(r"[A-Za-z0-9._/-]+")
ENGINE_NAME = re.compile(r"[A-Za-z0-9._+/-]+")  # libstdc++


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
    daten = {n[len("assets-extern/"):]: v for n, v in dateien(repo, STAND, DATEN).items()
             if n not in files}  # what travels in the archive is not taken from the installed test setup
    files["daten.sha256"] = liste(daten)
    files["paket.sha256"] = liste(files)
    return files


def engine(repo, rev, pfad):
    """Inhalt von engine/ samt Liste: Programm, lib/ und engine.patch aus dem gebundenen Archiv, Lizenz aus rev."""
    with open(pfad, "rb") as f:
        roh = f.read()
    if sha(roh) != ENGINE_ARCHIV:
        raise Fehler("Engine-Archiv hat nicht die gebundene Pruefsumme: " + sha(roh))
    version = partie(dateien(repo, rev, (CONTENT,))[CONTENT])["engine"]["version"]
    lizenz = {os.path.basename(n): v for n, v in dateien(repo, rev, LIZENZ).items()}
    # the same line the start file reads
    genannt = re.match(rb"[^\n]*, version ([0-9][0-9.]*), ", lizenz["SOURCE.txt"])
    if not genannt or genannt.group(1).decode() != version:
        raise Fehler("engine/SOURCE.txt does not name engine version %s of %s" % (version, CONTENT))
    files = {}
    with tarfile.open(fileobj=io.BytesIO(roh), mode="r:gz") as t:
        for m in t:
            teile = m.name.split("/")
            if m.isdir() or teile[-1].startswith("._"):  # AppleDouble entries of the Mac's tar
                continue
            name = "/".join(teile[1:])
            if teile[0] != ENGINE_ORDNER % version or not m.isfile() or not ENGINE_NAME.fullmatch(name) or ".." in teile:
                raise Fehler("unzulaessiger Eintrag im Engine-Archiv: %r" % m.name)
            if name in (ENGINE_PROGRAMM, "engine.patch") or re.fullmatch(r"lib/[^/]+\.dylib", name):
                if name in files:
                    raise Fehler("doppelter Eintrag im Engine-Archiv: " + name)
                files[name] = t.extractfile(m).read()
            elif name != "toolchain.txt" and not name.startswith("base/"):
                raise Fehler("unbekannter Eintrag im Engine-Archiv: " + name)
    if ENGINE_PROGRAMM not in files or "engine.patch" not in files or not any(n.startswith("lib/") for n in files):
        raise Fehler("Engine-Archiv unvollstaendig")
    files.update(lizenz)
    files["engine.sha256"] = liste(files)
    return files


def archiv(entries, ausfuehrbar=()):
    """Reproduzierbares tar.gz aus {Pfad: Inhalt}; die Pfade in ausfuehrbar bekommen Modus 0700."""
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
                    i.size, i.mode = len(entries[n]), 0o700 if n in ausfuehrbar else 0o600
                    t.addfile(i, io.BytesIO(entries[n]))
    return buf.getvalue()


def wert(start, name):
    m = re.findall(r"(?m)^%s=(.*)$" % name, start)
    if len(m) != 1:
        raise Fehler("%s fehlt oder steht mehrfach in der Startdatei" % name)
    return m[0]


def partie(content):
    """The match file content, checked by the rules of launcher/content_check.py."""
    with tempfile.NamedTemporaryFile(suffix=".json") as f:
        f.write(content)
        f.flush()
        try:
            return content_check.load_expected(f.name)
        except content_check.Refused as refused:
            raise Fehler("%s: %s" % (CONTENT, refused))


def pruefe_inhalt(content, prog):
    """The match file is valid, and packaged map data of any of its maps is the same file. A map the package lacks
    is taken from a Zero-K folder by the start file; returns the names of those maps."""
    karten = content_check.maps(partie(content))
    summen = {name: summe for summe, name in
              (zeile.split("  ", 1) for zeile in prog["daten.sha256"].decode().splitlines())}
    ohne = []
    for karte in karten:
        datei = karte["archive"].split("/")[1]
        pfad = "original/maps/%s/%s" % (os.path.splitext(datei)[0], datei)
        if pfad not in summen:
            ohne.append(karte["name"])
        elif summen[pfad] != karte["sha256"]:
            raise Fehler("packaged map data lacks the checksum from %s: %s" % (CONTENT, karte["name"]))
    return ohne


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


def paketarchiv(start, prog, eng, content):
    entries = {"programm/" + n: v for n, v in prog.items()}
    entries.update({"engine/" + n: v for n, v in eng.items()})
    entries["zkg-spiel.command"] = start
    entries["content.json"] = content
    return archiv(entries, ("engine/" + ENGINE_PROGRAMM,))


def bauen(repo, rev, out, engine_archiv, installiert=None):
    prog = programm(repo)
    quelle = dateien(repo, rev, (START, ANLEITUNG, CONTENT))
    start = quelle[START]
    summe = sha(prog["paket.sha256"])
    if wert(start.decode(), "PAKET_SUM") != summe:
        raise Fehler("Startdatei bindet eine andere Dateiliste; PAKET_SUM=%s" % summe)
    ohne_daten = pruefe_inhalt(quelle[CONTENT], prog)
    inhalt_summe = sha(quelle[CONTENT])
    if wert(start.decode(), "CONTENT_SUM") != inhalt_summe:
        raise Fehler("the start file binds another %s; CONTENT_SUM=%s" % (CONTENT, inhalt_summe))
    eng = engine(repo, rev, engine_archiv)
    engine_summe = sha(eng["engine.sha256"])
    if wert(start.decode(), "ENGINE_SUM") != engine_summe:
        raise Fehler("Startdatei bindet eine andere Engine; ENGINE_SUM=%s" % engine_summe)
    geprueft = pruefe_installiert(installiert, start.decode(), prog) if installiert else None
    paket = paketarchiv(start, prog, eng, quelle[CONTENT])
    nutzer = block(quelle[ANLEITUNG].decode(), sha(start), sha(paket)).encode()
    os.mkdir(out)
    ausgabe = {ARCHIV: paket, "zkg-spiel.command": start, "paket.sha256": prog["paket.sha256"],
               "daten.sha256": prog["daten.sha256"], "engine.sha256": eng["engine.sha256"], "nutzer-block.sh": nutzer, "ANLEITUNG.md": quelle[ANLEITUNG]}
    ausgabe["SHA256SUMS"] = liste(ausgabe)
    for n, v in ausgabe.items():
        with open(os.path.join(out, n), "wb") as f:
            f.write(v)
        os.chmod(os.path.join(out, n), 0o644)
    return {"rev": git(repo, "rev-parse", rev + "^{commit}").decode().strip(), "PAKET_SUM": summe,
            "startdatei": sha(start), "paket": sha(paket), "bytes": len(paket), "programmdateien": len(prog),
            "ENGINE_SUM": engine_summe, "CONTENT_SUM": inhalt_summe, "enginedateien": len(eng),
            "daten_geprueft": geprueft, "maps": len(content_check.maps(partie(quelle[CONTENT]))),
            "maps_not_packaged": ", ".join(ohne_daten) or "-"}


def main():
    a = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    a.add_argument("out")
    a.add_argument("--engine", required=True)
    a.add_argument("--rev", default="HEAD")
    a.add_argument("--repo", default=REPO)
    a.add_argument("--installiert")
    o = a.parse_args()
    try:
        for k, v in bauen(o.repo, o.rev, o.out, o.engine, o.installiert).items():
            print("%s=%s" % (k, v))
    except (Fehler, OSError, tarfile.TarError, subprocess.CalledProcessError) as e:
        sys.exit("FEHLER: %s" % e)


if __name__ == "__main__":
    main()
