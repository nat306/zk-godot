extends RefCounted
# Eigene Detailtexturen fuer Boden, Fels und Einheiten, beim Start aus Rauschen erzeugt (keine fremden
# Assets, nichts im Repo): kachelbar, mit Mipmaps; je Muster eine Hoehe und die Normalkarte dazu.

const SIZE := 1024

static var cache := {}

# {"crack_h", "crack_n": rissige Platten, "pebble_h", "pebble_n": Kies, "grain_h": Flecken und Abrieb}
static func textures() -> Dictionary:
	if cache.is_empty():
		cache = _build()
	return cache

static func _build() -> Dictionary:
	var cracks := _noise(FastNoiseLite.TYPE_CELLULAR, 1.0 / 96.0, 3)
	cracks.cellular_return_type = FastNoiseLite.RETURN_DISTANCE2_SUB
	cracks.domain_warp_enabled = true
	cracks.domain_warp_amplitude = 22.0
	cracks.domain_warp_frequency = 1.0 / 70.0
	var pebbles := _noise(FastNoiseLite.TYPE_CELLULAR, 1.0 / 30.0, 11)
	pebbles.cellular_return_type = FastNoiseLite.RETURN_DISTANCE
	pebbles.domain_warp_enabled = true
	pebbles.domain_warp_amplitude = 6.0
	pebbles.domain_warp_frequency = 1.0 / 24.0
	var grain := _noise(FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 1.0 / 90.0, 29)
	grain.fractal_type = FastNoiseLite.FRACTAL_FBM
	grain.fractal_octaves = 5
	grain.fractal_gain = 0.62
	var out := {}
	var crack := cracks.get_seamless_image(SIZE, SIZE)
	out["crack_h"] = _texture(crack)
	out["crack_n"] = _normals(crack, 3.0)
	var pebble := pebbles.get_seamless_image(SIZE, SIZE, true)  # invertiert: Steine als Kuppen
	out["pebble_h"] = _texture(pebble)
	out["pebble_n"] = _normals(pebble, 5.0)
	out["grain_h"] = _texture(grain.get_seamless_image(SIZE / 2, SIZE / 2))
	return out

static func _noise(type: int, frequency: float, seed: int) -> FastNoiseLite:
	var n := FastNoiseLite.new()
	n.noise_type = type
	n.frequency = frequency
	n.seed = seed
	n.fractal_type = FastNoiseLite.FRACTAL_NONE
	return n

static func _texture(image: Image) -> ImageTexture:
	var copy: Image = image.duplicate()
	copy.generate_mipmaps()
	return ImageTexture.create_from_image(copy)

static func _normals(height: Image, strength: float) -> ImageTexture:
	var image: Image = height.duplicate()
	image.convert(Image.FORMAT_RF)
	image.bump_map_to_normal_map(strength)
	image.generate_mipmaps(true)
	return ImageTexture.create_from_image(image)
