#!/usr/bin/env python3
"""Statischer Pruefer der Widget-Regeln W1-W12 (ADR 0011, Paket 3.U1), ohne Godot.
Start: python3 -B tests/test_widget_rules.py [--root <Repo>]
Erst Selbsttest (je Regel Gegenbeispiele an erfundenen Widgets), dann der Stand unter --root. Exit 1 bei Befunden.
Textpruefung: faengt Versehen, keinen Vorsatz (GDScript hat keine Sandbox). Manifestformat: tests/README.md."""
import json, os, posixpath, re, sys, tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

FIELDS = ("id", "api", "platz", "ebene", "default", "rechte", "tasten", "einstellungen", "vorlage")
API_VERSIONS = (1,)
RIGHTS = ("zustand", "absichten", "welt", "bilder", "eingabe", "engine_optionen")
CONTEXTS = ("global", "zielwahl", "platzierung", "fokus", "menue")
SETTING_FIELDS = ("schluessel", "typ", "standard", "standard_macos", "bereich", "pfad", "quelle")
SETTING_TYPES = ("bool", "zahl", "auswahl", "farbe", "taste", "liste")
SOURCES = ("godot", "engine")
NAME = re.compile(r"[a-z][a-z0-9_]*")
FILE_NAME = re.compile(r"[a-z0-9_]+(\.[a-z0-9_]+)+")
COMMON = ("shared", "host")  # Ordner unter client/widgets/, die keine Widgets sind
SKIP_SUFFIX = (".uid", ".import")
CODE_SUFFIX = (".gd", ".tscn", ".tres")
FOREIGN_CODE = (".cs", ".gdextension", ".gdnlib", ".so", ".dll", ".dylib", ".res", ".scn", ".gdc")
ASSETS = (".png", ".jpg", ".jpeg", ".webp", ".svg", ".tga", ".dds", ".bmp", ".ttf", ".otf", ".woff", ".woff2")

# (Regel, Muster auf dem Code ohne Kommentare und Zeichenketten, Meldung); gilt fuer jedes .gd eines Widgets.
WIDGET_CODE = [
    ("W2", r"\bfunc\s+_(input|unhandled_input|unhandled_key_input|shortcut_input)\b",
     "eigene Eingabe-Callins sind verboten (Klicks ueber _gui_input, Tasten ueber api.bind)"),
    ("W2", r"\bInput\s*\.\s*(is_\w+|get_vector|get_axis|parse_input_event|action_\w+)", "Eingabe nicht selbst abfragen"),
    ("W2", r"\b(state|zustand)(\s*\.\s*\w+|\s*\[[^\]\n]*\])+\s*(\*\*|<<|>>|[-+*/%|&^])?=(?!=)",
     "in den Zustand wird nicht geschrieben"),
    ("W2", r"\b(state|zustand)(\s*\.\s*\w+|\s*\[[^\]\n]*\])*\s*\.\s*(erase|append|append_array|push_back|push_front|"
           r"pop_back|pop_front|pop_at|clear|insert|remove_at|merge|sort|sort_custom|shuffle|reverse|resize|fill|assign)\s*\(",
     "der Zustand wird nicht veraendert"),
    ("W2", r"\b(state|zustand)\s*\.\s*(select|set|set_\w+|apply\w*|fail_command|reset)\s*\(",
     "der Zustand wird nicht veraendert (Absichten ueber die api)"),
    ("W2", r"\bprotocol_version\b|\bPROTOCOL_VERSION\b", "command-Nachrichten baut nur der Client, nicht das Widget"),
    ("W2", r"\bfind_(child|children|parent)\s*\(|\bget_nodes_in_group\s*\(|\bget_first_node_in_group\s*\(|"
           r"\bcurrent_scene\b|\bEngine\s*\.\s*(get_main_loop|get_singleton)\b",
     "Knoten ausserhalb der eigenen Flaeche werden nicht gesucht"),
    ("W2", r"\bget_parent\s*\(\s*\)\s*\.\s*(get_parent|get_node\w*|find_\w+|get_child\w*)\b",
     "Knoten ausserhalb der eigenen Flaeche werden nicht gesucht"),
    ("W3", r"\bget_tree\s*\(\s*\)\s*\.\s*(root\b|get_root\s*\()|\bget_window\s*\(", "Zugriff auf die Wurzel ist verboten"),
    ("W3", r"\$\s*/", "get_node mit absolutem Pfad ist verboten"),
    ("W3", r"\b(FileAccess|DirAccess|HTTPRequest|HTTPClient|TCPServer|UDPServer|StreamPeer\w*|PacketPeer\w*|"
           r"WebSocket\w*|ENet\w+|JavaScriptBridge)\b", "Datei- und Netzklassen sind verboten"),
    ("W3", r"\bOS\s*\.\s*(execute\w*|create_process|create_instance|shell_open|shell_show_in_file_manager|kill)\b",
     "Prozesse starten ist verboten"),
    ("W5", r"\bKEY_[A-Z0-9_]+\b", "Tasten stehen nur im Manifest, nie als KEY_* im Code"),
    ("W5", r"\b(InputEventKey|InputEventShortcut|InputMap|Shortcut)\b|\bfind_keycode_from_string\b",
     "Tasten nur ueber Manifest und api.bind"),
    ("W6", r"\b(ConfigFile|ResourceSaver)\b", "Widgets speichern nichts selbst (api.setting, Host speichert)"),
    ("W9", r"\bload_from_file\s*\(|\b(load_\w+_from_buffer|load_dynamic_font)\s*\(",
     "Bilder und Schriften laedt nur shared/"),
    ("W11", r"\b(Window|AcceptDialog|ConfirmationDialog|FileDialog)\b",
     "kein eigenes Fenster (Einstellungen nur ueber das Widget settings)"),
]


def lex(source):
    """GDScript zerlegen: (Code ohne Kommentare, Zeichenketten als "§n"; Liste [(Wert, Zeile)])."""
    out, strings, i, line = [], [], 0, 1
    while i < len(source):
        c = source[i]
        if c == "#":
            while i < len(source) and source[i] != "\n":
                i += 1
        elif c in "\"'":
            quote = c * 3 if source.startswith(c * 3, i) else c
            i += len(quote)
            value, start = [], line
            while i < len(source) and not source.startswith(quote, i):
                if source[i] == "\\" and i + 1 < len(source):
                    value.append(source[i + 1])
                    line += source[i + 1] == "\n"
                    i += 2
                    continue
                line += source[i] == "\n"
                value.append(source[i])
                i += 1
            i += len(quote)
            out.append('"§%d"' % len(strings) + "\n" * (line - start))
            strings.append(("".join(value), start))
        else:
            line += c == "\n"
            out.append(c)
            i += 1
    return "".join(out), strings


def line_of(text, pos):
    return text.count("\n", 0, pos) + 1


def read(path):
    with open(path, encoding="utf-8", errors="replace") as f:
        return f.read()


def walk(folder):
    """Dateien unter folder (ohne versteckte und Godot-Beiwerk), sortiert."""
    for base, dirs, files in os.walk(folder):
        dirs[:] = sorted(d for d in dirs if not d.startswith("."))
        links = [d for d in dirs if os.path.islink(os.path.join(base, d))]
        for name in sorted(files + links):
            if not name.startswith(".") and not name.endswith(SKIP_SUFFIX):
                yield os.path.join(base, name)


