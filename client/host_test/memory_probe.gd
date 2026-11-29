extends SceneTree
# Memory and frame time by cause (not a test), against the mock scene "battle" or "army":
# godot --path client --resolution 2560x1440 --script res://host_test/memory_probe.gd -- --port=<n> --assets=<dir>
#   --probe-out=<file.json> [--probe-ablate[=name,name]] [--probe-shots=<folder>] [--probe-views=name,name] [--probe-still]
#   [--texture-compression=on] [--shadow-16bit=on] (view/graphics.gd; both off by default)
#   [--probe-frames=<n>] [--probe-settle=<n>] [--probe-limit=<seconds>] [--probe-cpu] [--probe-lean]
# --probe-lean hides the world before the steps (render targets stay), so memory steps draw fast; the renderer
# frees replaced buffers some frames later, so memory needs --probe-settle=6 or more.
# Memory comes from the renderer's own counters (every texture, buffer and render target it allocated) and from
# /proc/self/status (Linux). Each ablation switches one cause off and reports the change against the full picture.
# On a software renderer frame times only compare causes with each other.

const Stage := preload("res://shots_stage.gd")
const Shots := preload("res://shots.gd")
const Graphics := preload("res://view/graphics.gd")

var main: Node
var out := {}
var frames := 8
var settle := 3

func _init() -> void:
	_run.call_deferred()

func _arg(prefix: String, fallback := "") -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with(prefix):
			return a.substr(prefix.length())
	return fallback

func _mb(bytes: float) -> float:
	return snappedf(bytes / 1048576.0, 0.1)

func _memory() -> Dictionary:
	var m := {"static_mb": _mb(Performance.get_monitor(Performance.MEMORY_STATIC))}
	for pair in [["texture_mb", RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED],
			["buffer_mb", RenderingServer.RENDERING_INFO_BUFFER_MEM_USED],
			["video_mb", RenderingServer.RENDERING_INFO_VIDEO_MEM_USED]]:
		m[pair[0]] = _mb(RenderingServer.get_rendering_info(pair[1]))
	var file := FileAccess.open("/proc/self/status", FileAccess.READ)
	if file != null:
		# /proc files report no length, so read a block.
		for line in file.get_buffer(16384).get_string_from_utf8().split("\n"):
			if line.begins_with("VmRSS") or line.begins_with("VmHWM"):
				m[line.get_slice(":", 0) + "_mb"] = snappedf(line.get_slice(":", 1).to_int() / 1024.0, 0.1)
	return m

func _wait(n: int) -> void:
	for i in n:
		await process_frame
		await RenderingServer.frame_post_draw

# Median frame time, render times of the main viewport and what the picture contains.
func _frames() -> Dictionary:
	await _wait(settle)
	var rid := root.get_viewport_rid()
	var times := []
	var cpu := 0.0
	var gpu := 0.0
	var last := Time.get_ticks_usec()
	for i in frames:
		await _wait(1)
		var now := Time.get_ticks_usec()
		times.append((now - last) / 1000.0)
		last = now
		cpu += RenderingServer.viewport_get_measured_render_time_cpu(rid)
		gpu += RenderingServer.viewport_get_measured_render_time_gpu(rid)
	times.sort()
	var m := _memory()
	m["frame_ms"] = snappedf(times[times.size() / 2], 0.1)
	m["render_cpu_ms"] = snappedf(cpu / frames, 0.01)
	m["render_gpu_ms"] = snappedf(gpu / frames, 0.1)
	m["draw_calls"] = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
	m["primitives"] = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
	return m

# Bytes of the pictures the client holds as textures, by where it keeps them.
func _inventory() -> Dictionary:
	var groups := {}
	var add := func(group: String, texture: Texture) -> void:
		if texture == null:
			return
		var bytes := 0
		var format := -1
		var size := ""
		if texture is Texture2DArray:
			for i in texture.get_layers():
				var layer: Image = texture.get_layer_data(i)
				bytes += layer.get_data().size()
				format = layer.get_format()
				size = "%dx%dx%d" % [layer.get_width(), layer.get_height(), texture.get_layers()]
		elif texture is Texture2D:
			var image: Image = texture.get_image()
			if image == null:
				return
			bytes = image.get_data().size()
			format = image.get_format()
			size = "%dx%d" % [image.get_width(), image.get_height()]
		if not groups.has(group):
			groups[group] = {"count": 0, "mb": 0.0, "formats": {}}
		groups[group]["count"] += 1
		groups[group]["mb"] += bytes / 1048576.0
		var key := "%s f%d" % [size, format]
		groups[group]["formats"][key] = groups[group]["formats"].get(key, 0) + 1
	var assets: RefCounted = main.view.assets
	for path: String in assets.textures:
		var part := path.trim_prefix(assets.root + "/").split("/")
		add.call("/".join(part.slice(0, 2)), assets.textures[path])
	for key in assets.icons:
		add.call("icons", assets.icons[key])
	var layers: Dictionary = load("res://view/ground_layers.gd")._cache.get(assets.root, {})
	for key in layers:
		if layers[key] is Texture2DArray:
			add.call("ground_layers", layers[key])
	for texture in load("res://view/ground_detail.gd").cache.values():
		add.call("ground_detail", texture)
	for texture in load("res://view/effects.gd")._marks:
		add.call("scorch_marks", texture)
	for group in groups.values():
		group["mb"] = snappedf(group["mb"], 0.1)
	return groups

