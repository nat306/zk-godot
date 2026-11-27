"""Facts about a map from its archive: settings (mapinfo.lua or .smd), light, features, author and licence."""
import math, re, struct
import luadata, smf

MAX_SETTINGS = 1024 * 1024
UNRESOLVED = "unresolved"
# Mail addresses: whole runs of address characters are taken (one pass, linear) and then looked at.
ADDRESS_RUN = re.compile(r"[\w.+@-]+")
MAIL = re.compile(r"[\w.+-]@[\w-]+\.[\w-]")
MAX_CLEAN = 64 * 1024  # characters of a foreign text that are looked at
LICENSE_WORDS = re.compile(r"(?i)licen[cs]e|creative ?commons|\bCC[- ]BY|public domain|copyright|\(c\)")
LICENSE_FILE = re.compile(r"(?i)^(licen[cs]e|copying)[^/]*$")  # at the root: it speaks for the whole archive
PART_LICENSE = re.compile(r"(?i)/(licen[cs]e|copying)[^/]*$")
NOTE_FILE = re.compile(r"(?i)^[^/]*(read ?me|credits|licen[cs]e)[^/]*$|^[^/]*\.txt$")

# Light key of the client manifest -> (mapinfo section, key).
LIGHT = {"SunDir": ("lighting", "sundir"), "GroundAmbientColor": ("lighting", "groundambientcolor"),
         "GroundSunColor": ("lighting", "grounddiffusecolor"), "UnitAmbientColor": ("lighting", "unitambientcolor"),
         "UnitSunColor": ("lighting", "unitdiffusecolor"), "SunColor": ("atmosphere", "suncolor"),
         "SkyColor": ("atmosphere", "skycolor"), "FogColor": ("atmosphere", "fogcolor"),
         "FogStart": ("atmosphere", "fogstart"), "CloudColor": ("atmosphere", "cloudcolor")}


def no_mail(text):
    return ADDRESS_RUN.sub(lambda m: "[mail removed]" if MAIL.search(m.group()) else m.group(), text)


def scrub(value):
    """The same structure with mail addresses removed from every text (member names of an archive included)."""
    if isinstance(value, str):
        return no_mail(value)
    if isinstance(value, dict):
        return {scrub(k): scrub(v) for k, v in value.items()}
    if isinstance(value, (list, tuple)):
        return [scrub(v) for v in value]
    return value


def clean(text, limit=200):
    """One printable line without mail addresses, for texts taken from foreign files."""
    text = str(text)
    if len(text) > MAX_CLEAN:
        end = MAX_CLEAN
        while end and ADDRESS_RUN.match(text[end - 1]):  # no half of an address at the cut
            end -= 1
        text = text[:end]
    text = no_mail(text)
    text = "".join(c if c.isprintable() else " " for c in text)
    return " ".join(text.split())[:limit].strip()


def _number(v):
    if isinstance(v, str):
        try:
            v = float(v)
        except ValueError:
            return None
    return float(v) if isinstance(v, (int, float)) and not isinstance(v, bool) and math.isfinite(v) else None


def _numbers(v):
    if isinstance(v, dict):
        v = [v.get(i) for i in range(1, len(v) + 1)]
    elif isinstance(v, str):
        v = v.split()
    elif _number(v) is not None:
        v = [v]
    if not isinstance(v, list) or not 0 < len(v) <= 4:
        return None
    out = [_number(x) for x in v]
    return None if None in out or any(abs(x) > smf.MAX_VALUE for x in out) else out


def _section(table, name):
    v = table.get(name)
    return v if isinstance(v, dict) else {}