def strict_json(text):
    def pairs(items):
        keys = [k for k, _ in items]
        if len(keys) != len(set(keys)):
            raise ValueError("doppeltes Feld")
        return dict(items)
    def constant(name):
        raise ValueError("kein JSON: " + name)
    return json.loads(text, object_pairs_hook=pairs, parse_constant=constant)


def all_strings(value):
    if isinstance(value, str):
        yield value
    elif isinstance(value, dict):
        for k, v in value.items():
            yield k
            yield from all_strings(v)
    elif isinstance(value, list):
        for v in value:
            yield from all_strings(v)


def is_int(value):
    return isinstance(value, int) and not isinstance(value, bool)


def inside(path, widget):
    """Darf ein Widget auf diesen Pfad (relativ zu client/) zugreifen? (W3)"""
    return path.startswith(("widgets/%s/" % widget, "widgets/shared/", "widgets/host/api"))


def resolve(ref, folder):
    """res://-Pfad oder relativer Pfad -> Pfad relativ zu client/."""
    if ref.startswith("res://"):
        return posixpath.normpath(ref[len("res://"):].lstrip("/") or ".")
    return posixpath.normpath(posixpath.join(folder, ref))


def platz_list(host):
    """Feste Platzliste des Hosts: plaetze.json/slots.json oder const PLAETZE/PLATZLISTE/SLOTS in einem .gd."""
    found = set()
    for path in walk(host) if os.path.isdir(host) else []:
        if os.path.basename(path) in ("plaetze.json", "slots.json"):
            try:
                data = json.loads(read(path))
            except ValueError:
                continue
            found.update(x for x in data if isinstance(x, str))
        elif path.endswith(".gd"):
            code, strings = lex(read(path))
            for m in re.finditer(r"\bconst\s+(PLAETZE|PLATZLISTE|SLOTS)\b[^=\n]*=\s*(?:\w+\s*\(\s*)?([\[{])", code):
                depth, i = 1, m.end()
                while i < len(code) and depth:
                    depth += (code[i] in "[{(") - (code[i] in "]})")
                    i += 1
                body = code[m.end():i - 1]
                if m.group(2) == "{":  # Woerterbuch: nur die Schluessel der obersten Ebene
                    level, flat = 0, []
                    for ch in body:
                        level += (ch in "[{(") - (ch in "]})")
                        if level == 0:
                            flat.append(ch)
                    refs = re.findall(r'"§(\d+)"\s*:', "".join(flat))
                else:
                    refs = re.findall(r'"§(\d+)"', body)
                found.update(strings[int(n)][0] for n in refs)
    return found


