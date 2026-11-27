"""Matchmaker map list and map archives from zero-k.info (or the mirrors named on its map pages).

Requests carry a generic user agent and run one after another. Downloads are reused when present.
"""
import hashlib, html, json, os, re, shutil, time, urllib.error, urllib.parse, urllib.request

SITE = "https://zero-k.info"
LIST_URL = SITE + "/Maps/JsonSearch?mapSupportLevel=MatchMaker&offset=%d"
DETAIL_URL = SITE + "/Maps/DetailName?name=%s"
# Host -> path prefix under which map archives may be downloaded.
SOURCES = {"zero-k.info": "/content/maps/", "springfiles.springrts.com": "/files/maps/"}
USER_AGENT = "map-fetch/1.0"
MAX_ARCHIVE = 600 * 1024 * 1024
MAX_PAGE = 4 * 1024 * 1024
MAX_MAPS = 500
PAUSE = 1.0
MAX_SECONDS = 1800  # one download, however slowly the data arrives
ARCHIVE_NAME = re.compile(r"[A-Za-z0-9][A-Za-z0-9._+ \[\]()'-]{0,180}\.sd[7z]", re.I)


class FetchError(ValueError):
    pass


class DiskFull(RuntimeError):
    """Free space would fall below the reserve: the whole run stops."""


def need_space(folder, extra, reserve):
    free = shutil.disk_usage(folder).free
    if free - extra < reserve:
        raise DiskFull("only %.1f GB free, %.1f GB needed on top of the %.1f GB reserve"
                       % (free / 1e9, extra / 1e9, reserve / 1e9))


def allowed_archive(url):
    """Normalised https URL if it points to a map archive on an allowed source, else None."""
    try:
        parts = urllib.parse.urlsplit(url.strip())
    except ValueError:  # e.g. "http://[x"
        return None
    prefix = SOURCES.get(parts.netloc.lower())
    if parts.scheme not in ("http", "https") or prefix is None or parts.query or parts.fragment:
        return None
    path = urllib.parse.unquote(parts.path)
    name = path[len(prefix):]
    if not path.startswith(prefix) or not ARCHIVE_NAME.fullmatch(name):
        return None
    return "https://%s%s%s" % (parts.netloc.lower(), prefix, urllib.parse.quote(name))


def archive_name(url):
    return urllib.parse.unquote(url.rsplit("/", 1)[1])


class _Redirects(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        target = urllib.parse.urlsplit(newurl)
        if target.scheme != "https" or target.netloc.lower() not in SOURCES:
            raise FetchError("redirect to a source that is not allowed: %s" % target.netloc)
        return super().redirect_request(req, fp, code, msg, headers, newurl)


def opener():
    o = urllib.request.build_opener(_Redirects)
    o.addheaders = [("User-Agent", USER_AGENT)]
    return o.open


class Site:
    def __init__(self, open_url=None, pause=PAUSE):
        self.open_url, self.pause = open_url or opener(), pause

    def _open(self, url):
        time.sleep(self.pause)
        return self.open_url(url, timeout=60)

    def page(self, url):
        with self._open(url) as r:
            data = r.read(MAX_PAGE + 1)
        if len(data) > MAX_PAGE:
            raise FetchError("page too large: %s" % url)
        return data.decode("utf-8", "replace")

    def map_list(self):
        maps, seen = [], set()
        while len(maps) < MAX_MAPS:
            batch = json.loads(self.page(LIST_URL % len(maps)))
            if not isinstance(batch, list):
                raise FetchError("map list is not a list")
            fresh = []
            for m in batch:
                name = m.get("InternalName") if isinstance(m, dict) else None
                if not isinstance(name, str) or not 0 < len(name) <= 120 or any(ord(c) < 32 for c in name):
                    raise FetchError("map list entry without a usable name")
                if name not in seen:
                    seen.add(name)
                    author = m.get("AuthorName")
                    fresh.append({"name": name, "author": author if isinstance(author, str) else ""})
            if not fresh:
                return maps
            maps += fresh
        raise FetchError("map list does not end")

    def archive_links(self, name):
        text = self.page(DETAIL_URL % urllib.parse.quote(name, safe=""))
        links = {}  # ordered, without repeats
        for raw in re.findall(r"""href\s*=\s*(?:"([^"]*)"|'([^']*)')""", text):
            url = allowed_archive(html.unescape(raw[0] or raw[1]))
            if url:
                links[url] = None
        if not links:
            raise FetchError("no archive link on the map page")
        # The site itself first, then mirrors.
        return sorted(links, key=lambda u: not u.startswith(SITE + "/"))

    def download(self, url, folder, reserve):
        """Downloads into folder; returns file name, size and SHA-256."""
        name = archive_name(url)
        target = os.path.join(folder, name)
        part = target + ".part"
        digest, size = hashlib.sha256(), 0
        end = time.monotonic() + MAX_SECONDS
        try:
            with self._open(url) as r:
                length = r.headers.get("Content-Length")
                expected = int(length) if length and length.isdigit() else None
                if expected is not None and expected > MAX_ARCHIVE:
                    raise FetchError("archive larger than %d bytes" % MAX_ARCHIVE)
                need_space(folder, expected or MAX_ARCHIVE, reserve)
                with open(part, "wb") as f:
                    while True:
                        # read1: returns what has arrived, so the deadline is checked for slow sources too.
                        chunk = getattr(r, "read1", r.read)(1 << 20)
                        if not chunk:
                            break
                        if time.monotonic() > end:
                            raise FetchError("download took longer than %d s" % MAX_SECONDS)
                        size += len(chunk)
                        if size > MAX_ARCHIVE:
                            raise FetchError("archive larger than %d bytes" % MAX_ARCHIVE)
                        digest.update(chunk)
                        f.write(chunk)
            if size == 0 or (expected is not None and size != expected):
                raise FetchError("download incomplete: %d of %s bytes" % (size, expected))
            os.replace(part, target)
        finally:
            if os.path.exists(part):
                os.remove(part)
        return {"file": name, "url": url, "size": size, "sha256": digest.hexdigest()}


def file_digest(path):
    digest = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


def obtain(site, name, folder, known, reserve, offline=False):
    """Archive record of a map: the cached file if unchanged, else a fresh download.

    known is the record of an earlier run. Online, the map page is asked again so that a new archive of the
    same map replaces the old one.
    """
    def cached(rec):
        if not rec or not ARCHIVE_NAME.fullmatch(rec.get("file", "")):
            return False
        path = os.path.join(folder, rec["file"])
        return os.path.isfile(path) and os.path.getsize(path) == rec.get("size") and file_digest(path) == rec.get("sha256")

    if offline:
        if cached(known):
            return known
        raise FetchError("offline and no intact cached archive")
    links = site.archive_links(name)
    if cached(known) and known.get("url") in links:
        return known
    errors = []
    for url in links:
        try:
            return site.download(url, folder, reserve)
        except (FetchError, urllib.error.URLError, OSError) as e:
            errors.append("%s: %s" % (urllib.parse.urlsplit(url).netloc, e))
    raise FetchError("download failed (%s)" % "; ".join(errors))
