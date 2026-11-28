extends SceneTree
# Bounded cost of the combat effects (view/effects.gd, tests/test_effects.py), no bridge:
# godot --headless --path client --script res://host_test/effects_run.gd
# Node budget under load, reuse of mesh nodes and materials, culling outside the view, staged pictures untouched.

const Effects := preload("res://view/effects.gd")
const Stage := preload("res://shots_stage.gd")
const FRAME := 1.0 / 60.0

var checks := 0
var failed := false
var fx: Node3D
var camera: Camera3D

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, text: String) -> void:
	checks += 1
	if not ok:
		print("EFFECTS FAIL: %s" % text)
		failed = true

func _run() -> void:
	create_timer(60.0).timeout.connect(func(): quit(1))  # do not hang after a script error
	root.size = Vector2i(1280, 720)
	camera = Camera3D.new()
	camera.far = 20000.0
	root.add_child(camera)
	camera.look_at_from_position(Vector3(0, 900, 900), Vector3.ZERO)
	camera.current = true
	fx = Effects.new()
	root.add_child(fx)
	await process_frame
	var finished := 0
	_budget()
	finished += 1
	_reuse()
	finished += 1
	_culling()
	finished += 1
	_staged()
	finished += 1
	_marks()
	finished += 1
	_check(finished == 5, "all parts ran")
	fx.queue_free()
	camera.queue_free()
	await process_frame
	await process_frame
	Effects.release()
	if not failed:
		print("EFFECTS OK: %d checks" % checks)
	quit(1 if failed else 0)

func _meshes() -> Array:
	return fx.find_children("*", "MeshInstance3D", true, false).filter(func(n): return not n.is_queued_for_deletion())

func _shown() -> int:
	return _meshes().filter(func(n): return n.visible).size()

func _expire() -> void:
	for i in 300:
		fx.animate(0.05)
	_check(fx.items.is_empty() and fx.used == 0, "all effects expire (%d left, %d used)" % [fx.items.size(), fx.used])

func _battle() -> void:
	var random := RandomNumberGenerator.new()
	random.seed = 148
	for i in 400:
		var at := Vector3(random.randf_range(-250, 250), 9, random.randf_range(-250, 250))
		fx.muzzle(at, Color.ORANGE, 1.0, at + Vector3(120, 0, 40), "beam" if i % 2 == 0 else "shells")
		fx.impact(at, Color.ORANGE, 60.0, 1.0)
		if i % 20 == 0:
			fx.destroyed(at, 1.0)
		if i % 5 == 0:
			fx.nano(at, at + Vector3(0, 20, 90))
		if i % 8 == 0:
			fx.animate(FRAME)
			_check(_shown() <= fx.budget(), "step %d: %d visible mesh nodes, budget %d" % [i, _shown(), fx.budget()])

func _budget() -> void:
	_check(fx.budget() == 720, "budget of the default tier high: %d" % fx.budget())
	for i in 400:
		fx.impact(Vector3(i % 20 * 10, 9, i / 20 * 10), Color.ORANGE, 60.0, 1.0)
	var parts := 0
	for item in fx.items:
		parts += item["parts"].size()
	_check(parts == fx.used and parts <= fx.budget(), "400 hits at once: %d parts, %d counted" % [parts, fx.used])
	_check(_shown() <= fx.budget(), "visible mesh nodes under load: %d" % _shown())
	# Idle nodes of one kind stay hidden for reuse, so the pool may exceed the budget a little.
	_check(_meshes().size() <= fx.budget() * 5 / 4, "mesh nodes under load: %d" % _meshes().size())
	_check(parts > fx.budget() / 2, "the budget is used: %d" % parts)
	_check(fx.spawned["impact"] == 400, "every hit is counted: %d" % fx.spawned["impact"])
	_check(fx.items.size() <= Effects.MAX_ACTIVE, "effects: %d" % fx.items.size())
	# A destruction outlasts any number of hits; hits still show next to it.
	var wreck: Dictionary = fx.destroyed(Vector3.ZERO, 1.0)
	_check(not wreck.is_empty(), "a destruction finds room")
	for i in 200:
		fx.impact(Vector3(i, 9, 0), Color.ORANGE, 60.0, 1.0)
		fx.muzzle(Vector3(i, 9, 0), Color.ORANGE, 1.0, Vector3(i, 9, 90))
	_check(fx.items.any(func(item): return is_same(item, wreck)), "hits do not replace a destruction")
	var newest: Dictionary = fx.muzzle(Vector3(5, 9, 5), Color.ORANGE, 1.0)
	_check(not newest.is_empty() and is_same(fx.items.back(), newest), "the newest shot shows")
	fx.clear()
	_check(fx.items.is_empty() and fx.used == 0 and fx.scorches.is_empty() and _shown() == 0, "clear removes all")

