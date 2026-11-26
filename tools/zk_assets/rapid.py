"""Liest eine rapid-Installation (Spring/Recoil): Paketindex .sdp und Dateipool, nur Standardbibliothek.

SDP ist gzip; je Eintrag: Namenslaenge (1 Byte), Name, MD5 (16), CRC32 (4), Groesse (4, big endian).
Der Inhalt liegt gzip-komprimiert in pool/<md5[:2]>/<md5[2:]>.gz.
"""
import gzip, hashlib, os, struct

MAX_FILE = 64 * 1024 * 1024  # Schutz gegen kaputte oder fremde Daten


class Rapid:
    def __init__(self, root, sdp):
        self.root = os.path.realpath(root)
        self.entries = {}
        data = gzip.open(sdp).read()
        i = 0
        while i < len(data):
            n = data[i]
            name = data[i + 1:i + 1 + n].decode("utf-8", "replace")
            i += 1 + n
            if i + 24 > len(data):
                raise ValueError("SDP abgeschnitten")
            md5, _crc, size = data[i:i + 16], data[i + 16:i + 20], struct.unpack(">I", data[i + 20:i + 24])[0]
            i += 24
            self.entries[name.lower()] = (name, md5.hex(), size)

    def find(self, part):
        part = part.lower()
        return sorted(v[0] for k, v in self.entries.items() if part in k)

    def read(self, name):
        real, md5, size = self.entries[name.lower()]
        if size > MAX_FILE:
            raise ValueError("Datei zu gross: %s" % real)
        path = os.path.join(self.root, "pool", md5[:2], md5[2:] + ".gz")
        if os.path.dirname(os.path.realpath(path)) != os.path.join(self.root, "pool", md5[:2]):
            raise ValueError("Pfad ausserhalb des Pools")
        with gzip.open(path) as f:
            data = f.read(MAX_FILE + 1)
        if len(data) != size or hashlib.md5(data).hexdigest() != md5:
            raise ValueError("Pruefsumme passt nicht: %s" % real)
        return real, data
