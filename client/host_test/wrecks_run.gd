extends SceneTree
# Wrecks and debris (state/features.gd, view/wrecks.gd; tests/test_wrecks.py), no bridge:
# godot --headless --path client --script res://host_test/wrecks_run.gd -- --assets=<assets-extern> [--names=<list>]
# With --names only: which of the listed model names the view draws.

const Features := preload("res://state/features.gd")
const Wrecks := preload("res://view/wrecks.gd")
const ExternalAssets := preload("res://view/external_assets.gd")

var checks := 0
var failed := false

class Slope:
	func height_at(x: float, _z: float) -> float:
		return x * 0.1

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, text: String) -> void:
	checks += 1
	if not ok:
		print("WRECKS FAIL: %s" % text)
		failed = true

func _instances(view: Node3D) -> int:
	var n := 0
	for cell in view.cells.values():
		n += (cell["node"] as MultiMeshInstance3D).multimesh.instance_count
	return n

func _run() -> void:
	create_timer(60.0).timeout.connect(func(): quit(1))  # do not hang after a script error
	var folder := ""
	var names := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--assets="):
			folder = arg.substr(9)
		elif arg.begins_with("--names="):
			names = arg.substr(8)
	var assets = ExternalAssets.open(folder, false)
	_check(assets != null and not assets.wreck_info("mbot_d").is_empty(), "wreck models in the asset folder")
	if failed:
		quit(1)
		return
	if names != "":
		_names(names, assets)
		await process_frame
		await process_frame
		_finish()
		return
	var features := Features.new()
	var view := Wrecks.new()
	root.add_child(view)
	view.setup(features, Slope.new(), assets)
	await process_frame
	_state(features)
	_view(features, view)
	_models(view, assets)
	view.queue_free()
	await process_frame
	await process_frame
	_finish()

func _finish() -> void:
	if not failed:
		print("WRECKS OK: %d checks" % checks)
	quit(1 if failed else 0)

# Every name through the client's state and view, as one report of the bridge.
func _names(path: String, assets: RefCounted) -> void:
	var names: Array = Array(FileAccess.get_file_as_string(path).split("\n", false)).filter(
			func(line): return not line.begins_with("#"))
	_check(not names.is_empty(), "names in %s" % path)
	for case in [["assets", assets], ["plain", null]]:
		var features := Features.new()
		var view := Wrecks.new()
		root.add_child(view)
		view.setup(features, null, case[1])
		var add := []
		for i in names.size():
			add.append([i, names[i], 10, 10, 0, 32])
		features.apply({"full": true, "add": add, "remove": []})
		_check(features.items.size() == names.size(), "all names accepted: %d" % features.items.size())
		print("WRECKS DRAWN %s %s" % [case[0], JSON.stringify(view.placed.keys().map(func(id): return names[id]))])
		view.queue_free()

func _state(features: Features) -> void:
	var good := [1, "mbot_d", 100.0, 200.0, 1.0, 32]
	var bad := [good.slice(0, 5), [-1, "a", 0, 0, 0, 16], [1.5, "a", 0, 0, 0, 16], [2, "", 0, 0, 0, 16],
		[3, 7, 0, 0, 0, 16], [4, "a".repeat(65), 0, 0, 0, 16], [5, "a", 1e9, 0, 0, 16], [6, "a", 0, "0", 0, 16],
		[7, "a", 0, 0, INF, 16], [8, "a", 0, 0, 0, -1], [9, "a", 0, 0, 0, 1e9], "x", {}]
	features.apply({"full": true, "add": bad, "remove": ["1", -3, null]})
	_check(features.items.is_empty(), "invalid entries are ignored: %s" % [features.items])
	for junk in [null, [], "x", {"add": 3, "remove": 4}]:
		features.apply(junk)
	features.apply({"full": false, "add": [good], "remove": []})
	_check(features.items.size() == 1 and features.items[1]["pos"] == Vector2(100, 200), "valid entry")
	var many := []
	for i in Features.MAX_ITEMS + 50:
		many.append([i, "mbot_d", 10, 10, 0, 16])
	features.apply({"full": true, "add": many, "remove": []})
	_check(features.items.size() == Features.MAX_ITEMS, "feature cap: %d" % features.items.size())
	features.clear()

func _view(features: Features, view: Node3D) -> void:
	features.apply({"full": true, "remove": [], "add": [
		[1, "mbot_d", 100, 200, 0.0, 32], [2, "mbot_d", 160, 200, 1.0, 32], [3, "debris2x2a", 5000, 200, 0, 32],
		[4, "unknownunit_dead", 300, 300, 0, 48], [5, "pinetree", 400, 400, 0, 32]]})
	_check(view.count() == 4 and _instances(view) == 4, "wrecks drawn, trees skipped: %d" % view.count())
	_check(view.cells.size() == 3, "one batch per model and cell: %s" % [view.cells.keys()])
	var generic: String = view.placed[4]
	_check(generic.begins_with("debris"), "unknown wreck uses a debris heap: %s" % generic)
	_check(view.born.is_empty(), "old wrecks do not glow")
	var t: Transform3D = view.transform_for(Vector2(1000, 0), 1.0)
	_check(is_equal_approx(t.origin.y, 100.0) and t.basis.y.x < -0.03, "stands on the slope and leans with it")
	view.destroyed(Vector3(900, 0, 900))
	features.apply({"full": false, "remove": [2, 3, 99], "add": [[6, "thug_d", 920, 900, 0, 32],
		[7, "thug_d", 1500, 900, 0, 32], [1, "debris2x2a", 100, 200, 0, 32]]})
	_check(view.count() == 4 + 2 - 2 + 0 and _instances(view) == view.count(), "differences: %d" % view.count())
	_check(view.born.has(6) and not view.born.has(7), "only the wreck at the destruction glows: %s" % [view.born])
	_check(view.placed[1].begins_with("debris2x2a "), "a replaced id changes its batch")
	view.animate(0.1)
	view.rebuild()
	_check(view.count() == 4 and view.get_child_count() >= view.cells.size(), "rebuild keeps the features")
	features.apply({"full": true, "add": [], "remove": []})
	_check(view.count() == 0 and view.cells.is_empty(), "a full report replaces everything")

func _models(view: Node3D, assets: RefCounted) -> void:
	var names: Array = assets.manifest["wrecks"].keys()
	for name in names:
		var mesh: Mesh = view._mesh(name)
		_check(mesh != null and mesh.get_surface_count() == 1, "mesh of %s" % name)
		if mesh != null:
			var box := mesh.get_aabb()
			_check(box.size.length() > 4.0 and box.size.length() < 600.0 and absf(box.position.y) < 100.0,
					"size of %s: %s" % [name, box])
			var material := mesh.surface_get_material(0) as ShaderMaterial
			_check(material != null and material.get_shader_parameter("color_tex") != null, "texture of %s" % name)
	_check(view.materials.size() < names.size() / 2, "materials are shared: %d" % view.materials.size())
	var without := Wrecks.new()
	root.add_child(without)
	var state := Features.new()
	without.setup(state, null, null)
	state.apply({"full": true, "remove": [], "add": [[1, "mbot_d", 1, 1, 0, 32], [2, "debris2x2a", 1, 1, 0, 32],
		[3, "pinetree", 1, 1, 0, 32]]})
	_check(without.count() == 2, "without assets wrecks get the block shape, trees nothing: %d" % without.count())
	without.queue_free()