class Checker:
    def __init__(self, root):
        self.root = root
        self.client = os.path.join(root, "client")
        self.widgets_dir = os.path.join(self.client, "widgets")
        self.findings = []  # (Regel, Datei, Zeile, Meldung)
        self.widgets = []
        self.manifests = {}

    def add(self, rule, path, message, line=0):
        self.findings.append((rule, os.path.relpath(path, self.root), line, message))

    def run(self):
        if not os.path.isdir(self.widgets_dir):
            self.add("W1", self.widgets_dir, "Ordner client/widgets/ fehlt")
            return self.findings
        for name in sorted(os.listdir(self.widgets_dir)):
            path = os.path.join(self.widgets_dir, name)
            if name.startswith(".") or name.endswith(SKIP_SUFFIX):
                continue
            if os.path.islink(path):
                self.add("W1", path, "symbolische Verknuepfungen sind nicht erlaubt")
            elif not os.path.isdir(path):
                self.add("W1", path, "lose Datei unter client/widgets/ (erlaubt: shared/, host/, ein Ordner je Widget)")
            elif name not in COMMON:
                self.widgets.append(name)
        self.collect_globals()
        for widget in self.widgets:
            self.check_widget(widget)
        self.check_slots()
        self.check_keys()
        for part in COMMON:
            self.check_common(part)
        self.check_app()
        self.check_play_test()
        self.check_bridge()
        return self.findings

    def collect_globals(self):
        """class_name (Name -> Datei relativ zu client/) und Autoloads."""
        self.classes, self.autoloads = {}, []
        for path in walk(self.client):
            if path.endswith(".gd"):
                for m in re.finditer(r"^\s*(?:@\w+\s+)*class_name\s+(\w+)", lex(read(path))[0], re.M):
                    self.classes[m.group(1)] = os.path.relpath(path, self.client).replace(os.sep, "/")
        project = os.path.join(self.client, "project.godot")
        if os.path.isfile(project):
            section = ""
            for row in read(project).splitlines():
                if row.startswith("["):
                    section = row.strip()
                elif section == "[autoload]" and "=" in row and not row.startswith(";"):
                    self.autoloads.append(row.split("=", 1)[0].strip())

    # --- Widget ---

    def check_widget(self, widget):
        folder = os.path.join(self.widgets_dir, widget)
        if not NAME.fullmatch(widget):
            self.add("W8", folder, "id nur aus Kleinbuchstaben, Ziffern und _")
        for need in ("widget.json", "widget.gd", "README.md"):
            if not os.path.isfile(os.path.join(folder, need)):
                self.add("W1", folder, need + " fehlt")
        manifest = self.check_manifest(widget, folder)
        self.check_readme(os.path.join(folder, "README.md"))
        for path in walk(folder):
            name = os.path.basename(path)
            suffix = os.path.splitext(name)[1].lower()
            if os.path.islink(path):
                self.add("W1", path, "symbolische Verknuepfungen sind nicht erlaubt")
                continue
            if name != "README.md" and not FILE_NAME.fullmatch(name):
                self.add("W8", path, "Dateinamen klein mit _ (englisch)")
            if suffix in FOREIGN_CODE:
                self.add("W1", path, "Widgets bestehen nur aus lesbarem GDScript (.gd, .tscn, .tres)")
            if suffix == ".lua":
                self.add("W9", path, "kein Lua in Widgets (nichts aus ZK kopieren)")
            if suffix in ASSETS:
                self.add("W9", path, "keine Bilder oder Schriften im Widget (shared/ laedt sie zur Laufzeit)")
            if suffix == ".gd":
                self.check_script(widget, path, manifest)
            elif suffix in CODE_SUFFIX:
                self.check_resource(widget, path)
        entry = os.path.join(folder, "widget.gd")
        if os.path.isfile(entry):
            self.check_base(widget, entry)

    def check_base(self, widget, path):
        code, strings = lex(read(path))
        m = re.search(r'^[ \t]*(?:@\w+\s+)*(?:class_name\s+\w+\s+)?extends\s+("§(\d+)"|[\w.]+)', code, re.M)
        ok = False
        if m and m.group(2) is not None:
            ok = inside(resolve(strings[int(m.group(2))][0], "widgets/" + widget),
                        "\0")  # nur shared/ und host/api* zaehlen als Basis
        elif m:
            ok = "widget" in m.group(1).lower()
        if not ok:
            self.add("W1", path, "Wurzel muss von der Widget-Basisklasse erben (host/api* oder shared/)")

    def check_script(self, widget, path, manifest):
        code, strings = lex(read(path))
        folder = posixpath.dirname(os.path.relpath(path, self.client).replace(os.sep, "/"))
        for rule, pattern, message in WIDGET_CODE:
            for m in re.finditer(pattern, code):
                self.add(rule, path, "%s: %s" % (message, " ".join(m.group(0).split())), line_of(code, m.start()))
        # preload/load/extends: nur eine feste Zeichenkette aus erlaubtem Ort
        loads = r"(?:(?<![\w.])(?<!func )(?:preload|load)|\bResourceLoader\s*\.\s*(?:load|load_threaded_request))\s*\("
        for m in re.finditer(loads, code):
            arg = re.compile(r'\s*"§(\d+)"\s*[,)]').match(code, m.end())
            if not arg:
                self.add("W3", path, "preload/load nur mit fester Zeichenkette", line_of(code, m.start()))
                continue
            value, line = strings[int(arg.group(1))]
            if not value.startswith(("res://", "uid://", "user://")) and not inside(resolve(value, folder), widget):
                self.add("W3", path, "laedt ausserhalb des Erlaubten: " + value, line)
        for m in re.finditer(r'\bextends\s+"§(\d+)"', code):
            value, line = strings[int(m.group(1))]
            if not value.startswith("res://") and not inside(resolve(value, folder), widget):
                self.add("W3", path, "erbt von ausserhalb des Erlaubten: " + value, line)
        for value, line in strings:
            self.check_literal(widget, path, value, line)
        for m in re.finditer(r'(?:\b(?:get_node|get_node_or_null|has_node|NodePath)\s*\(\s*|[$^])&?"§(\d+)"', code):
            value, line = strings[int(m.group(1))]
            if value.startswith("/"):
                self.add("W3", path, "get_node mit absolutem Pfad: " + value, line)
            elif value.startswith(".."):
                self.add("W2", path, "Knoten ausserhalb der eigenen Flaeche: " + value, line)
        for m in re.finditer(r"(?<![\w.])([A-Za-z_]\w*)", code):
            name = m.group(1)
            if name in self.autoloads:
                self.add("W3", path, "Autoload ist verboten: " + name, line_of(code, m.start()))
            elif name in self.classes and not inside(self.classes[name], widget):
                self.add("W3", path, "Klasse von ausserhalb: %s (%s)" % (name, self.classes[name]), line_of(code, m.start()))
        for m in re.finditer(r'"§(\d+)"\s*:\s*"§(\d+)"', code):
            if (strings[int(m.group(1))][0], strings[int(m.group(2))][0]) in (("msg", "command"), ("type", "command")):
                self.add("W2", path, "command-Nachricht selbst gebaut", line_of(code, m.start()))
        if manifest is not None:
            self.check_calls(path, code, strings, manifest)

    def check_literal(self, widget, path, value, line):
        if value.startswith("res://") and not (inside(resolve(value, ""), widget)
                                               or resolve(value, "") in ("widgets/shared", "widgets/" + widget)):
            self.add("W3", path, "Pfad ausserhalb von eigenem Ordner, shared/ und host/api*: " + value, line)
        if value.startswith("uid://"):
            self.add("W3", path, "uid:// ist nicht pruefbar, res://-Pfad nehmen", line)
        if value.startswith("/root"):
            self.add("W3", path, "absoluter Knotenpfad: " + value, line)
        if value.startswith("user://"):
            self.add("W6", path, "Widgets schreiben und lesen keine eigenen Dateien: " + value, line)
        if value.startswith((":l:", ":n:", ":cn:")):
            self.add("W9", path, "Spring-Bildnamen uebersetzt nur shared/: " + value, line)

    def check_calls(self, path, code, strings, manifest):
        actions = {a for a, _ in self.actions(manifest)}
        keys = {s.get("schluessel") for s in manifest.get("einstellungen", [])
                if isinstance(s, dict) and isinstance(s.get("schluessel"), str)} \
            if isinstance(manifest.get("einstellungen"), list) else set()
        for rule, call, known, what in (("W5", "bind", actions, "Aktion"), ("W6", "setting", keys, "Einstellung")):
            for m in re.finditer(r'\bapi\s*\.\s*%s\s*\(\s*&?"§(\d+)"\s*[,)]' % call, code):
                value, line = strings[int(m.group(1))]
                if value not in known:
                    self.add(rule, path, "%s nicht im Manifest: %s" % (what, value), line)

    def check_resource(self, widget, path):
        text = read(path)
        # Godot schreibt uid:// neben den Pfad; geprueft wird der Pfad.
        for m in re.finditer(r'"((?:res|user)://[^"\n]*)"', text):
            self.check_literal(widget, path, m.group(1), line_of(text, m.start()))
        folder = posixpath.dirname(os.path.relpath(path, self.client).replace(os.sep, "/"))
        for m in re.finditer(r'\bpath="([^"\n]+)"', text):
            if "://" not in m.group(1) and not inside(resolve(m.group(1), folder), widget):
                self.add("W3", path, "laedt ausserhalb des Erlaubten: " + m.group(1), line_of(text, m.start()))
        for m in re.finditer(r'type="GDScript"|\bscript/source\b', text):
            self.add("W3", path, "eingebettetes Skript ist nicht pruefbar, als .gd ablegen", line_of(text, m.start()))
        for m in re.finditer(r'type="(Window|AcceptDialog|ConfirmationDialog|FileDialog)"', text):
            self.add("W11", path, "kein eigenes Fenster: " + m.group(1), line_of(text, m.start()))
        for m in re.finditer(r'type="(HTTPRequest)"', text):
            self.add("W3", path, "Netzknoten ist verboten", line_of(text, m.start()))

    def check_readme(self, path):
        if not os.path.isfile(path):
            return
        text = read(path).lower()
        for word in ("Purpose", "Template", "Function", "Deviation"):
            if word.lower() not in text:
                self.add("W1", path, "README nennt «%s» nicht" % word)

    # --- Manifest ---

    def check_manifest(self, widget, folder):
        path = os.path.join(folder, "widget.json")
        if not os.path.isfile(path):
            return None
        try:
            data = strict_json(read(path))
        except ValueError as e:
            self.add("W1", path, "ungueltiges JSON: %s" % e)
            return None
        if not isinstance(data, dict):
            self.add("W1", path, "Manifest ist kein Objekt")
            return None
        self.manifests[widget] = data
        for key in sorted(set(data) - set(FIELDS)):
            self.add("W1", path, "unbekanntes Feld: " + key)
        for key in FIELDS:
            if key not in data:
                self.add("W1", path, "Feld fehlt: " + key)
        if "id" in data and data["id"] != widget:
            self.add("W1", path, "id weicht vom Ordner ab: %r" % (data["id"],))
        if "api" in data and not (is_int(data["api"]) and data["api"] in API_VERSIONS):
            self.add("W1", path, "api muss eine bekannte Version sein %s" % (API_VERSIONS,))
        if "ebene" in data and not is_int(data["ebene"]):
            self.add("W1", path, "ebene muss eine Ganzzahl sein")
        if "default" in data and not (isinstance(data["default"], bool) or data["default"] in ("an", "aus")):
            self.add("W1", path, "default ist an oder aus (true/false)")
        if "platz" in data:
            slot = data["platz"]
            if not isinstance(slot, str) or not NAME.fullmatch(slot):
                self.add("W1", path, "platz ist kein Platzname")
            elif widget != slot and not (widget.startswith(slot + "_") and len(widget) > len(slot) + 1):
                self.add("W8", path, "id muss %s oder %s_<zusatz> sein" % (slot, slot))
        if "rechte" in data:
            rights = data["rechte"]
            if not isinstance(rights, list) or not all(isinstance(r, str) for r in rights):
                self.add("W4", path, "rechte ist eine Liste von Namen")
            else:
                for r in rights:
                    if r not in RIGHTS:
                        self.add("W4", path, "unbekanntes Recht: " + r)
                if len(rights) != len(set(rights)):
                    self.add("W4", path, "Recht doppelt")
        if "tasten" in data:
            self.check_manifest_keys(widget, path, data["tasten"])
        if "einstellungen" in data:
            self.check_settings(path, data["einstellungen"])
        if "vorlage" in data:
            text = list(all_strings(data["vorlage"]))
            if not any(re.search(r"\.lua\b", s) for s in text):
                self.add("W9", path, "vorlage nennt keine ZK-Datei (.lua)")
            if not any(re.search(r"\bv?\d+\.\d+\.\d+(\.\d+)?\b", s) for s in text):
                self.add("W9", path, "vorlage nennt keine ZK-Version")
        for s in all_strings(data):
            if "res://" in s or "uid://" in s:
                self.add("W10", path, "Manifest bleibt engine-neutral, kein Godot-Pfad: " + s)
        return data

    @staticmethod
    def entries(value):
        """tasten als Liste von Objekten oder als Objekt Aktion -> Objekt."""
        if isinstance(value, dict):
            return [dict(v, aktion=k) if isinstance(v, dict) else v for k, v in value.items()]
        return value if isinstance(value, list) else None

    def actions(self, manifest):
        return [(e["aktion"], e) for e in self.entries(manifest.get("tasten")) or []
                if isinstance(e, dict) and isinstance(e.get("aktion"), str)]

    def check_manifest_keys(self, widget, path, value):
        entries = self.entries(value)
        if entries is None:
            self.add("W5", path, "tasten ist eine Liste von Aktionen")
            return
        seen = set()
        for e in entries:
            if not isinstance(e, dict) or not isinstance(e.get("aktion"), str):
                self.add("W5", path, "Taste ohne aktion: %r" % (e,))
                continue
            action = e["aktion"]
            if not (action.startswith(widget + ".") and len(action) > len(widget) + 1):
                self.add("W5", path, "Aktion heisst %s.<name>: %s" % (widget, action))
            if action in seen:
                self.add("W5", path, "Aktion doppelt: " + action)
            seen.add(action)
            if self.key_list(e) is None:
                self.add("W5", path, "Standardtaste (taste) fehlt: " + action)
            if e.get("kontext") not in CONTEXTS:
                self.add("W5", path, "kontext ist eines von %s: %s" % (", ".join(CONTEXTS), action))

    @staticmethod
    def key_list(entry):
        value = entry.get("taste", entry.get("standard"))
        values = value if isinstance(value, list) else [value]
        return values if all(isinstance(v, str) for v in values) else None

    def check_settings(self, path, value):
        if not isinstance(value, list):
            self.add("W6", path, "einstellungen ist eine Liste")
            return
        seen = set()
        for s in value:
            if not isinstance(s, dict) or not isinstance(s.get("schluessel"), str) or not s["schluessel"]:
                self.add("W6", path, "Einstellung ohne schluessel: %r" % (s,))
                continue
            key = s["schluessel"]
            if key in seen:
                self.add("W6", path, "schluessel doppelt: " + key)
            seen.add(key)
            for extra in sorted(set(s) - set(SETTING_FIELDS)):
                self.add("W6", path, "%s: unbekanntes Feld %s" % (key, extra))
            for need in ("typ", "standard", "pfad", "quelle"):
                if need not in s:
                    self.add("W6", path, "%s: Feld fehlt: %s" % (key, need))
            kind = s.get("typ")
            if "typ" in s and kind not in SETTING_TYPES:
                self.add("W6", path, "%s: unbekannter typ %r" % (key, kind))
            for field in ("standard", "standard_macos"):
                if field in s and (kind == "bool" and not isinstance(s[field], bool) or
                                   kind == "zahl" and not (is_int(s[field]) or isinstance(s[field], float)) or
                                   kind == "liste" and not (isinstance(s[field], list) and
                                                            all(isinstance(e, str) and e for e in s[field]))):
                    self.add("W6", path, "%s: %s passt nicht zum typ %s" % (key, field, kind))
            if "pfad" in s and not (isinstance(s["pfad"], str) and s["pfad"]):
                self.add("W6", path, "%s: pfad ist der Menueort" % key)
            if "quelle" in s and s["quelle"] not in SOURCES:
                self.add("W11", path, "%s: quelle ist godot oder engine" % key)

    @staticmethod
    def default_on(manifest):
        return manifest.get("default") is True or manifest.get("default") == "an"

    def check_slots(self):
        if not self.manifests:
            return
        host = os.path.join(self.widgets_dir, "host")
        slots = platz_list(host)
        if not slots:
            self.add("W1", host, "feste Platzliste nicht gefunden (const PLAETZE/SLOTS oder plaetze.json)")
        taken = {}
        for widget, m in sorted(self.manifests.items()):
            path = os.path.join(self.widgets_dir, widget, "widget.json")
            slot = m.get("platz")
            if not isinstance(slot, str):
                continue
            if slots and slot not in slots:
                self.add("W1", path, "platz steht nicht in der Liste des Hosts: " + slot)
            if self.default_on(m):
                if slot in taken:
                    self.add("W1", path, "Platz %s hat schon ein Widget mit default an: %s" % (slot, taken[slot]))
                taken.setdefault(slot, widget)

    def behind_keys(self):
        """Pairs the host lets share a key (const BEHIND of host/keys.gd), in both orders."""
        path = os.path.join(self.widgets_dir, "host", "keys.gd")
        if not os.path.isfile(path):
            return set()
        with open(path, encoding="utf-8") as handle:
            block = re.search(r"^const BEHIND := \{([^}]*)\}", handle.read(), re.M)
        pairs = re.findall(r'"([\w.]+)"\s*:\s*"([\w.]+)"', block.group(1)) if block else []
        return set(pairs) | {(second, first) for first, second in pairs}

    def check_keys(self):
        """Gleiche Standardtaste im selben Kontext: innerhalb eines Widgets und unter allen mit default an."""
        used = {}
        behind = self.behind_keys()
        for widget, m in sorted(self.manifests.items()):
            own = {}
            for action, e in self.actions(m):
                for key in self.key_list(e) or []:
                    chord = "+".join(sorted(p.strip() for p in key.lower().split("+")))
                    if not key.strip() or e.get("kontext") not in CONTEXTS:
                        continue
                    slot = (e["kontext"], chord)
                    other = own.get(slot) or (used.get(slot) if self.default_on(m) else None)
                    if other and other != action and (action, other) not in behind:
                        self.add("W5", os.path.join(self.widgets_dir, widget, "widget.json"),
                                 "Taste %s im Kontext %s doppelt: %s und %s" % (key, slot[0], other, action))
                    own.setdefault(slot, action)
            if self.default_on(m):
                for slot, action in own.items():
                    used.setdefault(slot, action)

    # --- shared/, host/, uebriger Client, Tests, Bridge ---

    def check_common(self, part):
        """W3: shared/ kennt keine Widgets, der Host nur ueber das Manifest."""
        folder = os.path.join(self.widgets_dir, part)
        for path in walk(folder) if os.path.isdir(folder) else []:
            self.check_stranger(path, part + "/", part == "host")

    def check_app(self):
        """U8: Oberflaeche gibt es nur als Widget. client/ui/ bleibt leer (W1), und auch ausserhalb von
        client/widgets/ nennt kein Code ein Widget; es laedt nur der Host (W3)."""
        old = os.path.join(self.client, "ui")
        for path in walk(old) if os.path.isdir(old) else []:
            self.add("W1", path, "client/ui/ ist aufgeloest: Oberflaeche als Widget unter client/widgets/")
        for path in walk(self.client):
            if not path.startswith(self.widgets_dir + os.sep):
                self.check_stranger(path, "Client ausserhalb von widgets/", False)

    def check_stranger(self, path, who, is_host):
        """Code, der kein Widget ist, verweist auf keines (W3). W4: der Host laedt nichts aus user://."""
        if os.path.splitext(path)[1] not in CODE_SUFFIX:
            return
        rel = posixpath.dirname(os.path.relpath(path, self.client).replace(os.sep, "/"))
        if path.endswith(".gd"):
            code, strings = lex(read(path))
            for name, where in self.classes.items():
                m = re.search(r"(?<![\w.])%s\b" % name, code)
                if m and where.split("/")[:1] == ["widgets"] and where.split("/")[1] in self.widgets:
                    self.add("W3", path, "%s kennt Widgets nicht beim Namen: %s" % (who, name), line_of(code, m.start()))
        else:
            text = read(path)
            strings = [(m.group(1), line_of(text, m.start())) for m in re.finditer(r'"([^"\n]*)"', text)]
        for value, line in strings:
            if value.startswith(("res://", "../")) or value.startswith("widgets/") and value.endswith(CODE_SUFFIX):
                target = resolve(value, rel).split("/")
                if len(target) > 1 and target[0] == "widgets" and (target[1] in self.widgets
                        or len(target) > 2 and target[1] not in COMMON and "%" not in target[1] and "{" not in target[1]):
                    self.add("W3", path, "%s verweist fest auf ein Widget: %s" % (who, value), line)
            if is_host and value.startswith("user://") \
                    and (value.startswith("user://widgets/") or value.endswith((".gd", ".tscn", ".pck"))):
                self.add("W4", path, "Nutzer-Widgets aus user:// sind aus: " + value, line)

    def check_play_test(self):
        """W7: Pruefpunkte eines Widgets laufen ueber host.widget(id), nie ueber Felder von main."""
        path = os.path.join(self.client, "play_test.gd")
        if not os.path.isfile(path) or not self.widgets:
            return
        code = lex(read(path))[0]
        for m in re.finditer(r"\bmain\s*\.\s*(%s)\b" % "|".join(map(re.escape, self.widgets)), code):
            self.add("W7", path, "ueber host.widget(\"%s\") ansprechen, nicht %s" % (m.group(1), m.group(0)),
                     line_of(code, m.start()))

    def check_bridge(self):
        """W12: Wer in der Bridge Befehle ausgibt, fragt zuerst CommandNotify und spiegelt die Auswahl."""
        path = os.path.join(self.root, "bridge", "recoil", "zkg_bridge.lua")
        if not os.path.isfile(path):
            return
        # Kommentare entfernen, Zeilen erhalten
        code = re.sub(r"--\[\[.*?\]\]", lambda m: "\n" * m.group(0).count("\n"), read(path), flags=re.S)
        code = re.sub(r"--[^\n]*", "", code)
        heads = list(re.finditer(r"^(?:local\s+)?function\s+([\w.:]+)", code, re.M))
        blocks = []
        for h in heads:
            first = code[h.start():].split("\n", 1)[0]
            if re.search(r"\bend\s*$", first):
                blocks.append((h.group(1), h.start(), h.start() + len(first)))
                continue
            close = re.compile(r"^end\b", re.M).search(code, h.end())
            blocks.append((h.group(1), h.start(), close.end() if close else len(code)))
        notify = [name for name, a, b in blocks if "CommandNotify" in code[a:b]]
        # Spiegel-Helfer: setzt selbst die Auswahl auf seinen ersten Parameter (eine Stufe, nicht weiter).
        mirror = []
        for name, a, b in blocks:
            p = re.match(r"(?:local\s+)?function\s+[\w.:]+\s*\(\s*(\w+)", code[a:b])
            if p and re.search(r"\bSpring\.SelectUnitArray\s*\(\s*%s\s*\)" % p.group(1), code[a:b]):
                mirror.append(name)
        # Who reaches the automatic orders: every mention of these names counts, also a string (Avoid.guarded).
        for target, callers in AUTOMATIC_CALLERS.items():
            for m in re.finditer(AUTOMATIC_MENTIONS.get(target, r"\b%s\b" % re.escape(target)), code):
                inside = [(n, a) for n, a, b in blocks if a <= m.start() < b]
                name, start = inside[0] if inside else (None, 0)
                if name is not None and name.endswith(target) and "\n" not in code[start:m.start()]:
                    continue  # the head of its own definition
                if name not in callers:
                    self.add("W12", path, "only %s may use %s, not %s" % (
                        ", ".join(callers), target, name or "code outside a function"), line_of(code, m.start()))
        for m in re.finditer(r"\bGiveOrder\w*\s*\(", code):
            name, block = next(((n, (a, b)) for n, a, b in blocks if a <= m.start() < b), (None, None))
            line = line_of(code, m.start())
            if name in AUTOMATIC:
                # Automatic orders of a unit behaviour are no client commands: only the one pinned order.
                pattern, order = AUTOMATIC[name]
                if not re.match(r"GiveOrderToUnit\s*\(\s*\w+\s*,\s*" + pattern, code[m.start():]):
                    self.add("W12", path, "automatic function %s may only give %s" % (name, order), line)
                continue
            if not block:
                self.add("W12", path, "Befehl ausserhalb einer Funktion", line)
                continue
            before = code[block[0]:m.start()]
            if "CommandNotify" not in before and not any(re.search(r"(?<![\w.:])%s\s*\(" % re.escape(n),
                    before.split("\n", 1)[-1]) for n in notify):
                self.add("W12", path, "Befehl ohne vorheriges widgetHandler:CommandNotify", line)
            # Ein Helferaufruf zaehlt nur vor der Ausgabe und nicht leer: "()" und "({})" spiegeln nichts.
            if "SelectUnitArray" not in code[block[0]:block[1]] and not any(re.search(
                    r"(?<![\w.:])%s\s*\((?!\s*(?:\{\s*\}\s*)?\))" % re.escape(n),
                    before.split("\n", 1)[-1]) for n in mirror):
                self.add("W12", path, "Befehlsfunktion spiegelt die Auswahl nicht (Spring.SelectUnitArray, direkt "
                                      "oder ueber einen Helfer vor der Ausgabe)", line)


