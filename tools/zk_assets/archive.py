"""Read single files from untrusted map archives (.sd7 through an external 7-Zip, .sdz through zipfile).

Nothing is unpacked to disk: members go through memory with a size limit, so path escapes and links cannot
touch the file system. Archives with such entries are rejected anyway.
"""
import os, stat, subprocess, threading, zipfile

MAX_ENTRIES = 20000
MAX_NAME = 512  # characters of a member path
MAX_MEMBER = 512 * 1024 * 1024
MAX_TOTAL = 4 * 1024 * 1024 * 1024
TIMEOUT = 300


class ArchiveError(ValueError):
    pass


def check_name(name):
    if len(name) > MAX_NAME:
        raise ArchiveError("name in archive too long: %r" % name[:200])
    parts = name.split("/")
    if (not name or name.startswith("/") or "\\" in name or ":" in parts[0] or ".." in parts
            or any(ord(c) < 32 for c in name)):
        raise ArchiveError("unsafe path in archive: %r" % name[:200])
    return name


class Archive:
    def __init__(self, path, sevenzip=None):
        self.path = os.path.abspath(path)
        self.sevenzip = sevenzip
        kind = os.path.splitext(path)[1].lower()
        if kind == ".sdz":
            entries = self._list_zip()
        elif kind == ".sd7":
            if not sevenzip:
                raise ArchiveError("no 7-Zip program available for .sd7")
            entries = self._list_7z()
        else:
            raise ArchiveError("unknown archive type %r" % kind)
        if len(entries) > MAX_ENTRIES:
            raise ArchiveError("too many archive entries")
        if sum(size for _, size in entries) > MAX_TOTAL:
            raise ArchiveError("archive unpacks to more than %d bytes" % MAX_TOTAL)
        self.entries = {}
        for name, size in entries:
            if name.lower() in self.entries:
                raise ArchiveError("ambiguous name in archive: %r" % name)
            self.entries[name.lower()] = (name, size)

    def names(self):
        return sorted(v[0] for v in self.entries.values())

    def find(self, name):
        """Real name of a member (case insensitive, like the engine) or None."""
        entry = self.entries.get(name.lower())
        return entry[0] if entry else None

    def read(self, name, limit=MAX_MEMBER):
        real, size = self.entries[name.lower()]
        if size > min(limit, MAX_MEMBER):
            raise ArchiveError("file too large in archive: %s (%d bytes)" % (real, size))
        data = self._read_zip(real, size) if self.sevenzip is None or self.path.lower().endswith(".sdz") \
            else self._read_7z(real, size)
        if len(data) != size:
            raise ArchiveError("size of %s differs from the archive listing" % real)
        return data

    def _list_zip(self):
        try:
            with zipfile.ZipFile(self.path) as z:
                out = []
                for info in z.infolist():
                    check_name(info.filename.rstrip("/"))
                    if stat.S_ISLNK(info.external_attr >> 16):
                        raise ArchiveError("link in archive: %r" % info.filename)
                    if not info.is_dir():
                        out.append((info.filename, info.file_size))
                return out
        except zipfile.BadZipFile as e:
            raise ArchiveError("broken zip archive: %s" % e)

    def _read_zip(self, name, size):
        try:
            with zipfile.ZipFile(self.path) as z, z.open(name) as f:
                return f.read(size + 1)
        except (zipfile.BadZipFile, RuntimeError, NotImplementedError, EOFError) as e:
            raise ArchiveError("cannot read %s: %s" % (name, e))

    def _run(self, args, limit):
        """Runs 7-Zip and returns at most limit + 1 bytes of its output."""
        proc = subprocess.Popen([self.sevenzip] + args, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                                stderr=subprocess.DEVNULL, cwd="/")
        timer = threading.Timer(TIMEOUT, proc.kill)
        timer.start()
        try:
            data = proc.stdout.read(limit + 1)
            if len(data) > limit:
                proc.kill()
                raise ArchiveError("archive output larger than expected")
            if proc.wait() != 0:
                raise ArchiveError("7-Zip failed with exit code %d" % proc.returncode)
            return data
        finally:
            timer.cancel()
            proc.stdout.close()
            if proc.poll() is None:
                proc.kill()
                proc.wait()

    def _list_7z(self):
        # -p (empty password) keeps encrypted archives from prompting.
        text = self._run(["l", "-slt", "-ba", "-p", "-sccUTF-8", "--", self.path], 16 * 1024 * 1024)
        out = []
        for block in text.decode("utf-8", "replace").replace("\r", "").split("\n\n"):
            if not block.strip():
                continue
            fields = {}
            for line in block.strip("\n").split("\n"):
                key, sep, value = line.partition(" = ")
                if not sep and line.endswith(" ="):
                    key, sep = line[:-2], " ="
                if not sep or key in fields:
                    raise ArchiveError("unreadable archive listing")
                fields[key] = value
            if "Path" not in fields:
                raise ArchiveError("unreadable archive listing")
            name = check_name(fields["Path"])
            attributes = fields.get("Attributes", "").split()
            if fields.get("Symbolic Link") or fields.get("Hard Link") or \
                    any(len(a) == 10 and a[0] not in "-d" for a in attributes):
                raise ArchiveError("link or special file in archive: %r" % name)
            if fields.get("Folder") == "+" or (attributes and attributes[0].startswith("D")):
                continue
            size = fields.get("Size", "")
            if not size.isdigit():
                raise ArchiveError("size missing for %r" % name)
            out.append((name, int(size)))
        return out

    def _read_7z(self, name, size):
        # -spd: names are literal, no wildcards. "--": no further switches or list files.
        return self._run(["e", "-so", "-spd", "-p", "-bd", "--", self.path, name], size)
