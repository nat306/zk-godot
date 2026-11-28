extends RefCounted
# Fremde Assets aus assets-extern/ (Konverter tools/zk_assets): Manifest, Gelaende, glTF-Modelle; icons (PNG).
# Liegt der Ordner nicht vor oder ist er fehlerhaft, liefern alle Abfragen leer (Platzhalter greifen).
# Inhalte gelten als fremde Daten: Typen, Groessen und Pfade werden geprueft, Pfade bleiben im Ordner.

const MAX_MANIFEST := 1024 * 1024
const MAX_HEIGHTS_SIDE := 4097
# Colour texture, both as in tools/zk_assets/maps.py: 16384 pixels per side (a 32x32 map) is the largest texture of
# the target GPUs and of a square Godot image; MAX_DDS is that DXT1 texture with all mip levels.
const MAX_DDS_SIDE := 16384
const MAX_DDS := 178957112
const MAX_GLTF := 4 * 1024 * 1024
const MAX_ICON := 512 * 1024  # same limit as tools/zk_assets/icons.py
const MAX_ICON_SIDE := 512
const PNG_MAGIC: PackedByteArray = [137, 80, 78, 71, 13, 10, 26, 10]

var root := ""
var manifest := {}
var scenes := {}    # defid -> Node3D (Vorlage, wird dupliziert)
var textures := {}  # Pfad -> Texture2D
var icons := {}     # [group, name] -> Texture2D or null (failures too: tiles ask every frame)

# Die Modellvorlagen sind Knoten ausserhalb des Baums: ohne free() blieben sie samt Netzen im Speicher.
func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for template in scenes.values():
			if is_instance_valid(template):
				template.free()
		scenes.clear()
		textures.clear()
		icons.clear()

static func open(path: String, disabled: bool) -> RefCounted:
	var a = load("res://view/external_assets.gd").new()
	if disabled:
		print("Assets: abgeschaltet (--no-assets)")
		return a
	if path == "":
		path = ProjectSettings.globalize_path("res://").path_join("../assets-extern")
	path = path.simplify_path()
	var text := _read_text(path.path_join("manifest.json"), MAX_MANIFEST)
	var data = JSON.parse_string(text) if text != "" else null
	if data is Dictionary and _int_in(data.get("format"), 1, 1):
		a.root = path
		a.manifest = data
		print("Assets: %s (%d Modelle, %d Karten)" % [path, a.models().size(), a.maps().size()])
	else:
		print("Assets: keine unter %s, Platzhalter" % path)
	return a

func ok() -> bool:
	return root != ""

func maps() -> Dictionary:
	return manifest.get("maps") if manifest.get("maps") is Dictionary else {}

func models() -> Dictionary:
	return manifest.get("models") if manifest.get("models") is Dictionary else {}

# Kartenbeschreibung zu hello.map; leer, wenn unbekannt oder unpassend zur Kartengroesse.
func map_for(name: String, size: Vector2) -> Dictionary:
	var m = maps().get(name)
	if not m is Dictionary or not m.get("size") is Array or m["size"].size() != 2:
		return {}
	if not (_num(m["size"][0]) and _num(m["size"][1])):
		return {}
	if Vector2(m["size"][0], m["size"][1]) != size:
		push_warning("Assets: Karte %s hat andere Groesse" % name)
		return {}
	var h = m.get("heights")
	if not h is Dictionary or not _int_in(h.get("width"), 2, MAX_HEIGHTS_SIDE) or not _int_in(h.get("height"), 2, MAX_HEIGHTS_SIDE):
		return {}
	return m

# Hoehen als Float-Feld (Zeile = z); leer bei Fehler.
func heights(m: Dictionary) -> PackedFloat32Array:
	var h: Dictionary = m["heights"]
	var w := int(h["width"])
	var d := int(h["height"])
	var bytes := _read_bytes(_path(m, h.get("file")), w * d * 2)
	if bytes.size() != w * d * 2 or not (_num(h.get("min")) and _num(h.get("max"))):
		return PackedFloat32Array()
	var lo: float = h["min"]
	var scale: float = (float(h["max"]) - lo) / 65535.0
	var out := PackedFloat32Array()
	out.resize(w * d)
	for i in w * d:
		out[i] = lo + bytes.decode_u16(i * 2) * scale
	return out

func texture(m: Dictionary, key: String, mipmaps := true) -> Texture2D:
	var path := _path(m, m.get(key))
	if path == "":
		return null
	if textures.has(path):
		return textures[path]
	var image: Image = null
	if path.get_extension().to_lower() == "dds":
		var bytes := _read_bytes(path, MAX_DDS)
		if bytes.size() > 128 and _dds_fits(bytes):
			image = Image.new()
			if image.load_dds_from_buffer(bytes) != OK:
				image = null
	else:
		image = Image.load_from_file(path)
	if image == null or image.is_empty():
		push_warning("Assets: Bild fehlt oder kaputt: " + path)
		return null
	if mipmaps and not image.has_mipmaps() and not image.is_compressed():
		image.generate_mipmaps()
	var tex := ImageTexture.create_from_image(image)
	textures[path] = tex
	return tex