# Unit behaviour in the bridge which gives orders on its own (ZKG-121, avoid anti air): function -> pattern of the
# only order it may give (after the unit) and its description. They put a move in front of a unit's queue and take
# it back; they are not orders of the player.
AUTOMATIC = {
    "Avoid.insertMove": (r"CMD\.INSERT\s*,\s*\{\s*0\s*,\s*CMD\.MOVE\s*,\s*CMD\.OPT_INTERNAL\s*,",
                         "CMD.INSERT of an internal CMD.MOVE at the front"),
    "Avoid.removeMove": (r"CMD\.REMOVE\s*,", "CMD.REMOVE"),
    # ZKG-188, both as the original Zero-K widgets give them, past CommandNotify: the building starter removes the
    # order of a started construction, the build height gives the terraform order of the player's build click.
    "ZkState.removeStarted": (r"CMD\.REMOVE\s*,", "CMD.REMOVE"),
    "ZkState.terraform": (r"ZkState\.CMD_TERRAFORM\s*,", "the terraform order of the game rules"),
}
# Name of an automatic order function -> the only functions which may mention it.
AUTOMATIC_CALLERS = {"insertMove": ("Avoid.steer",), "removeMove": ("Avoid.steer", "Avoid.takeBack"),
                     "removeStarted": ("widget:GameFrame",), "ZkState.terraform": ("handleCommand",)}
