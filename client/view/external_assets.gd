extends RefCounted
# Fremde Assets aus assets-extern/ (Konverter tools/zk_assets): Manifest, Gelaende, glTF-Modelle; icons (PNG).
# Liegt der Ordner nicht vor oder ist er fehlerhaft, liefern alle Abfragen leer (Platzhalter greifen).
# Inhalte gelten als fremde Daten: Typen, Groessen und Pfade werden geprueft, Pfade bleiben im Ordner.

const TexturePack := preload("res://view/texture_pack.gd")
const MAX_MANIFEST := 1024 * 1024
const MAX_HEIGHTS_SIDE := 4097
# Colour texture, both as in tools/zk_assets/maps.py: 16384 pixels per side (a 32x32 map) is the largest texture of
# the target GPUs and of a square Godot image; MAX_DDS is that DXT1 texture with all mip levels.
const MAX_DDS_SIDE := 16384
const MAX_DDS := 178957112
# Other textures are PNG: the side as images.MAX_SIDE of the converter, the bytes hold such an RGBA image unpacked.
const MAX_PNG_SIDE := 8192
const MAX_PNG := 257 * 1024 * 1024
const MAX_GLTF := 4 * 1024 * 1024
const MAX_ICON := 512 * 1024  # same limit as tools/zk_assets/icons.py
const MAX_ICON_SIDE := 512
const MAX_SOUND := 2 * 1024 * 1024  # same limit as tools/zk_assets/sounds.py
const PNG_MAGIC: PackedByteArray = [137, 80, 78, 71, 13, 10, 26, 10]

var root := ""
var manifest := {}
var scenes := {}    # defid -> Node3D (Vorlage, wird dupliziert)
var textures := {}  # Pfad -> Texture2D
var icons := {}     # [group, name] -> Texture2D or null (failures too: tiles ask every frame)
var sounds := {}    # name -> AudioStreamWAV or null

# Die Modellvorlagen sind Knoten ausserhalb des Baums: ohne free() blieben sie samt Netzen im Speicher.
func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for template in scenes.values():
			if is_instance_valid(template):
				template.free()
		scenes.clear()
		textures.clear()
		icons.clear()
		sounds.clear()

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

## "packed" allows block compression in memory (view/texture_pack.gd, start option); for model textures.
func texture(m: Dictionary, key: String, mipmaps := true, packed := false) -> Texture2D:
	var path := _path(m, m.get(key))
	if path == "":
		return null
	if textures.has(path):
		return textures[path]
	var image: Image = null
	match path.get_extension().to_lower():
		"dds":
			var bytes := _read_bytes(path, MAX_DDS)
			if _dds_fits(bytes):
				image = Image.new()
				if image.load_dds_from_buffer(bytes) != OK:
					image = null
		"png":
			image = _load_png(path, MAX_PNG, MAX_PNG_SIDE)
	if image == null or image.is_empty():
		push_warning("Assets: image missing or rejected: " + path)
		return null
	if mipmaps and not image.has_mipmaps() and not image.is_compressed():
		image.generate_mipmaps()
	if packed:
		TexturePack.pack(image, TexturePack.source_of(key))
	var tex := ImageTexture.create_from_image(image)
	textures[path] = tex
	return tex

# Checked before decoding, which allocates what the header claims: only the file the converter writes passes
# (images.dds_dxt1: DXT1 without the DX10 extension, no depth, cube faces or layers, all mip levels). The whole
# header is compared with the one for these sides, and the length must be the one these sides need.
static func _dds_fits(bytes: PackedByteArray) -> bool:
	if bytes.size() < 128:
		return false
	var height := bytes.decode_u32(12)
	var width := bytes.decode_u32(16)
	if mini(width, height) < 1 or maxi(width, height) > MAX_DDS_SIDE:
		return false
	var w := width
	var h := height
	var length := 128
	var levels := 0
	while true:
		length += maxi(1, (w + 3) >> 2) * maxi(1, (h + 3) >> 2) * 8
		levels += 1
		if w <= 1 and h <= 1:
			break
		w = maxi(1, w >> 1)
		h = maxi(1, h >> 1)
	if bytes.size() != length:
		return false
	var head := PackedByteArray()
	head.resize(128)
	head.fill(0)
	var fields := {4: 124, 8: 0xA1007, 12: height, 16: width, 20: ((width + 3) >> 2) * ((height + 3) >> 2) * 8,
		28: levels, 76: 32, 80: 4, 108: 0x401008}  # 80: the format is given as FourCC
	for at in fields:
		head.encode_u32(at, fields[at])
	for i in 4:
		head[i] = "DDS ".unicode_at(i)
		head[84 + i] = "DXT1".unicode_at(i)
	return bytes.slice(0, 128) == head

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
	var image := _load_png(path, MAX_ICON, MAX_ICON_SIDE)
	if image == null:
		push_warning("Assets: icon missing or rejected: " + path)
		return null
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)

