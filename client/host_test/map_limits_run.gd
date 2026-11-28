extends SceneTree
# Limits of textures from the foreign assets (tests/test_map_limits.py builds the fixture and the case list):
# godot --headless --path client --script res://host_test/map_limits_run.gd -- --fixture=<folder> --cases=<name>
# <folder>/<name>.json: file under maps/ -> expected texture size [w, h], [0, 0]: rejected.

const ExternalAssets := preload("res://view/external_assets.gd")

func _init() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := {}
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--") and "=" in arg:
			args[arg.get_slice("=", 0)] = arg.substr(arg.find("=") + 1)
	var fixture: String = args.get("--fixture", "")
	var cases = JSON.parse_string(FileAccess.get_file_as_string(
		fixture.path_join(str(args.get("--cases", "")) + ".json")))
	if not cases is Dictionary or cases.is_empty():
		print("LIMITS FAIL: no cases")
		quit(1)
		return
	var failed := 0
	for name in cases:
		var expected := Vector2(cases[name][0], cases[name][1])
		print("LIMITS check: %s" % name)  # names the file if the engine dies on it
		# A fresh object each time: its texture cache would keep the large images alive.
		var assets: RefCounted = ExternalAssets.open(fixture, false)
		var found: Texture2D = assets.texture({"dir": "maps/", "color": name}, "color")
		var size := Vector2.ZERO if found == null else found.get_size()
		var ok: bool = size == expected
		print("LIMITS %s: %s %s" % ["ok" if ok else "FAIL", name, size])
		failed += 0 if ok else 1
		# The DDS header check on its own: the engine rejects some bad files too, which would hide a hole in it.
		if name.ends_with(".dds") and FileAccess.open(fixture.path_join("maps/" + name), FileAccess.READ).get_length() \
				<= ExternalAssets.MAX_DDS:
			var fits: bool = ExternalAssets._dds_fits(FileAccess.get_file_as_bytes(fixture.path_join("maps/" + name)))
			if fits != (expected != Vector2.ZERO):
				print("LIMITS FAIL: header check of %s says %s" % [name, fits])
				failed += 1
	if failed == 0:
		print("LIMITS OK: %d checks" % cases.size())
	quit(1 if failed else 0)