# "terraform" is also an ordinary word (messages of the bridge): only a field access on any name (ZkState.terraform,
# an alias of ZkState) or a string of exactly that name (ZkState["terraform"], ZkState.guarded("terraform")) counts.
# A computed name ("terra" .. "form") is beyond this text check.
AUTOMATIC_MENTIONS = {"ZkState.terraform":
                      r"""(?<!\.)[.:]\s*terraform\b|(["'])terraform\1|\[(=*)\[terraform\]\2\]"""}


def check(root):
    return Checker(root).run()


# --- Selbsttest -------------------------------------------------------------------------------------------

GOOD_MANIFEST = {
    "id": "economy", "api": 1, "platz": "economy", "ebene": 10, "default": True, "rechte": ["zustand"],
    "tasten": [{"aktion": "economy.toggle", "taste": "Ctrl+E", "kontext": "global"}],
    "einstellungen": [{"schluessel": "show_storage", "typ": "bool", "standard": True, "standard_macos": False,
                       "pfad": "HUD/Wirtschaft", "quelle": "godot"}],
    "vorlage": {"dateien": ["LuaUI/Widgets/gui_chili_economy_panel2.lua"], "version": "v1.14.10.3"},
}

GOOD_WIDGET = '''extends "res://widgets/host/api_widget.gd"
# Kommentar: FileAccess, KEY_B, res://net und state.x = 1 sind hier erlaubt.
const Style := preload("res://widgets/shared/style.gd")
const Part := preload("part.gd")
var button_state := {}
var rows := []

func start() -> void:
	api.bind("economy.toggle", _toggle)
	visible = api.setting("show_storage")
	button_state.open = true
	var ids: Array = api.state.selected.filter(func(id): return id > 0)
	if api.state.result == "won" and api.state.frame >= 1:
		rows.append(ids)
	get_node("Box/Label").text = "# kein Kommentar"
	api.set_state("repeat", 1)

func load(data) -> void:
	data.load(1)

func _toggle() -> void:
	visible = not visible

func _gui_input(event: InputEvent) -> void:
	accept_event()
'''

