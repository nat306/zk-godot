extends SceneTree
# Size limits of colour textures from the foreign assets (tests/test_map_limits.py builds the fixture):
# godot --headless --path client --script res://host_test/map_limits_run.gd -- --fixture=<folder>

const ExternalAssets := preload("res://view/external_assets.gd")

# file -> expected texture size, Vector2.ZERO: rejected
const CASES := {
	"largest.dds": Vector2(16384, 16384), "one_byte_over.dds": Vector2.ZERO,
	"wide_edge.dds": Vector2(16384, 4), "wide_over.dds": Vector2.ZERO,
	"tall_edge.dds": Vector2(4, 16384), "tall_over.dds": Vector2.ZERO,
	"claims_huge.dds": Vector2.ZERO, "zero_side.dds": Vector2.ZERO,
}

func _init() -> void:
	_run.call_deferred()

func _run() -> void:
	var fixture := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--fixture="):
			fixture = arg.trim_prefix("--fixture=")
	var failed := 0
	var done := 0
	for name in CASES:
		# A fresh object each time: its texture cache would keep the large images alive.
		var assets: RefCounted = ExternalAssets.open(fixture, false)
		var found: Texture2D = assets.texture({"dir": "maps/", "color": name}, "color")
		var size := Vector2.ZERO if found == null else found.get_size()
		var ok: bool = size == CASES[name]
		print("LIMITS %s: %s %s" % ["ok" if ok else "FAIL", name, size])
		failed += 0 if ok else 1
		done += 1
	if failed == 0 and done == CASES.size():
		print("LIMITS OK: %d checks" % done)
	quit(1 if failed or done != CASES.size() else 0)
