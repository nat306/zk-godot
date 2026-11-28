extends SceneTree
# Mean colour of the ground layers (view/ground_layers.gd, tests/test_ground_layers.py), no bridge:
# godot --headless --path client --script res://host_test/ground_layers_run.gd [-- --assets=<assets-extern>]
# The shader divides each texel by this mean, so it has to be the mean of the linear colour over all pixels.
# The expected value is computed here pixel by pixel, apart from the code under test.

const GroundLayers := preload("res://view/ground_layers.gd")
const FOLDER := "user://ground_layers_test"

var checks := 0
var failed := false

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, text: String) -> void:
	checks += 1
	if not ok:
		print("GROUND FAIL: %s" % text)
		failed = true

func _run() -> void:
	create_timer(100.0).timeout.connect(func(): quit(1))  # do not hang after a script error
	var finished := 0
	_synthetic()
	finished += 1
	_missing()
	finished += 1
	_real()
	finished += 1
	_check(finished == 3, "all parts ran")
	GroundLayers.release()
	await process_frame
	if not failed:
		print("GROUND OK: %d checks" % checks)
	quit(1 if failed else 0)

func _folder(name: String) -> String:
	return ProjectSettings.globalize_path(FOLDER.path_join(name))

# Mean of the linear colour of a stored picture, one pixel at a time.
func _expected(path: String) -> Vector3:
	var image := Image.load_from_file(path)
	var r := 0.0
	var g := 0.0
	var b := 0.0
	for y in image.get_height():
		for x in image.get_width():
			var c := image.get_pixel(x, y).srgb_to_linear()
			r += c.r
			g += c.g
			b += c.b
	var count := float(image.get_width() * image.get_height())
	return Vector3(r / count, g / count, b / count)

func _same(a: Vector3, b: Vector3, tolerance: float) -> bool:
	return absf(a.x - b.x) <= tolerance and absf(a.y - b.y) <= tolerance and absf(a.z - b.z) <= tolerance

# Four layers whose colour has parts of the given shares: [[share, colour], ...] from top to bottom.
func _write(root: String, colours: Array, size := GroundLayers.SIDE) -> void:
	for i in GroundLayers.LAYERS.size():
		var folder: String = root.path_join("original/ambientcg/" + GroundLayers.LAYERS[i])
		DirAccess.make_dir_recursive_absolute(folder)
		var colour := Image.create_empty(size, size, false, Image.FORMAT_RGB8)
		var top := 0
		for part in colours[i]:
			var rows := int(part[0] * size)
			colour.fill_rect(Rect2i(0, top, size, rows), part[1])
			top += rows
		colour.save_jpg(folder.path_join("Color.jpg"), 1.0)
		var grey := Image.create_empty(size, size, false, Image.FORMAT_RGB8)
		grey.fill(Color(0.5, 0.5, 1.0))
		grey.save_jpg(folder.path_join("NormalGL.jpg"))
		grey.save_jpg(folder.path_join("Displacement.jpg"))

func _synthetic() -> void:
	var root := _folder("synthetic")
	_write(root, [[[0.5, Color.BLACK], [0.5, Color.WHITE]], [[1.0, Color8(128, 64, 32)]],
		[[0.25, Color.RED], [0.75, Color.BLUE]], [[0.875, Color8(20, 20, 20)], [0.125, Color8(240, 200, 160)]]])
	var out := GroundLayers.textures(root)
	_check(out.has("layer_mean") and out["layer_mean"].size() == 4, "synthetic layers load: %s" % [out.keys()])
	if not out.has("layer_mean"):
		return
	var means: PackedVector3Array = out["layer_mean"]
	_check(_same(means[0], Vector3(0.5, 0.5, 0.5), 0.003), "half black, half white: linear mean 0.5, got %s" % means[0])
	for i in 4:
		var path: String = root.path_join("original/ambientcg/%s/Color.jpg" % GroundLayers.LAYERS[i])
		var want := _expected(path)
		_check(_same(means[i], want, 0.0005), "%s: %s, pixel by pixel %s" % [GroundLayers.LAYERS[i], means[i], want])
	_check(is_same(out, GroundLayers.textures(root)), "loaded once")

# Missing or wrong files: no textures (procedural ground) and one warning that names the file.
func _missing() -> void:
	var root := _folder("missing")
	_write(root, [[[1.0, Color.GRAY]], [[1.0, Color.GRAY]], [[1.0, Color.GRAY]], [[1.0, Color.GRAY]]])
	DirAccess.remove_absolute(root.path_join("original/ambientcg/Rock023/NormalGL.jpg"))
	var small := _folder("small")
	_write(small, [[[1.0, Color.GRAY]], [[1.0, Color.GRAY]], [[1.0, Color.GRAY]], [[1.0, Color.GRAY]]], 16)
	for i in 2:  # asked again on the next map
		_check(GroundLayers.textures(root).is_empty(), "a missing file: no textures")
		_check(GroundLayers.textures(small).is_empty(), "a wrong size: no textures")
	_check(GroundLayers.textures("").is_empty(), "no asset folder: no textures")

func _real() -> void:
	var root := ProjectSettings.globalize_path("res://").path_join("../assets-extern").simplify_path()
	if not DirAccess.dir_exists_absolute(root.path_join("original/ambientcg")):
		print("GROUND SKIP: no assets-extern")
		return
	var begin := Time.get_ticks_msec()
	var out := GroundLayers.textures(root)
	print("GROUND layers loaded in %d ms" % (Time.get_ticks_msec() - begin))
	_check(out.has("layer_mean"), "the layers of assets-extern load")
	if not out.has("layer_mean"):
		return
	for i in 4:
		var want := _expected(root.path_join("original/ambientcg/%s/Color.jpg" % GroundLayers.LAYERS[i]))
		var got: Vector3 = out["layer_mean"][i]
		print("GROUND %s mean %s expected %s" % [GroundLayers.LAYERS[i], got, want])
		_check(_same(got, want, 0.0005), "%s: %s, pixel by pixel %s" % [GroundLayers.LAYERS[i], got, want])