GOOD_BRIDGE = '''local function ask(id)
	return widgetHandler:CommandNotify(id, {}, {})
end
local function handle(msg)
	Spring.SelectUnitArray(msg.units)
	local taken = ask(msg.id)
	for _, u in ipairs(msg.units) do
		if not taken then Spring.GiveOrderToUnit(u, 1, {}, 0) end
	end
end
'''

# Wie die Bridge: die Auswahl setzt ein Helfer.
MIRROR_CALL = "\tmirror(msg.units)\n"
HELPER_BRIDGE = GOOD_BRIDGE.replace(
    "local function handle(msg)\n\tSpring.SelectUnitArray(msg.units)\n",
    "local function mirror(ids)\n\tSpring.SelectUnitArray(ids)\nend\nlocal function handle(msg)\n" + MIRROR_CALL)


AUTO_BRIDGE = HELPER_BRIDGE + """function Avoid.insertMove(u, x)
\tSpring.GiveOrderToUnit(u, CMD.INSERT, { 0, CMD.MOVE, CMD.OPT_INTERNAL, x }, CMD.OPT_ALT)
end
function Avoid.removeMove(u, tag)
\tSpring.GiveOrderToUnit(u, CMD.REMOVE, { tag }, 0)
end
function Avoid.takeBack(u, tag)
\tAvoid.removeMove(u, tag)
end
function Avoid.steer(u)
\tAvoid.insertMove(u, 1)
\tAvoid.removeMove(u, 2)
end
"""


def automatic(old, new):
    assert AUTO_BRIDGE.count(old) == 1, old
    return {"bridge/recoil/zkg_bridge.lua": AUTO_BRIDGE.replace(old, new)}


def helper(old, new):
    assert HELPER_BRIDGE.count(old) == 1, old
    return {"bridge/recoil/zkg_bridge.lua": HELPER_BRIDGE.replace(old, new)}


TERRAFORM_BRIDGE = HELPER_BRIDGE + """function ZkState.terraform(u, params)
\tSpring.GiveOrderToUnit(u, ZkState.CMD_TERRAFORM, params, 0)
end
local function handleCommand(msg)
\tlocal ok = pcall(ZkState.terraform, msg.units[1], {})
\tif not ok then Spring.Echo("terraform error: ") end
end
"""


def terraform_caller(line):
    """A further function which reaches the terraform order."""
    return {"bridge/recoil/zkg_bridge.lua": TERRAFORM_BRIDGE + "function widget:UnitTaken(u)\n\t%s\nend\n" % line}


GOOD_TREE = {
    "client/project.godot": '[autoload]\nGlobals="*res://state/globals.gd"\n',
    "client/state/world_state.gd": "class_name WorldStateX\nextends RefCounted\n",
    "client/play_test.gd": 'func t():\n\tvar w = main.host.widget("economy")\n',
    "client/widgets/shared/style.gd": 'const A := preload("res://widgets/shared/theme.gd")\n',
    "client/widgets/host/api_widget.gd": "extends Control\nvar api\n",
    "client/widgets/host/host.gd": 'const PLAETZE := ["economy", "orders"]\nconst KEYS := "user://keys.cfg"\n'
        'func f(id):\n\tvar x = KEY_B\n\tFileAccess.open("user://widgets.cfg", 1)\n'
        '\treturn load("res://widgets/%s/widget.gd" % id)\n',
    "client/widgets/economy/widget.json": json.dumps(GOOD_MANIFEST),
    "client/widgets/economy/widget.gd": GOOD_WIDGET,
    "client/widgets/economy/part.gd": "extends RefCounted\n",
    "client/widgets/economy/panel.tscn": '[gd_scene format=3 uid="uid://abc"]\n'
        '[ext_resource type="Script" uid="uid://def" path="res://widgets/economy/part.gd" id="1"]\n',
    "client/widgets/economy/README.md": "# Economy\nPurpose, ZK template, Functions, Deviations.\n",
    "client/main.gd": 'const Host := preload("res://widgets/host/host.gd")\n'
        'const Style := preload("widgets/shared/style.gd")\n',
    "bridge/recoil/zkg_bridge.lua": GOOD_BRIDGE,
}

W = "client/widgets/economy/widget.gd"
M = "client/widgets/economy/widget.json"


def code(line):
    """Zeile in einer Funktion an das gute Widget anhaengen."""
    return {W: GOOD_WIDGET + "\nfunc bad():\n\t%s\n" % line}


def top(line):
    return {W: GOOD_WIDGET + "\n%s\n" % line}


def manifest(**change):
    data = dict(GOOD_MANIFEST, **change)
    return {M: json.dumps({k: v for k, v in data.items() if v is not None})}


def setting(**change):
    return manifest(einstellungen=[dict(GOOD_MANIFEST["einstellungen"][0], **change)])


def key(**change):
    return manifest(tasten=[dict(GOOD_MANIFEST["tasten"][0], **change)])


def second(widget="economy_alt", **change):
    """Zweites gueltiges Widget neben economy."""
    data = dict(GOOD_MANIFEST, id=widget, default=False, tasten=[], einstellungen=[])
    data.update(change)
    base = "client/widgets/%s/" % widget
    return {base + "widget.json": json.dumps(data), base + "README.md": GOOD_TREE["client/widgets/economy/README.md"],
            base + "widget.gd": 'extends "res://widgets/host/api_widget.gd"\n'}


