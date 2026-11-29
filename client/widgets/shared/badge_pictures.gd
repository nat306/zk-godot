extends RefCounted
# Own drawings for the icons above units, used without the foreign assets: rank chevrons and stars, and for the
# states a disc in a colour per value with a crosshair (fire) or an arrow (movement).

const SIDE := 64
const BACK := Color(0.04, 0.06, 0.09, 0.8)
const SILVER := Color(0.85, 0.9, 0.96)
const GOLD := Color(1.0, 0.8, 0.25)
const VALUES := [Color(0.95, 0.35, 0.3), Color(1.0, 0.82, 0.3), Color(0.4, 0.92, 0.45)]  # hold, middle, free

static func rank(file: String) -> Texture2D:
	var shapes: Array = []
	match file:
		"rank1", "rank2", "rank3":
			var count := int(file.right(1))
			for i in count:
				var y := 40.0 + (i - (count - 1) * 0.5) * -15.0
				shapes.append([PackedVector2Array([Vector2(12, y), Vector2(32, y - 14), Vector2(52, y),
					Vector2(52, y + 8), Vector2(32, y - 6), Vector2(12, y + 8)]), GOLD])
		"star":
			shapes.append([_star(Vector2(32, 34), 26.0), SILVER])
		"goldstar":
			shapes.append([_star(Vector2(32, 34), 26.0), GOLD])
		_:
			shapes.append([_star(Vector2(32, 34), 30.0), GOLD])
			shapes.append([_star(Vector2(32, 34), 14.0), SILVER])
	return _paint(shapes, false)

static func state(name: String, value: int) -> Texture2D:
	var colour: Color = VALUES[clampi(value, 0, 2)]
	if name == "firestate":
		return _paint([[_box(29, 8, 6, 48), colour], [_box(8, 29, 48, 6), colour], [_box(22, 22, 20, 20), colour]],
			true)
	return _paint([[PackedVector2Array([Vector2(32, 10), Vector2(52, 32), Vector2(40, 32), Vector2(40, 54),
		Vector2(24, 54), Vector2(24, 32), Vector2(12, 32)]), colour]], true)

static func _box(x: float, y: float, w: float, h: float) -> PackedVector2Array:
	return PackedVector2Array([Vector2(x, y), Vector2(x + w, y), Vector2(x + w, y + h), Vector2(x, y + h)])

static func _star(middle: Vector2, radius: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in 10:
		out.append(middle + Vector2.UP.rotated(i * TAU / 10.0) * radius * (1.0 if i % 2 == 0 else 0.45))
	return out

static func _paint(shapes: Array, disc: bool) -> Texture2D:
	var image := Image.create_empty(SIDE, SIDE, false, Image.FORMAT_RGBA8)
	for y in SIDE:
		for x in SIDE:
			var at := Vector2(x + 0.5, y + 0.5)
			if disc and at.distance_to(Vector2(32, 32)) <= 31.0:
				image.set_pixel(x, y, BACK)
			for shape in shapes:
				if Geometry2D.is_point_in_polygon(at, shape[0]):
					image.set_pixel(x, y, shape[1])
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)
