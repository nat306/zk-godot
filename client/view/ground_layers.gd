extends RefCounted
# Photo-scanned ground layers (CC0, ambientCG; see assets-extern/HERKUNFT.csv) as texture arrays for
# terrain_pbr.gdshader: colour, normal (OpenGL) and height per layer, plus the linear mean colour of each layer
# (the shader divides by it, so a photo only varies the ground colour) and the art tone of the layer.
# Without the files the terrain keeps the procedural shader (terrain.gdshader) and a warning says why.

const LAYERS := ["Ground054", "Gravel022", "Rock023", "Rock029"]  # dust, gravel, bedrock, cliff
const TexturePack := preload("res://view/texture_pack.gd")
# Per shader parameter: file, format after loading, kind of data for the block compression.
const MAPS := {"layer_albedo": ["Color", Image.FORMAT_RGB8, Image.COMPRESS_SOURCE_SRGB],
	"layer_normal": ["NormalGL", Image.FORMAT_RGB8, Image.COMPRESS_SOURCE_NORMAL],
	"layer_height": ["Displacement", Image.FORMAT_R8, Image.COMPRESS_SOURCE_GENERIC]}
const SIDE := 1024
const MAX_BYTES := 8 * 1024 * 1024
# Art direction, per layer in the order of LAYERS: tint on top of the ground colour that the shader derives from
# the map. The accepted look (ZKG-145) has warm gravel and bright cliffs; tune here, the means stay measured.
const TONES := [Vector3(0.922, 0.928, 0.964), Vector3(1.182, 1.675, 2.052), Vector3(0.967, 1.059, 1.220),
	Vector3(1.858, 1.775, 1.958)]

static var _cache := {}  # asset root -> shader parameters, empty if the layers could not be loaded

static func textures(root: String) -> Dictionary:
	if root == "":
		return {}
	if _cache.has(root):
		return _cache[root]
	var out := {}
	var means := PackedVector3Array()
	for key in MAPS:
		var images: Array[Image] = []
		for layer in LAYERS:
			var path := root.path_join("original/ambientcg/%s/%s.jpg" % [layer, MAPS[key][0]])
			var image := _load(path, MAPS[key][1])
			if image == null:
				push_warning("Ground layers: %s is missing or not a %d px JPEG, the ground stays untextured." % [path, SIDE])
				_cache[root] = {}
				return {}
			if key == "layer_albedo":
				means.append(_linear_mean(image))
			image.generate_mipmaps()
			images.append(image)
		TexturePack.pack_layers(images, MAPS[key][2])
		var array := Texture2DArray.new()
		if array.create_from_images(images) != OK:
			return {}
		out[key] = array
	out["layer_mean"] = means
	out["layer_tone"] = PackedVector3Array(TONES)
	_cache[root] = out
	return out

static func release() -> void:
	_cache.clear()

# Mean of the linear colour over all pixels of an sRGB picture (RGB8, no mipmaps yet).
static func _linear_mean(image: Image) -> Vector3:
	var linear := PackedFloat64Array()
	for value in 256:
		linear.append(Color(value / 255.0, 0.0, 0.0).srgb_to_linear().r)
	var data := image.get_data()
	var r := 0.0
	var g := 0.0
	var b := 0.0
	for i in range(0, data.size(), 3):
		r += linear[data[i]]
		g += linear[data[i + 1]]
		b += linear[data[i + 2]]
	return Vector3(r, g, b) / (data.size() / 3.0)

static func _load(path: String, format: int) -> Image:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > MAX_BYTES:
		return null
	var image := Image.new()
	if image.load_jpg_from_buffer(file.get_buffer(file.get_length())) != OK or image.get_size() != Vector2i(SIDE, SIDE):
		return null
	image.convert(format)
	return image
