extends "res://host_test/reach_run.gd"
# Warnings and reply sounds (tests/test_warnings.py): widgets attack_warning, nuke_warning and noises.

var sounds: Array = []  # [name, volume] as the noises widget played them
var now := 100.0        # seconds, the clock of the noises widget

func _hit(id: int, def: String, at: Vector3, damage := 50.0, over := {}) -> Dictionary:
	return {"unit": id, "def": def, "pos": [at.x, at.y, at.z], "damage": damage}.merged(over, true)

func _damage(frame: int, hits: Array) -> void:
	main.state.set_frame(frame)
	_send("events", {"events": [], "damaged": hits})

func _camera_at() -> Vector3:
	var goal: Vector3 = main.view.camera.focus_goal
	return Vector3(goal.x, 0, goal.z)

# A point of the map far from what the camera shows.
func _far() -> Vector3:
	var at := _camera_at()
	return Vector3(100 if at.x > 4096 else 8000, 0, 100 if at.z > 4096 else 8000)

func _part_attack() -> void:
	var widget: Node = main.host.widget("attack_warning")
	_check(widget != null, "widget loaded: %s" % [main.host.errors])
	main.view.camera.distance_goal = 800.0  # close up: far out the camera stays near the map centre
	await _frames(60)
	var near := _camera_at()
	var far := _far()
	_damage(100, [_hit(1, "raider", far)])
	_check(widget.count == 0, "no warning in the first DELAY frames")
	_damage(200, [_hit(1, "raider", near)])
	_check(widget.count == 0 and not widget.panel.visible, "no warning for a unit in view")
	_damage(201, [_hit(1, "raider", near), _hit(2, "raider", far)])
	_check(widget.count == 1 and widget.panel.visible, "warning for the unit out of view")
	_check(widget.panel.text == "x is under attack" and widget.panel.key == "F3", "text and key: %s %s"
		% [widget.panel.text, widget.panel.key])
	_damage(350, [_hit(2, "raider", far)])
	_check(widget.count == 1, "throttled: 149 frames later")
	_damage(351, [_hit(2, "raider", far)])
	_check(widget.count == 2, "again after DELAY frames")
	var key := InputEventKey.new()
	key.keycode = KEY_F3
	key.physical_keycode = KEY_F3
	key.pressed = true
	root.push_input(key)
	await _frames(40)
	_check(Vector2(_camera_at().x - far.x, _camera_at().z - far.z).length() < 600, "F3 jumps: %s %s"
		% [_camera_at(), far])
	widget.panel.expire(Time.get_ticks_msec() + 1)
	_check(not widget.panel.visible, "the line expires")
	_send("events", {"events": [], "damaged": [_hit(2, "raider", far, -1.0), {"unit": "x"}, 5]})
	_damage(600, [])
	_check(widget.count == 2, "invalid hits ignored")
	_damage(10, [_hit(2, "raider", near + Vector3(-5000, 0, 0))])
	_check(widget.count == 2 and widget.warned == 0, "a new match resets")
	main.state.spectator = true
	_damage(900, [_hit(2, "raider", _far())])
	_check(widget.count == 2, "spectators get no warning")

func _part_nuke() -> void:
	var widget: Node = main.host.widget("nuke_warning")
	_check(widget != null, "widget loaded: %s" % [main.host.errors])
	widget.set_process(false)
	_check(not widget.panel.visible, "hidden without the flag")
	_send("game", {"phase": "running", "frame": 2, "nuke_warning": "yes"})
	_check(not widget.panel.visible, "only true counts")
	_send("game", {"phase": "running", "frame": 3, "nuke_warning": true})
	_check(widget.panel.visible and widget.panel.shade == 0, "shown with the flag")
	widget.step(0.39)
	_check(widget.panel.shade == 0, "no change before 0.4 s")
	widget.step(0.02)
	_check(widget.panel.shade == 1, "colour changes")
	widget.step(0.4)
	_check(widget.panel.shade == 0 and widget.panel.visible, "and back")
	_send("game", {"phase": "running", "frame": 4})
	_check(widget.panel.visible, "stays until the next change")
	widget.step(0.4)
	_check(not widget.panel.visible, "leaves without the flag")
	main.state.spectator = true
	_send("hello", {"map": "m", "map_size": [8192, 8192], "my_team": 0, "my_ally_team": 0, "spectator": true,
		"teams": []})
	_send("game", {"phase": "running", "frame": 5, "nuke_warning": true})
	_check(widget.panel.visible, "spectators see it")
	await _frames()
	var box: Rect2 = widget.panel.banner()
	_check(Rect2(0, 0, 1280, 720).encloses(box) and box.position.y == 109.0, "banner at the top: %s" % [box])
	_check(widget.api.set_setting("huge", true) == "", "setting accepted")
	_check(absf(widget.panel.banner().get_center().y - 360.0) <= 1.0, "huge: in the middle")