def settings(archive):
    """Settings of a map. mapinfo.lua wins over .smd, as in the engine.

    Returns dict: source, text, smf (path or None), smt (list), min/max height (or None), light, void_water,
    max_metal, extractor_radius, author, name, license, notes (settings that could not be read).
    """
    info = archive.find("mapinfo.lua")
    smds = [n for n in archive.names() if re.fullmatch(r"(?i)maps/[^/]+\.smd", n)]
    out = {"source": None, "text": "", "smf": None, "smt": [], "min": None, "max": None, "light": {},
           "void_water": False, "max_metal": 0.02, "extractor_radius": 500.0, "author": "", "name": "", "license": "", "notes": []}
    if info:
        text = archive.read(info, MAX_SETTINGS).decode("utf-8", "replace")
        table = luadata.find_table(text, "mapinfo")
        if table is None:
            raise ValueError("mapinfo.lua contains no literal settings table")
        table = luadata.lower_keys(table)
        smf_part = _section(table, "smf")
        used = [(smf_part, "smf.", ("minheight", "maxheight", "smtfilename0")),
                (table, "", ("mapfile", "maxmetal", "extractorradius", "voidwater", "smf", "lighting", "atmosphere"))]
        used += [(_section(table, s), s + ".", (k,)) for s, k in LIGHT.values()]
        computed = [prefix + k for part, prefix, ks in used for k in ks if part.get(k) is luadata.UNKNOWN]
        if computed:
            out["notes"].append("computed by Lua, default used: %s" % ", ".join(computed))
        if any(n.lower().startswith("mapconfig/mapinfo/") for n in archive.names()):
            out["notes"].append("optional settings in mapconfig/mapinfo/ are Lua code and were not applied")
        out.update(source=info, text=text, min=_number(smf_part.get("minheight")),
                   max=_number(smf_part.get("maxheight")), void_water=table.get("voidwater") is True)
        for i in range(16):
            name = smf_part.get("smtfilename%d" % i)
            if not isinstance(name, str):
                break
            out["smt"].append(name)
        if isinstance(table.get("mapfile"), str):
            out["smf"] = table["mapfile"]
        for key, field in (("maxmetal", "max_metal"), ("extractorradius", "extractor_radius")):
            if _number(table.get(key)) is not None:
                out[field] = _number(table[key])
        for key, (section, entry) in LIGHT.items():
            values = _numbers(_section(table, section).get(entry))
            if values:
                out["light"][key] = values
        teams = _section(table, "teams")
        starts = []
        for key in sorted(k for k in teams if isinstance(k, (int, float))):
            pos = _section(teams[key] if isinstance(teams[key], dict) else {}, "startpos")
            xz = _numbers([pos.get("x"), pos.get("z")])
            if xz and len(starts) < smf.MAX_STARTS:
                starts.append(xz)
        out["light"]["StartPositions"] = starts
        for key, field in (("author", "author"), ("name", "name"), ("license", "license"), ("licence", "license")):
            if isinstance(table.get(key), str) and clean(table[key]):
                out[field] = clean(table[key])
        version = table.get("version")
        if out["name"] and isinstance(version, str) and version and version not in out["name"]:
            out["name"] = clean(out["name"] + " " + version)
    elif smds:
        if len(smds) > 1:
            raise ValueError("several .smd files and no mapinfo.lua")
        text = archive.read(smds[0], MAX_SETTINGS).decode("latin-1")
        plain = re.sub(r"//[^\n]*", "", text)
        light = smf.parse_smd(plain)
        out["void_water"] = light.pop("VoidWater")
        out.update(source=smds[0], text=text, light=light, smf=smds[0][:-4] + ".smf")
        for key, field in (("MaxMetal", "max_metal"), ("ExtractorRadius", "extractor_radius")):
            m = re.search(r"(?i)\b%s\s*=\s*([-0-9.]+)\s*;" % key, plain)
            if m and _number(m.group(1)) is not None:
                out[field] = _number(m.group(1))
    else:
        raise ValueError("neither mapinfo.lua nor .smd in the archive")
    out["light"]["VoidWater"] = out["void_water"]
    return out


def smf_path(archive, wanted):
    """The SMF member: the one named in the settings, else the only one in maps/."""
    candidates = [n for n in archive.names() if re.fullmatch(r"(?i)maps/[^/]+\.smf", n)]
    if wanted:
        for guess in (wanted, "maps/" + wanted):
            if archive.find(guess):
                return archive.find(guess)
    if len(candidates) == 1:
        return candidates[0]
    raise ValueError("no unique .smf file (%d candidates, settings name %r)" % (len(candidates), wanted))