func _run() -> void:
	frames = maxi(1, _arg("--probe-frames=", "8").to_int())
	settle = maxi(1, _arg("--probe-settle=", "3").to_int())
	create_timer(float(_arg("--probe-limit=", "600"))).timeout.connect(func():
		print("PROBE FAIL: time limit")
		quit(1))
	await process_frame
	out["empty"] = _memory()
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	var state: RefCounted = main.state
	while state.units.size() < 4 or state.frame <= 30:
		await process_frame
	# With a mock that stops stepping, wait for the last state so that two runs picture the same battle.
	# (Wall clock: scene tree timers fall far behind when a software renderer needs seconds per picture.)
	var still := "--probe-still" in OS.get_cmdline_user_args()
	if still:
		var seen := -1
		var since := 0
		while seen != state.frame or Time.get_ticks_msec() - since < 8000:
			if seen != state.frame:
				seen = state.frame
				since = Time.get_ticks_msec()
			await process_frame
		print("PROBE still at state frame %d" % seen)
	var view: Node3D = main.view
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	if "--probe-cpu" in OS.get_cmdline_user_args():
		await _cpu()
		_finish()
		return
	view.camera.fov = 45.0
	view.camera.set_view(Shots.BATTLE["8-battle"][0], Shots.BATTLE["8-battle"][1])
	state.select([state.own_units()[0]])
	if not still:
		await create_timer(1.5).timeout
	else:
		await _wait(2)
	main.set_process(false)
	Stage.run(view)
	view.terrain.set_view_distance(view.camera.distance)
	Stage.relight(view)
	await _wait(4)
	out["window"] = [root.size.x, root.size.y]
	out["renderer"] = "%s / %s" % [RenderingServer.get_current_rendering_method(), RenderingServer.get_video_adapter_name()]
	out["msaa_3d"] = root.msaa_3d
	out["full"] = await _frames()
	out["inventory"] = _inventory()
	_save()
	var shots := _arg("--probe-shots=")
	if shots != "":
		await _pictures(shots)
	var ablate := _arg("--probe-ablate=")
	if ablate != "" or "--probe-ablate" in OS.get_cmdline_user_args():
		await _ablate(view, ablate.split(",", false))
	_finish()

func _pictures(folder: String) -> void:
	DirAccess.make_dir_recursive_absolute(folder)
	var view: Node3D = main.view
	for name in _arg("--probe-views=", "8-battle,9-base,6-like,2-bandit,7-overview").split(","):
		match name:
			"8-battle", "9-base":
				view.camera.set_view(Shots.BATTLE[name][0], Shots.BATTLE[name][1])
			"6-like":
				view.camera.set_view(Shots.RECORDED["6-like-zkg32-closeup"][0], Shots.RECORDED["6-like-zkg32-closeup"][1])
			"2-bandit":
				view.camera.set_view(Shots.RECORDED["2-bandit-closeup"][0], Shots.RECORDED["2-bandit-closeup"][1])
			"7-overview":
				view.camera.set_view(Shots.RECORDED["7-overview"][0], Shots.RECORDED["7-overview"][1])
		view.terrain.set_view_distance(view.camera.distance)
		Stage.relight(view)
		await _wait(4)
		root.get_texture().get_image().save_png(folder.path_join(name + ".png"))
		print("PROBE picture %s" % name)
	view.camera.set_view(Shots.BATTLE["8-battle"][0], Shots.BATTLE["8-battle"][1])
	view.terrain.set_view_distance(view.camera.distance)
	Stage.relight(view)

