extends RefCounted
# Block compression of textures that are loaded at run time: the GPU then reads them as they are, at a quarter
# or an eighth of the memory of RGBA8. Off unless the client is started with "--texture-compression=on".
# S3TC/RGTC, because it takes milliseconds per 1024 px texture, so a model that appears during the game does not
# stall a frame. Resulting formats: colour DXT1, with a team mask in alpha DXT5; normal maps and single channel
# pictures RGTC (for normal maps red and green, the shaders rebuild blue).

const Graphics := preload("res://view/graphics.gd")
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

# Compresses the picture in place. It stays as it is if the option is off, the renderer lacks the resulting format
# (S3TC or RGTC), the sides do not fit or this Godot build has no compressor.
static func pack(image: Image, source: int, enabled := Graphics.texture_compression(),
		s3tc := RenderingServer.has_os_feature("s3tc"), rgtc := RenderingServer.has_os_feature("rgtc")) -> void:
	if not enabled or not (s3tc or rgtc) or not fits(image):
		return
	var plain: Image = image.duplicate()
	if image.compress(Image.COMPRESS_S3TC, source) != OK:
		image.copy_from(plain)
		return
	var needs_rgtc := image.get_format() in [Image.FORMAT_RGTC_R, Image.FORMAT_RGTC_RG]
	if not (rgtc if needs_rgtc else s3tc):
		image.copy_from(plain)

# All layers of a texture array need one format: either every picture is packed alike or none.
static func pack_layers(images: Array[Image], source: int, enabled := Graphics.texture_compression(),
		s3tc := RenderingServer.has_os_feature("s3tc"), rgtc := RenderingServer.has_os_feature("rgtc")) -> void:
	var packed: Array[Image] = []
	for image in images:
		var copy: Image = image.duplicate()
		pack(copy, source, enabled, s3tc, rgtc)
		if not copy.is_compressed() or (not packed.is_empty() and copy.get_format() != packed[0].get_format()):
			return
		packed.append(copy)
	for i in images.size():
		images[i] = packed[i]