## Reply sound by its name (manifest.json "sounds".files), null without mapping or usable file.
func sound(name: String) -> AudioStream:
	if not sounds.has(name):
		sounds[name] = _load_sound(name)
	return sounds[name]

## {"select"|"ok"|"build"|"underattack": [sound name, volume]} of a unit type, {} if unknown. Commanders that
## are only created in game share the entry "commander".
func unit_sounds(defid: String, commander := false) -> Dictionary:
	var m = manifest.get("sounds")
	if not m is Dictionary:
		return {}
	var entry = m.get("units", {}).get(defid) if m.get("units") is Dictionary else null
	if entry == null and commander:
		entry = m.get("commander")
	var out := {}
	if entry is Dictionary:
		for kind in ["select", "ok", "build", "underattack"]:
			var v = entry.get(kind)
			if v is Array and v.size() == 2 and v[0] is String and _num(v[1]) and v[1] >= 0 and v[1] <= 8:
				out[kind] = [v[0], float(v[1])]
	return out

func _load_sound(name: String) -> AudioStream:
	var m = manifest.get("sounds")
	if not m is Dictionary or not m.get("files") is Dictionary:
		return null
	var file = m["files"].get(name)
	if not file is String or not (file as String).to_lower().ends_with(".wav"):
		return null
	var path := _path(m, file)
	if path == "":
		return null
	var bytes := _read_bytes(path, MAX_SOUND)
	var stream: AudioStreamWAV = AudioStreamWAV.load_from_buffer(bytes) if _wav_fits(bytes) else null
	if stream == null:
		push_warning("Assets: sound missing or rejected: " + path)
	return stream

# Checked before decoding: RIFF WAVE with uncompressed PCM, one or two channels, 8 or 16 bit, and chunks that
# stay inside the file (the same rule as tools/zk_assets/sounds.py).
static func _wav_fits(bytes: PackedByteArray) -> bool:
	if bytes.size() < 44 or bytes.slice(0, 4).get_string_from_ascii() != "RIFF" \
			or bytes.slice(8, 12).get_string_from_ascii() != "WAVE":
		return false
	var at := 12
	var format := false
	while at + 8 <= bytes.size():
		var tag := bytes.slice(at, at + 4).get_string_from_ascii()
		var size := bytes.decode_u32(at + 4)
		if size > bytes.size() - at - 8:
			return false
		if tag == "fmt ":
			if size < 16 or bytes.decode_u16(at + 8) != 1 or not bytes.decode_u16(at + 10) in [1, 2] \
					or bytes.decode_u32(at + 12) < 1000 or bytes.decode_u32(at + 12) > 192000 \
					or not bytes.decode_u16(at + 22) in [8, 16]:
				return false
			format = true
		elif tag == "data":
			return format and size > 0
		at += 8 + size + (size & 1)
	return false

# The sides are in the header: checked before decoding, else a small PNG can claim any amount of memory.
static func _load_png(path: String, limit: int, max_side: int) -> Image:
	var bytes := _read_bytes(path, limit)
	var image := Image.new()
	if bytes.size() < 33 or bytes.slice(0, 8) != PNG_MAGIC or bytes.slice(12, 16).get_string_from_ascii() != "IHDR" \
			or not _side(bytes, 16, max_side) or not _side(bytes, 20, max_side) \
			or image.load_png_from_buffer(bytes) != OK or image.is_empty():
		return null
	return image

# Side length in the PNG header (32 bit, big endian).
static func _side(bytes: PackedByteArray, at: int, max_side: int) -> bool:
	var v := bytes[at] << 24 | bytes[at + 1] << 16 | bytes[at + 2] << 8 | bytes[at + 3]
	return v >= 1 and v <= max_side

func model_info(defid: String) -> Dictionary:
	var m = models().get(defid)
	return m if m is Dictionary and m.get("dir") is String and m.get("gltf") is String else {}

## Manifest entry of a wreck or debris model (tools/zk_assets/wrecks.py), {} if unknown or unusable.
func wreck_info(name: String) -> Dictionary:
	var all = manifest.get("wrecks")
	var m = all.get(name) if all is Dictionary else null
	return m if m is Dictionary and m.get("dir") is String and m.get("gltf") is String else {}

## New instance of a wreck model or null. Not cached: view/wrecks.gd keeps the merged mesh.
func instance_wreck(name: String) -> Node3D:
	return _load_gltf(wreck_info(name))

# Neue Instanz des glTF-Modells oder null.
func instance_model(defid: String) -> Node3D:
	if not scenes.has(defid):
		scenes[defid] = _load_model(defid)
	var template: Node3D = scenes[defid]
	return template.duplicate() if template != null else null

func _load_model(defid: String) -> Node3D:
	return _load_gltf(model_info(defid))

func _load_gltf(m: Dictionary) -> Node3D:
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
