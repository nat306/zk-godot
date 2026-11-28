extends RefCounted
# Photo-scanned ground layers (CC0, ambientCG; see assets-extern/HERKUNFT.csv) as texture arrays for
# terrain_pbr.gdshader: colour, normal (OpenGL) and height per layer, plus the mean colour of each layer.
# Without the files the terrain keeps the procedural shader (terrain.gdshader).

const LAYERS := ["Ground054", "Gravel022", "Rock023", "Rock029"]  # dust, gravel, bedrock, cliff
const MAPS := {"layer_albedo": ["Color", Image.FORMAT_RGB8], "layer_normal": ["NormalGL", Image.FORMAT_RGB8],
	"layer_height": ["Displacement", Image.FORMAT_R8]}
const SIDE := 1024
const MAX_BYTES := 8 * 1024 * 1024

static var _cache := {}  # asset root -> shader parameters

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
			var image := _load(root.path_join("original/ambientcg/%s/%s.jpg" % [layer, MAPS[key][0]]), MAPS[key][1])
			if image == null:
				return {}
			if key == "layer_albedo":
				var one: Image = image.duplicate()
				one.resize(1, 1, Image.INTERPOLATE_TRILINEAR)
				var mean := one.get_pixel(0, 0).srgb_to_linear()
				means.append(Vector3(mean.r, mean.g, mean.b))
			image.generate_mipmaps()
			images.append(image)
		var array := Texture2DArray.new()
		if array.create_from_images(images) != OK:
			return {}
		out[key] = array
	out["layer_mean"] = means
	_cache[root] = out
	return out

static func release() -> void:
	_cache.clear()

static func _load(path: String, format: int) -> Image:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > MAX_BYTES:
		return null
	var image := Image.new()
	if image.load_jpg_from_buffer(file.get_buffer(file.get_length())) != OK or image.get_size() != Vector2i(SIDE, SIDE):
		return null
	image.convert(format)
	return image