def key_clash(**change):
    return second(tasten=[{"aktion": "economy_alt.x", "taste": "e + ctrl", "kontext": "global"}], **change)


# (Regel, Aenderung am guten Baum; None loescht die Datei)
BAD = [
    ("W1", {M: None}), ("W1", {W: None}), ("W1", {"client/widgets/economy/README.md": None}),
    ("W1", {"client/widgets/economy/README.md": "# leer\n"}), ("W1", {"client/widgets/lose.gd": ""}),
    ("W1", {M: "{kaputt"}), ("W1", {M: '{"id": "economy", "id": "economy"}'}),
    ("W1", manifest(extra=1)), ("W1", manifest(ebene=None)), ("W1", manifest(id="orders")), ("W1", manifest(api=2)),
    ("W1", manifest(api=True)), ("W1", manifest(ebene="1")), ("W1", manifest(default="ja")),
    ("W1", manifest(platz="unbekannt")), ("W1", second(default=True)),
    ("W1", {"client/widgets/host/host.gd": "extends Node\n"}), ("W1", {W: "extends Control\n"}),
    ("W1", {"client/widgets/economy/native.gdextension": ""}),
    ("W2", top("func _input(e):\n\tpass")), ("W2", top("func _unhandled_key_input(e):\n\tpass")),
    ("W2", code("var x = Input.is_key_pressed(1)")), ("W2", code("api.state.selected = []")),
    ("W2", code('state.units[1]["hp"] = 0')), ("W2", code("state.economy.metal += 1")),
    ("W2", code("api.state.selected.append(1)")), ("W2", code("state.select([1])")),
    ("W2", code('var m = {"msg": "command"}')), ("W2", code('var n = find_child("x")')),
    ("W2", code('get_tree().get_nodes_in_group("hud")')),
    ("W2", code('get_node("../orders").hide()')), ("W2", code("get_parent().get_child(0).hide()")),
    ("W3", {"client/widgets/economy/panel.tscn": '[ext_resource path="../orders/widget.gd" id="1"]\n'}),
    ("W3", top('const N := preload("res://net/bridge_link.gd")')), ("W3", top('const S := preload("../orders/widget.gd")')),
    ("W3", top('const S := preload("res://widgets/shared/../../main.gd")')),
    ("W3", top('const H := preload("res://widgets/host/host.gd")')), ("W3", code("var s = load(path)")),
    ("W3", code('var s = load("res://widgets/shared/" + path)')),
    ("W3", code('ResourceLoader.load("res://view/hud.gd")')), ("W3", code('var p = "res://input/controls.gd"')),
    ("W3", code('var p = "uid://abc"')), ("W3", code("get_tree().root.add_child(self)")),
    ("W3", code('get_node("/root/Main")')), ("W3", code("var m = $/root/Main")), ("W3", code('var m = $"/root/Main"')),
    ("W3", code("Globals.x = 1")), ("W3", code("var w: WorldStateX = null")),
    ("W3", code('FileAccess.open("a", 1)')), ("W3", code('DirAccess.open("a")')), ("W3", code('OS.execute("ls", [])')),
    ("W3", code("add_child(HTTPRequest.new())")), ("W3", code("var t = StreamPeerTCP.new()")),
    ("W3", code("var u = PacketPeerUDP.new()")),
    ("W3", {"client/widgets/economy/panel.tscn": '[ext_resource path="res://ui/perf.gd" id="1"]\n'}),
    ("W3", {"client/widgets/economy/panel.tscn": '[sub_resource type="GDScript" id="1"]\n'}),
    ("W3", {"client/widgets/shared/style.gd": 'const E := preload("res://widgets/economy/widget.gd")\n'}),
    ("W3", {"client/widgets/host/host.gd": GOOD_TREE["client/widgets/host/host.gd"] +
            'const E := preload("res://widgets/economy/widget.gd")\n'}),
    ("W1", {"client/ui/panel.gd": "extends Control\n"}), ("W1", {"client/ui/sub/menu.tscn": ""}),
    ("W3", {"client/main.gd": 'const E := preload("res://widgets/economy/widget.gd")\n'}),
    ("W3", {"client/main.gd": 'const E := preload("widgets/economy/part.gd")\n'}),
    ("W3", {"client/input/controls.gd": 'var e = load("../widgets/economy/part.gd")\n'}),
    ("W3", {"client/main.tscn": '[ext_resource path="res://widgets/economy/panel.tscn" id="1"]\n'}),
    ("W3", {"client/widgets/economy/part.gd": "class_name EconomyPart\nextends RefCounted\n",
            "client/view/hud.gd": "var p: EconomyPart\n"}),
    ("W4", manifest(rechte=["zustand", "dateien"])), ("W4", manifest(rechte="zustand")),
    ("W4", manifest(rechte=["welt", "welt"])),
    ("W4", {"client/widgets/host/loader.gd": 'const D := "user://widgets/"\n'}),
    ("W5", code("if x == KEY_B: pass")), ("W5", code("var e := InputEventKey.new()")),
    ("W5", code('api.bind("economy.fehlt", bad)')), ("W5", key(aktion="toggle")), ("W5", key(kontext="ueberall")),
    ("W5", key(taste=None)), ("W5", manifest(tasten=GOOD_MANIFEST["tasten"] * 2)),
    ("W5", manifest(tasten=GOOD_MANIFEST["tasten"] + [{"aktion": "economy.b", "taste": "ctrl+e", "kontext": "global"}])),
    ("W5", key_clash(default=True, platz="economy_alt")),
    # a BEHIND pair of the host frees only the two actions it names
    ("W5", dict(key_clash(default=True, platz="economy_alt"),
                **{"client/widgets/host/keys.gd": 'const BEHIND := {"economy_alt.x": "economy.other"}\n'})),
    ("W6", code('api.setting("fehlt")')), ("W6", setting(typ="text")), ("W6", setting(standard="ja")),
    ("W6", setting(extra=1)), ("W6", manifest(einstellungen=[{"schluessel": "a"}])),
    ("W6", setting(standard_macos="ja")),
    ("W6", manifest(einstellungen=GOOD_MANIFEST["einstellungen"] * 2)), ("W6", code("var c := ConfigFile.new()")),
    ("W6", code('var p = "user://economy.cfg"')),
    ("W7", {"client/play_test.gd": "func t():\n\tvar w = main.economy\n"}),
    ("W8", manifest(platz="orders")), ("W8", second("Economy_Alt")),
    ("W8", {"client/widgets/economy/Teil.gd": ""}),
    ("W9", manifest(vorlage="gui_x.lua")), ("W9", manifest(vorlage="v1.14.10.3")),
    ("W9", {"client/widgets/economy/gui.lua": ""}), ("W9", {"client/widgets/economy/icon.png": ""}),
    ("W9", code('var i = ":n:LuaUI/x.png"')), ("W9", code('Image.load_from_file("x")')),
    ("W10", manifest(vorlage=["res://x.lua", "v1.14.10.3"])),
    ("W11", setting(quelle="datei")), ("W11", code("add_child(AcceptDialog.new())")),
    ("W11", {"client/widgets/economy/panel.tscn": '[node name="x" type="Window"]\n'}),
    ("W12", {"bridge/recoil/zkg_bridge.lua": GOOD_BRIDGE.replace("local taken = ask(msg.id)", "local taken = false")}),
    ("W12", {"bridge/recoil/zkg_bridge.lua": GOOD_BRIDGE.replace("Spring.SelectUnitArray(msg.units)", "")}),
    ("W12", {"bridge/recoil/zkg_bridge.lua": GOOD_BRIDGE + "local function direct(u)\n"
             "\t-- CommandNotify\n\tSpring.GiveOrderToUnit(u, 1, {}, 0)\nend\n"}),
    # Helferweg: Helfer ohne Spiegelung, kein Aufruf, nur leer, nur Kommentar, fremde Methode, erst nach
    # der Ausgabe, nur ueber eine zweite Stufe.
    ("W12", automatic("u, CMD.INSERT,", "u, CMD.STOP,")),
    ("W12", automatic("u, CMD.REMOVE, { tag }", "u, cmd, { tag }")),
    ("W12", automatic("function Avoid.removeMove(", "function Avoid.dropMove(")),
    ("W12", automatic("\tSpring.GiveOrderToUnit(u, CMD.REMOVE,", "\tSpring.GiveOrderToUnitArray(u, CMD.REMOVE,")),
    ("W12", automatic("0, CMD.MOVE, CMD.OPT_INTERNAL,", "0, CMD.SELFD, CMD.OPT_INTERNAL,")),
    ("W12", automatic("CMD.MOVE, CMD.OPT_INTERNAL,", "CMD.MOVE, 0,")),
    ("W12", automatic("{ 0, CMD.MOVE,", "{ -1, CMD.MOVE,")),
    ("W12", automatic("\tlocal taken = ask(msg.id)\n", "\tlocal taken = ask(msg.id)\n\tAvoid.insertMove(msg.units[1], 0)\n")),
    ("W12", automatic("\tlocal taken = ask(msg.id)\n", "\tlocal taken = ask(msg.id)\n\tlocal go = Avoid.removeMove\n")),
    ("W12", automatic("\tlocal taken = ask(msg.id)\n", "\tlocal taken = ask(msg.id)\n\tAvoid.guarded(\"insertMove\", 1, 0)\n")),
    ("W12", automatic("function Avoid.takeBack(u, tag)\n\tAvoid.removeMove(u, tag)",
                      "function Avoid.takeBack(u, tag)\n\tAvoid.insertMove(u, tag)")),
    ("W12", helper("\tSpring.SelectUnitArray(ids)\n", "")),
    ("W12", helper("Spring.SelectUnitArray(ids)", "Spring.SelectUnitArray({})")),
    ("W12", helper(MIRROR_CALL, "")), ("W12", helper(MIRROR_CALL, "\tmirror({})\n")),
    ("W12", helper(MIRROR_CALL, "\tmirror()\n")), ("W12", helper(MIRROR_CALL, "\t-- mirror(msg.units)\n")),
    ("W12", helper(MIRROR_CALL, "\tother.mirror(msg.units)\n")),
    ("W12", helper(MIRROR_CALL + "\tlocal taken = ask(msg.id)\n\tfor _, u in ipairs(msg.units) do\n"
                   "\t\tif not taken then Spring.GiveOrderToUnit(u, 1, {}, 0) end\n\tend\n",
                   "\tlocal taken = ask(msg.id)\n\tfor _, u in ipairs(msg.units) do\n"
                   "\t\tif not taken then Spring.GiveOrderToUnit(u, 1, {}, 0) end\n\tend\n" + MIRROR_CALL)),
    ("W12", helper("local function handle(msg)\n" + MIRROR_CALL,
                   "local function restore(msg)\n" + MIRROR_CALL + "end\nlocal function handle(msg)\n"
                   "\trestore(msg)\n")),
] + [("W12", terraform_caller(line)) for line in (
    "ZkState.terraform(u, {})", 'ZkState.guarded("terraform", u, {})', "ZkState.guarded('terraform', u, {})",
    'ZkState["terraform"](u, {})', "ZkState['terraform'](u, {})", "ZkState[ [[terraform]] ](u, {})",
    "ZkState[ [==[terraform]==] ](u, {})", "local state = ZkState state . terraform(u, {})")]