func _ablate(view: Node3D, only: PackedStringArray) -> void:
	var env: Environment = view.terrain.environment
	var sun: DirectionalLight3D = view.terrain.sun
	var shadow: int = ProjectSettings.get_setting("rendering/lights_and_shadows/directional_shadow/size")
	var bits: bool = Graphics.shadow_16bit() or ProjectSettings.get_setting("rendering/lights_and_shadows/directional_shadow/16_bits")
	var msaa := root.msaa_3d
	var aa := root.screen_space_aa
	var hide := func(nodes: Array, on: bool) -> void:
		for n in nodes:
			n.visible = on
	var decor := view.find_children("*", "MultiMeshInstance3D", true, false).filter(func(n): return n.get_parent() != view.wrecks)
	if "--probe-lean" in OS.get_cmdline_user_args():
		view.visible = false
		out["lean"] = await _frames()
		_save()
	var list := [
		["msaa_2x", func(): root.msaa_3d = Viewport.MSAA_2X, func(): root.msaa_3d = msaa],
		["shadow_16bit", func(): RenderingServer.directional_shadow_atlas_set_size(shadow, true),
			func(): RenderingServer.directional_shadow_atlas_set_size(shadow, bits)],
		["shadow_4096", func(): RenderingServer.directional_shadow_atlas_set_size(4096, bits),
			func(): RenderingServer.directional_shadow_atlas_set_size(shadow, bits)],
		["shadows_off", func(): sun.shadow_enabled = false, func(): sun.shadow_enabled = true],
		["msaa_off", func(): root.msaa_3d = Viewport.MSAA_DISABLED, func(): root.msaa_3d = msaa],
		["smaa_off", func(): root.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED, func(): root.screen_space_aa = aa],
		["ssao_off", func(): env.ssao_enabled = false, func(): env.ssao_enabled = true],
		["glow_off", func(): env.glow_enabled = false, func(): env.glow_enabled = true],
		["lights_off", func(): hide.call(view.lights.pool, false), func(): Stage.relight(view)],
		["terrain_hidden", func(): view.terrain.relief.visible = false, func(): view.terrain.relief.visible = true],
		["decor_hidden", func(): hide.call(decor, false), func(): hide.call(decor, true)],
		["units_hidden", func(): hide.call(view.views.values(), false), func(): hide.call(view.views.values(), true)],
		["effects_hidden", func(): view.effects.visible = false, func(): view.effects.visible = true],
		["overlay_hidden", func(): view.overlay.visible = false, func(): view.overlay.visible = true],
		["hud_widgets_hidden", func():
			main.hud.visible = false
			main.host.layer.visible = false, func():
			main.hud.visible = true
			main.host.layer.visible = true],
	]
	out["ablation"] = {}
	for entry in list:
		if not only.is_empty() and not entry[0] in only:
			continue
		entry[1].call()
		out["ablation"][entry[0]] = await _frames()
		entry[2].call()
		print("PROBE %s %s" % [entry[0], JSON.stringify(out["ablation"][entry[0]])])
		_save()
	out["full_again"] = await _frames()

# Script time of one client frame with a large group (mock scene "army"), part by part; works headless.
func _cpu() -> void:
	var view: Node3D = main.view
	var state: RefCounted = main.state
	state.select(state.own_units().slice(0, 100))
	await create_timer(2.0).timeout
	main.set_process(false)
	var parts := {
		"state.tick": func(): state.tick(0.016),
		"view.update": func(): view.update(0.016),
		"  units.animate": func():
			for v in view.views.values():
				v.animate(0.016, 0.0),
		"  lights": func():
			view.lights.units(view.views, state.units, view.clock)
			view.lights.apply(view.camera.focus),
		"  ranges": func(): view.ranges.update(0.016),
		"  ghost.plans": func(): view.ghost.update_plans(view.planner),
	}
	out["units"] = state.units.size()
	out["cpu_ms"] = {}
	for name in parts:
		var begin := Time.get_ticks_usec()
		for i in 200:
			parts[name].call()
		out["cpu_ms"][name] = snappedf((Time.get_ticks_usec() - begin) / 200000.0, 0.001)
	# One state message of the bridge (link.poll) against a frame without one.
	var polls := []
	for i in 600:
		await process_frame
		var begin := Time.get_ticks_usec()
		main.link.poll()
		var took := (Time.get_ticks_usec() - begin) / 1000.0
		if took > 0.5:
			polls.append(took)
		state.tick(0.016)
		view.update(0.016)
		if i % 4 == 0:
			await create_timer(0.016).timeout
	polls.sort()
	out["poll_messages_ms"] = {"count": polls.size(), "median": polls[polls.size() / 2] if polls else 0.0,
		"max": polls[-1] if polls else 0.0}
	main.set_process(true)
	# Frame intervals of the running client without drawing, and without one part of the 2D picture.
	out["frame_intervals"] = {"all": await _intervals()}
	for entry in [["no_overlay", [view.overlay]], ["no_widgets", [main.host.layer]], ["no_hud", [main.hud]]]:
		for node in entry[1]:
			node.visible = false
			node.process_mode = Node.PROCESS_MODE_DISABLED
		out["frame_intervals"][entry[0]] = await _intervals()
		for node in entry[1]:
			node.visible = true
			node.process_mode = Node.PROCESS_MODE_INHERIT

func _intervals() -> Dictionary:
	await create_timer(0.5).timeout
	var times := []
	var last := Time.get_ticks_usec()
	var end := Time.get_ticks_msec() + 4000
	while Time.get_ticks_msec() < end:
		await process_frame
		var now := Time.get_ticks_usec()
		times.append((now - last) / 1000.0)
		last = now
	var sum := 0.0
	for t in times:
		sum += t
	times.sort()
	return {"frames": times.size(), "mean": snappedf(sum / times.size(), 0.01),
		"median": times[times.size() / 2], "p95": times[times.size() * 95 / 100], "max": times[-1]}

# Written after every step: a run cut off by the time limit keeps what it measured.
func _save() -> void:
	var file := FileAccess.open(_arg("--probe-out="), FileAccess.WRITE)
	file.store_string(JSON.stringify(out, " "))
	file.close()

func _finish() -> void:
	_save()
	print("PROBE OK")
	main.queue_free()
	await process_frame
	await process_frame
	quit(0)