def smt_paths(archive, smf_name, header_names, setting_names):
    """SMT members in SMF order; names from the settings replace those of the SMF header."""
    out = []
    folder = smf_name.rsplit("/", 1)[0]
    for i, header in enumerate(header_names):
        name = (setting_names[i] if i < len(setting_names) else header).replace("\\", "/")
        base = name.rsplit("/", 1)[-1]
        for guess in (name, folder + "/" + name, folder + "/" + base, "maps/" + base):
            if archive.find(guess):
                out.append(archive.find(guess))
                break
        else:
            raise ValueError("tile file missing: %s" % clean(name))
    return out


def features(smf_bytes):
    """{feature type name: count} of the objects placed by the SMF file."""
    pointer = struct.unpack_from("<i", smf_bytes, 72)[0]
    if not 0 < pointer <= len(smf_bytes) - 8:
        return {}
    ntypes, count = struct.unpack_from("<ii", smf_bytes, pointer)
    if not (0 <= ntypes <= 4096 and 0 <= count <= 1 << 20):
        raise ValueError("SMF feature header invalid")
    pos, names = pointer + 8, []
    for _ in range(ntypes):
        end = smf_bytes.index(b"\0", pos)
        names.append(clean(smf_bytes[pos:min(end, pos + 256)].decode("latin-1"), 60))
        pos = end + 1
    if pos + 24 * count > len(smf_bytes):
        raise ValueError("SMF features out of range")
    out = {}
    for i in range(count):
        kind = struct.unpack_from("<i", smf_bytes, pos + 24 * i)[0]
        if 0 <= kind < ntypes:
            out[names[kind]] = out.get(names[kind], 0) + 1
    return out


def runtime_changes(archive):
    """What gadgets of the map redo at game start: [(what, file)] with what in "heights", "texture".

    Found by the engine call in the Lua text; the stored data of such a map is only a placeholder or a base.
    """
    calls = {"heights": re.compile(r"\bSpring\.SetHeightMap(?:Func)?\b"),
             "texture": re.compile(r"\bSpring\.SetMapSquareTexture\b")}
    out = {}
    gadgets = [n for n in archive.names() if re.match(r"(?i)lua(rules|gaia)/gadgets/.*\.lua$", n)
               and archive.entries[n.lower()][1] <= MAX_SETTINGS]
    for name in gadgets[:100]:
        text = archive.read(name).decode("latin-1")
        for what, call in calls.items():
            if what not in out and call.search(text):
                out[what] = name
    return sorted(out.items())


def credits(archive, found, site_author):
    """Author, licence and the evidence for both. A licence is only stated where the archive declares one."""
    sources = {}
    if clean(site_author):
        sources["zero-k.info map list"] = clean(site_author)
    if found["author"]:
        sources[found["source"]] = found["author"]
    author = found["author"] or clean(site_author) or UNRESOLVED
    result = {"author": author, "author_sources": sources, "license": UNRESOLVED, "license_source": "",
              "license_hints": []}
    if found["license"]:
        result.update(license=found["license"], license_source=found["source"] + ": license field")
    else:
        files = [n for n in archive.names() if LICENSE_FILE.search(n) and not n.lower().endswith(".lua")
                 and archive.entries[n.lower()][1] <= MAX_SETTINGS]
        for name in files[:5]:
            lines = archive.read(name).decode("utf-8", "replace").splitlines()
            first = next(filter(None, map(clean, lines)), "")
            if first:
                result.update(license="see file: " + first, license_source=name)
                break
    # Mentions elsewhere are listed for a human to judge; they do not count as a licence.
    texts = [(found["source"], found["text"])]
    notes = [n for n in archive.names() if NOTE_FILE.search(n) and archive.entries[n.lower()][1] <= 64 * 1024]
    texts += [(n, archive.read(n).decode("utf-8", "replace")) for n in notes[:5]]  # only these are extracted
    result["license_hints"] += ["%s: license file of a folder, not of the map" % clean(n, 120)
                                for n in archive.names() if PART_LICENSE.search(n)][:3]
    for name, text in texts:
        for line in text.splitlines():
            if LICENSE_WORDS.search(line) and len(result["license_hints"]) < 6:
                hint = "%s: %s" % (name, clean(line, 160))
                if hint not in result["license_hints"]:
                    result["license_hints"].append(hint)
    return result
