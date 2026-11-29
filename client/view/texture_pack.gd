extends RefCounted
# Block compression of textures that are loaded at run time: the GPU then reads them as they are, at a quarter
# or an eighth of the memory of RGBA8. S3TC/RGTC, because it takes milliseconds per 1024 px texture, so a model
# that appears during the game does not stall a frame (BPTC took about 0.7 s per texture). Resulting formats:
# colour DXT1, with a team mask in alpha DXT5; normal maps RGTC (red and green, the shaders rebuild blue).

const MIN_SIDE := 64  # smaller pictures save next to nothing

static func source_of(key: String) -> int:
	match key:
		"color":
			return Image.COMPRESS_SOURCE_SRGB
		"normal":
			return Image.COMPRESS_SOURCE_NORMAL
	return Image.COMPRESS_SOURCE_GENERIC

static func fits(image: Image) -> bool:
	var size := image.get_size()
	return not image.is_compressed() and mini(size.x, size.y) >= MIN_SIDE and size.x % 4 == 0 and size.y % 4 == 0

# Compresses the picture in place. It stays as it is if the renderer lacks the format, the sides do not fit or
# this Godot build has no compressor.
static func pack(image: Image, source: int, supported := RenderingServer.has_os_feature("s3tc")) -> void:
	if not supported or not fits(image):
		return
	var plain: Image = image.duplicate()
	if image.compress(Image.COMPRESS_S3TC, source) != OK:
		image.copy_from(plain)

# All layers of a texture array need one format: either every picture is packed alike or none.
static func pack_layers(images: Array[Image], source: int, supported := RenderingServer.has_os_feature("s3tc")) -> void:
	var packed: Array[Image] = []
	for image in images:
		var copy: Image = image.duplicate()
		pack(copy, source, supported)
		if not copy.is_compressed() or (not packed.is_empty() and copy.get_format() != packed[0].get_format()):
			return
		packed.append(copy)
	for i in images.size():
		images[i] = packed[i]