# Erlaubte Faelle, die keinen Befund geben duerfen.
ALLOWED = [
    {}, {"bridge/recoil/zkg_bridge.lua": HELPER_BRIDGE}, {"bridge/recoil/zkg_bridge.lua": AUTO_BRIDGE}, second(), key_clash(platz="economy"), manifest(default="an"),
    {"bridge/recoil/zkg_bridge.lua": TERRAFORM_BRIDGE},
    terraform_caller('Spring.Echo("terraform widgets missing", WG.Terraform_GetNextTag)'),
    manifest(tasten={"economy.toggle": {"taste": ["e", "r"], "kontext": "fokus"}}),
    manifest(einstellungen=GOOD_MANIFEST["einstellungen"] + [
        {"schluessel": "names", "typ": "liste", "standard": ["a"], "pfad": "p", "quelle": "godot"}]),
    {"client/widgets/host/host.gd": 'const SLOTS := {"economy": {"anker": "oben"}}\n'},
    {"client/widgets/host/host.gd": "extends Node\n", "client/widgets/host/plaetze.json": '["economy"]'},
    {W: 'class_name EconomyWidget\nextends "../host/api_widget.gd"\n'},
]


def build(folder, change):
    tree = dict(GOOD_TREE, **change)
    for name, text in tree.items():
        if text is None:
            continue
        path = os.path.join(folder, name)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w", encoding="utf-8") as f:
            f.write(text)


def findings_for(change):
    with tempfile.TemporaryDirectory(prefix="widget-rules-") as folder:
        build(folder, change)
        return check(folder)


def test_allowed():
    for n, change in enumerate(ALLOWED):
        found = findings_for(change)
        assert not found, "erlaubter Fall %d: %s" % (n, found)


def test_counterexamples():
    for n, (rule, change) in enumerate(BAD):
        found = findings_for(change)
        assert any(f[0] == rule for f in found), "Gegenbeispiel %d (%s) %s: %s" % (n, rule, change, found)
    assert {r for r, _ in BAD} == {"W%d" % i for i in range(1, 13)}


def test_repo_behind():
    """The repo itself lets exactly one pair of actions share a key; a further pair needs a change here."""
    with open(os.path.join(ROOT, "client", "widgets", "host", "keys.gd"), encoding="utf-8") as handle:
        blocks = re.findall(r"^const BEHIND := \{([^}]*)\}", handle.read(), re.M)
    assert [b.strip().rstrip(",") for b in blocks] == ['"orders.state_firestate": "build_menu.tab_units"'], \
        "BEHIND of host/keys.gd must name exactly orders.state_firestate / build_menu.tab_units: %s" % blocks


def main(argv):
    root = ROOT
    if argv[:1] == ["--root"] and len(argv) == 2:
        root = os.path.abspath(argv[1])
    elif argv:
        print(__doc__)
        return 2
    test_allowed()
    test_counterexamples()
    if root == ROOT:
        test_repo_behind()
    print("ok Selbsttest: %d erlaubte Faelle, %d Gegenbeispiele fuer W1-W12" % (len(ALLOWED), len(BAD)))
    checker = Checker(root)
    found = checker.run()
    for rule, path, line, message in found:
        print("FAIL %s %s%s: %s" % (rule, path, ":%d" % line if line else "", message))
    print("%s %d Widgets, %d Befunde" % ("FAIL" if found else "ok", len(checker.widgets), len(found)))
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