# Height and width in the DDS header: checked before decoding, which allocates what the header claims.
static func _dds_fits(bytes: PackedByteArray) -> bool:
	for at in [12, 16]:
		var side := bytes.decode_u32(at)
		if side < 1 or side > MAX_DDS_SIDE:
			return false
	return true

# Build picture (group "builds", name = defid) or command icon ("commands", path without suffix); else null.
func icon(group: String, name: String) -> Texture2D:
	var key := [group, name]
	if not icons.has(key):
		icons[key] = _load_icon(group, name)
	return icons[key]

func _load_icon(group: String, name: String) -> Texture2D:
	var m = manifest.get("icons")
	if not m is Dictionary or not m.get(group) is Dictionary:
		return null
	var file = m[group].get(name)
	if not file is String or not (file as String).to_lower().ends_with(".png"):
		return null
	var path := _path(m, file)
	if path == "":
		return null
	# Dimensions are in the header: check before decoding, else a small PNG can claim any amount of memory.
	var bytes := _read_bytes(path, MAX_ICON)
	var image := Image.new()
	if bytes.size() < 33 or bytes.slice(0, 8) != PNG_MAGIC or bytes.slice(12, 16).get_string_from_ascii() != "IHDR" \
			or not _side(bytes, 16) or not _side(bytes, 20) or image.load_png_from_buffer(bytes) != OK or image.is_empty():
		push_warning("Assets: icon missing or rejected: " + path)
		return null
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)

# Side length in the PNG header (32 bit, big endian).
static func _side(bytes: PackedByteArray, at: int) -> bool:
	var v := bytes[at] << 24 | bytes[at + 1] << 16 | bytes[at + 2] << 8 | bytes[at + 3]
	return v >= 1 and v <= MAX_ICON_SIDE

func model_info(defid: String) -> Dictionary:
	var m = models().get(defid)
	return m if m is Dictionary and m.get("dir") is String and m.get("gltf") is String else {}

# Neue Instanz des glTF-Modells oder null.
func instance_model(defid: String) -> Node3D:
	if not scenes.has(defid):
		scenes[defid] = _load_model(defid)
	var template: Node3D = scenes[defid]
	return template.duplicate() if template != null else null

func _load_model(defid: String) -> Node3D:
	var m := model_info(defid)
	var path := _path(m, m.get("gltf"))
	if path == "":
		return null
	# Materialien und Bilder des glTF entfallen: der Client setzt eigene (team_unit.gdshader) und laedt
	# die Texturen selbst; so liegen sie nicht doppelt im Speicher.
	var data = JSON.parse_string(_read_text(path, MAX_GLTF))
	if not data is Dictionary:
		push_warning("Assets: glTF nicht lesbar: " + path)
		return null
	var buffers = data.get("buffers")
	if not buffers is Array or buffers.size() != 1 or not buffers[0] is Dictionary or not buffers[0].get("uri") is String \
			or not (buffers[0]["uri"] as String).is_valid_filename() or (buffers[0]["uri"] as String).begins_with("."):
		push_warning("Assets: glTF-Puffer abgelehnt: " + path)
		return null
	for key in ["materials", "textures", "images", "samplers"]:
		data.erase(key)
	for mesh in data.get("meshes", []) if data.get("meshes") is Array else []:
		for prim in mesh.get("primitives", []) if mesh is Dictionary and mesh.get("primitives") is Array else []:
			if prim is Dictionary:
				prim.erase("material")
	var doc := GLTFDocument.new()
	var gstate := GLTFState.new()
	if doc.append_from_buffer(JSON.stringify(data).to_utf8_buffer(), path.get_base_dir() + "/", gstate) != OK:
		push_warning("Assets: glTF nicht lesbar: " + path)
		return null
	var scene = doc.generate_scene(gstate)
	if not scene is Node3D:
		return null
	return scene

func _path(m: Dictionary, file) -> String:
	if not file is String or file == "" or not m.get("dir") is String:
		return ""
	var rel: String = (m["dir"] as String).path_join(file)
	if rel.is_absolute_path() or ".." in rel.split("/") or "\\" in rel or ":" in rel:
		push_warning("Assets: Pfad abgelehnt: " + rel)
		return ""
	return root.path_join(rel)

static func _int_in(v, lo: int, hi: int) -> bool:
	return (v is float or v is int) and float(v) == floorf(float(v)) and v >= lo and v <= hi

static func _num(v) -> bool:
	return (v is float or v is int) and is_finite(float(v))

static func _read_text(path: String, limit: int) -> String:
	var bytes := _read_bytes(path, limit)
	return bytes.get_string_from_utf8()

static func _read_bytes(path: String, limit: int) -> PackedByteArray:
	if path == "" or not FileAccess.file_exists(path):
		return PackedByteArray()
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null or f.get_length() > limit:
		return PackedByteArray()
	return f.get_buffer(f.get_length())
