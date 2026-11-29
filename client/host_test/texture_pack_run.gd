extends SceneTree
# Block compression of run-time textures (view/texture_pack.gd, tests/test_texture_pack.py), no bridge:
# godot --headless --path client --script res://host_test/texture_pack_run.gd

const TexturePack := preload("res://view/texture_pack.gd")
const ExternalAssets := preload("res://view/external_assets.gd")
const GroundLayers := preload("res://view/ground_layers.gd")
const FOLDER := "user://texture_pack_test"

var checks := 0
var failed := false

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, text: String) -> void:
	checks += 1
	if not ok:
		print("PACK FAIL: %s" % text)
		failed = true

# A smooth gradient with a different course per channel, like a painted model texture.
func _picture(side: Vector2i, alpha: bool, format := Image.FORMAT_RGBA8) -> Image:
	var image := Image.create(side.x, side.y, false, Image.FORMAT_RGBA8)
	for y in side.y:
		for x in side.x:
			var u := float(x) / side.x
			var v := float(y) / side.y
			image.set_pixel(x, y, Color(u, v, 0.5 * (u + v), 1.0 - u if alpha else 1.0))
	image.convert(format)
	image.generate_mipmaps()
	return image

# Largest and mean difference per channel (0..255) between the plain and the decompressed picture, first level.
func _difference(plain: Image, packed: Image, channels: int) -> Array:
	var back: Image = packed.duplicate()
	back.decompress()
	var worst := 0.0
	var sum := 0.0
	for y in plain.get_height():
		for x in plain.get_width():
			var a := plain.get_pixel(x, y)
			var b := back.get_pixel(x, y)
			for c in channels:
				var d := absf(a[c] - b[c]) * 255.0
				worst = maxf(worst, d)
				sum += d
	return [worst, sum / (plain.get_width() * plain.get_height() * channels)]

func _run() -> void:
	create_timer(60.0).timeout.connect(func(): quit(1))  # do not hang after a script error
	var finished := 0
	_formats()
	finished += 1
	_untouched()
	finished += 1
	_layers()
	finished += 1
	_assets()
	finished += 1
	_ground()
	finished += 1
	if finished == 5 and not failed:
		print("PACK OK: %d checks" % checks)
		quit(0)
	else:
		quit(1)

func _formats() -> void:
	# kind, key, alpha used, channels compared, expected format, bytes per pixel
	for case in [["color", "color", false, 3, Image.FORMAT_DXT1, 0.5], ["team mask", "color", true, 4, Image.FORMAT_DXT5, 1.0],
			["normal", "normal", false, 2, Image.FORMAT_RGTC_RG, 1.0], ["other", "other", false, 3, Image.FORMAT_DXT1, 0.5]]:
		var plain := _picture(Vector2i(128, 128), case[2])
		var image: Image = plain.duplicate()
		TexturePack.pack(image, TexturePack.source_of(case[1]), true)
		_check(image.get_format() == case[4], "%s: format %d, expected %d" % [case[0], image.get_format(), case[4]])
		_check(image.has_mipmaps(), "%s keeps its mipmaps" % case[0])
		_check(image.get_data().size() <= plain.get_data().size() * case[5] / 4.0 + 64,
			"%s: %d bytes of %d" % [case[0], image.get_data().size(), plain.get_data().size()])
		var d := _difference(plain, image, case[3])
		print("PACK %s: format %d, max difference %.1f, mean %.2f" % [case[0], image.get_format(), d[0], d[1]])
		_check(d[0] <= 16.0 and d[1] <= 3.0, "%s differs too much: %s" % [case[0], d])

func _untouched() -> void:
	for case in [["no support", Vector2i(128, 128), false], ["side not a multiple of 4", Vector2i(130, 128), true],
			["small picture", Vector2i(32, 128), true]]:
		var plain := _picture(case[1], false)
		var image: Image = plain.duplicate()
		TexturePack.pack(image, Image.COMPRESS_SOURCE_GENERIC, case[2])
		_check(image.get_format() == plain.get_format() and image.get_data() == plain.get_data(), "unchanged: " + case[0])

func _layers() -> void:
	var images: Array[Image] = [_picture(Vector2i(64, 64), false, Image.FORMAT_RGB8), _picture(Vector2i(64, 64), false, Image.FORMAT_RGB8)]
	TexturePack.pack_layers(images, Image.COMPRESS_SOURCE_SRGB, true)
	_check(images[0].is_compressed() and images[1].is_compressed() and images[0].get_format() == images[1].get_format(),
		"layers of one array share a format")
	var array := Texture2DArray.new()
	_check(array.create_from_images(images) == OK, "packed layers make a texture array")
	var mixed: Array[Image] = [_picture(Vector2i(64, 64), false, Image.FORMAT_RGB8), _picture(Vector2i(66, 64), false, Image.FORMAT_RGB8)]
	TexturePack.pack_layers(mixed, Image.COMPRESS_SOURCE_SRGB, true)
	_check(not mixed[0].is_compressed() and not mixed[1].is_compressed(), "one layer that cannot be packed keeps all plain")

# Through the asset loader: only textures asked for as packed are compressed.
func _assets() -> void:
	var supported := RenderingServer.has_os_feature("s3tc")
	print("PACK s3tc support of this run: %s" % supported)
	DirAccess.make_dir_recursive_absolute(FOLDER)
	for name in ["model.png", "ground.png"]:
		_check(_picture(Vector2i(128, 128), false).save_png(FOLDER.path_join(name)) == OK, "write " + name)
	var assets: RefCounted = ExternalAssets.new()
	assets.root = ProjectSettings.globalize_path(FOLDER)
	var model: Texture2D = assets.texture({"dir": "", "color": "model.png"}, "color", true, true)
	var ground: Texture2D = assets.texture({"dir": "", "color": "ground.png"}, "color")
	_check(model != null and model.get_image().is_compressed() == supported, "model texture packed where supported")
	_check(ground != null and not ground.get_image().is_compressed(), "other textures stay as they are")

# The ground layers are loaded as packed texture arrays: colour DXT1, normal and height RGTC.
func _ground() -> void:
	var image := _picture(Vector2i(GroundLayers.SIDE, GroundLayers.SIDE), false)
	image.clear_mipmaps()
	for layer: String in GroundLayers.LAYERS:
		var folder := FOLDER.path_join("original/ambientcg/" + layer)
		DirAccess.make_dir_recursive_absolute(folder)
		for key in GroundLayers.MAPS:
			_check(image.save_jpg(folder.path_join(GroundLayers.MAPS[key][0] + ".jpg")) == OK, "write ground " + key)
	var out := GroundLayers.textures(ProjectSettings.globalize_path(FOLDER))
	var supported := RenderingServer.has_os_feature("s3tc")
	for case in [["layer_albedo", Image.FORMAT_DXT1, Image.FORMAT_RGB8], ["layer_normal", Image.FORMAT_RGTC_RG, Image.FORMAT_RGB8],
			["layer_height", Image.FORMAT_RGTC_R, Image.FORMAT_R8]]:
		var array: Texture2DArray = out.get(case[0])
		var expected: int = case[1] if supported else case[2]
		_check(array != null and array.get_format() == expected, "%s: format %d, expected %d" %
			[case[0], -1 if array == null else array.get_format(), expected])
	GroundLayers.release()