# Scorch marks: capped, renewed in place, marks under destroyed units outlast those of hits.
func _marks() -> void:
	fx.clear()
	var cap: int = Effects.SCORCHES[2]
	fx.destroyed(Vector3(-4000, 0, 0), 1.0)
	var wreck: Dictionary = fx.scorches[0]
	for i in 50:
		fx.impact(Vector3(0, 9, 0), Color.ORANGE, 60.0, 1.0)
	_check(fx.scorches.size() == 2, "repeated hits renew one mark: %d" % fx.scorches.size())
	for i in cap * 3:
		fx.impact(Vector3(i * 200, 9, 500), Color.ORANGE, 60.0, 1.0)
	_check(fx.scorches.size() == cap, "scorch marks are capped: %d" % fx.scorches.size())
	_check(fx.scorches.any(func(s): return is_same(s, wreck)), "hits do not push out the mark of a destruction")
	for i in 100:
		fx.animate(0.05)
	var age: float = fx.scorches.back()["age"]
	fx.impact(Vector3((cap * 3 - 1) * 200, 9, 500), Color.ORANGE, 60.0, 1.0)
	_check(age > 4.0 and fx.scorches.back()["age"] == 0.0, "a new hit renews the age")
	fx.clear()
	_check(fx.scorches.is_empty(), "clear removes the marks")

func _reuse() -> void:
	_battle()
	var nodes := _meshes().size()
	_check(nodes <= fx.budget() * 2, "pooled mesh nodes of all kinds: %d" % nodes)
	_expire()
	_check(_shown() == 0, "idle mesh nodes are hidden: %d shown" % _shown())
	var ids := {}
	var materials := {}
	for node in _meshes():
		ids[node.get_instance_id()] = true
		materials[node.material_override.get_instance_id()] = true
	_check(materials.size() == ids.size(), "each mesh node has its own material")
	for round in 3:
		_battle()
		_expire()
	var grown := _meshes().size() - ids.size()
	_check(grown <= fx.budget() / 4, "further battles reuse the nodes: %d new after %d" % [grown, ids.size()])
	var total := _meshes().size()
	for i in 6:
		_battle()
		_expire()
	_check(_meshes().size() - total <= fx.budget() / 4 and _meshes().size() <= fx.budget() * 3,
		"the pool stops growing: %d -> %d" % [total, _meshes().size()])

func _culling() -> void:
	fx.clear()
	var near: Dictionary = fx.impact(Vector3(0, 9, 0), Color.ORANGE, 60.0, 1.0)
	var behind: Dictionary = fx.impact(Vector3(0, 9, 5000), Color.ORANGE, 60.0, 1.0)
	var side: Dictionary = fx.muzzle(Vector3(6000, 9, 0), Color.ORANGE, 1.0, Vector3(6100, 9, 0))
	var crossing: Dictionary = fx.muzzle(Vector3(-5000, 9, 0), Color.ORANGE, 1.0, Vector3(5000, 9, 0))
	fx.animate(FRAME)
	var visible := func(item): return item["parts"].filter(func(n): return n.visible).size()
	_check(visible.call(near) > 0, "a hit in view shows")
	_check(visible.call(behind) == 0, "a hit behind the camera is hidden: %d" % visible.call(behind))
	_check(visible.call(side) == 0, "a shot beside the view is hidden: %d" % visible.call(side))
	_check(visible.call(crossing) > 0, "a beam across the view shows although both ends are outside")
	camera.look_at_from_position(Vector3(0, 900, 4100), Vector3(0, 0, 5000))  # the first hit is behind now
	fx.animate(FRAME)
	_check(visible.call(behind) > 0, "the hidden hit shows once the camera turns to it")
	_check(visible.call(near) == 0, "the hit left behind is hidden")
	camera.look_at_from_position(Vector3(0, 900, 900), Vector3.ZERO)
	fx.animate(FRAME)
	_check(visible.call(near) > 0, "and shows again")
	_check(_meshes().all(func(n): return n.extra_cull_margin < 1.0), "no blanket cull margin")
	for node in near["parts"] + crossing["parts"]:
		if node.mesh == fx.strip:
			var width: float = node.material_override.get_shader_parameter("width")
			var box: AABB = node.custom_aabb
			_check(box.size.is_equal_approx(Vector3(width, width, 1.0)) and box.get_center().is_equal_approx(
				Vector3(0, 0, 0.5)), "bounds of a streak of width %.1f: %s" % [width, box])
	fx.clear()

# The staged pictures (shots.gd) hold all their effects at once: they must neither be thinned nor replaced.
func _staged() -> void:
	for s in Stage.SHOTS:
		fx.muzzle(Vector3.ZERO, s[2], 1.0, Vector3(100, 0, 0), s[3])
	for s in Stage.IMPACTS:
		fx.impact(Vector3.ZERO, s[3], s[2], 1.0)
	for s in Stage.WRECKS:
		fx.destroyed(Vector3.ZERO, 1.0)
	for s in Stage.NANO:
		fx.nano(Vector3.ZERO, Vector3(0, 0, 80))
	var all: int = Stage.SHOTS.size() + Stage.IMPACTS.size() + Stage.WRECKS.size() + Stage.NANO.size()
	_check(fx.items.size() == all, "staged scene: %d of %d effects" % [fx.items.size(), all])
	_check(fx.used <= int(fx.budget() * Effects.THIN_AT), "staged scene below the thinning share: %d" % fx.used)
	print("EFFECTS staged parts at high: %d" % fx.used)
	fx.clear()