func _kinds() -> Array:
	var out := sounds.map(func(s): return s[0])
	sounds.clear()
	return out

func _part_noises() -> void:
	var widget: Node = main.host.widget("noises")
	_check(widget != null, "widget loaded: %s" % [main.host.errors])
	widget.clock = func() -> float: return now
	widget.played.connect(func(sound, volume): sounds.append([sound, volume]))
	main.commands.send = func(_msg): return true
	_send("catalog", {"units": {"raider": _type({}, true), "con": _type({"builder": true,
		"build_options": ["solar"]}, true), "solar": _type(), "mute": _type({}, true),
		"dynnew": _type({"commander": true}, true)}, "weapons": {}, "menu": {}})
	_snap([_unit(1, "raider", 100, 100), _unit(2, "con", 200, 100), _unit(3, "mute", 300, 100),
		_unit(4, "dynnew", 400, 100)])
	main.state.select([1, 2])
	_check(sounds == [["pick", 0.5]], "selection sound of the first unit: %s" % [sounds])
	sounds.clear()
	main.state.select([1])
	_check(_kinds() == [], "selection within the cooldown is silent")
	now += 0.31
	main.state.select([1, 2])
	_check(_kinds() == ["pick"], "again after the cooldown")
	main.state.double_click_ms = 450
	now += 0.4
	main.state.select([1])
	_check(_kinds() == [], "the double click time is the default cooldown")
	main.state.double_click_ms = -1
	main.commands.stop()
	_check(sounds == [["okay", 2.0]], "order reply with the unit volume: %s" % [sounds])
	sounds.clear()
	main.commands.stop()
	_check(_kinds() == [], "orders in quick succession sound once")
	now += 0.06
	main.commands.stop()
	_check(_kinds() == ["okay"], "and again after the cooldown")
	main.state.select([2])
	sounds.clear()
	now += 1.0
	main.commands.build("solar", Vector3(500, 0, 500), 0)
	_check(sounds == [["hammer", 1.0]], "build order at the order volume: %s" % [sounds])
	sounds.clear()
	main.state.select([3])
	now += 1.0
	main.commands.stop()
	_check(_kinds() == [], "a unit without sounds and a missing or broken file stay silent")
	_check(main.view.assets.sound("broken") == null and main.view.assets.sound("outside") == null, "rejected")
	_damage(100, [_hit(1, "raider", Vector3.ZERO)])
	_check(_kinds() == [], "only commanders have an alarm")
	_damage(101, [_hit(4, "dynnew", Vector3.ZERO, 0.5)])
	_check(_kinds() == [], "below 1 damage silent")
	_damage(102, [_hit(4, "dynnew", Vector3.ZERO, 5.0, {"hp": 0.5})])
	_check(sounds == [["alarm", 0.75]], "commander alarm: %s" % [sounds])
	sounds.clear()
	now += 11.9
	_damage(103, [_hit(4, "dynnew", Vector3.ZERO, 5.0, {"hp": 0.5})])
	_check(_kinds() == [], "alarm throttled for 20 * health + 2 s")
	now += 0.2
	_damage(104, [_hit(4, "dynnew", Vector3.ZERO, 5.0, {"hp": 0.5})])
	_check(_kinds() == ["alarm"], "alarm repeats")
	_check(widget.api.set_setting("attack_volume", 0.0) == "", "setting accepted")
	now += 30.0
	_damage(105, [_hit(4, "dynnew", Vector3.ZERO)])
	_check(sounds == [["alarm", 0.0]], "volume setting applies")
