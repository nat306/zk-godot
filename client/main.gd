extends Node3D
# M2/M3: lauscht auf 127.0.0.1:47800, liest Zeilen-JSON (protocol/PROTOCOL.md v0),
# stellt Einheiten als einfache Koerper dar und sendet move-Befehle.
# Testmodus: godot --headless --path client -- --test-move

const HOST := "127.0.0.1"
const PORT := 47800
const MAX_BUFFER := 4 * 1024 * 1024
const PICK_RADIUS_PX := 24.0
const UNIT_SIZE := 48.0
const TEST_DISTANCE := 400.0
const TEST_ARRIVED := 80.0
const TEST_TIMEOUT := 90.0

var server := TCPServer.new()
var peer: StreamPeerTCP = null
var buffer := PackedByteArray()
var hello_text := "-"
var frame_text := "-"
var status_text := "-"
var map_size := Vector2(8192, 8192)

var units := {}      # id -> Dictionary aus dem Protokoll
var bodies := {}     # id -> MeshInstance3D
var materials := {}  # Farbschluessel -> StandardMaterial3D
var selected := -1
var command_seq := 0

var camera: Camera3D
var ground: MeshInstance3D
var marker: MeshInstance3D

var test_mode := false
var test_unit := -1
var test_start := Vector3.ZERO
var test_target := Vector3.ZERO
var test_command := ""
var test_accepted := false
var test_time := 0.0
var test_report := 0.0

@onready var label: Label = $UI/Label

func _ready() -> void:
	test_mode = "--test-move" in OS.get_cmdline_user_args()
	_build_scene()
	var err := server.listen(PORT, HOST)
	if err != OK:
		_show("Listen fehlgeschlagen (%d)" % err)
		if test_mode:
			_test_finish(false, "Listen fehlgeschlagen")
		return
	_show("Warte auf Bridge ...")

func _build_scene() -> void:
	camera = Camera3D.new()
	camera.far = 60000.0
	add_child(camera)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, 30, 0)
	add_child(sun)
	ground = MeshInstance3D.new()
	ground.mesh = PlaneMesh.new()
	ground.material_override = _material(Color(0.25, 0.22, 0.2))
	add_child(ground)
	marker = MeshInstance3D.new()
	var ring := TorusMesh.new()
	ring.inner_radius = UNIT_SIZE * 0.8
	ring.outer_radius = UNIT_SIZE
	marker.mesh = ring
	marker.material_override = _material(Color.YELLOW)
	marker.visible = false
	add_child(marker)
	_frame_map()

func _frame_map() -> void:
	var center := Vector3(map_size.x / 2.0, 0, map_size.y / 2.0)
	(ground.mesh as PlaneMesh).size = map_size
	ground.position = center
	var extent := maxf(map_size.x, map_size.y)
	camera.position = center + Vector3(0, extent * 0.95, extent * 0.6)
	camera.look_at_from_position(camera.position, center, Vector3.UP)

func _material(color: Color) -> StandardMaterial3D:
	if not materials.has(color):
		var m := StandardMaterial3D.new()
		m.albedo_color = color
		materials[color] = m
	return materials[color]

func _color(unit: Dictionary) -> Color:
	match unit.get("visibility", ""):
		"own":
			return Color(0.2, 0.45, 1.0)
		"ally":
			return Color(0.2, 0.8, 0.35)
		"enemy":
			# Gegnerteams bleiben unterscheidbar (Rottoene).
			return Color.from_hsv(fposmod(int(unit.get("team", 0)) * 0.07 - 0.07, 1.0), 0.85, 0.9)
	return Color(0.6, 0.6, 0.6)

func _process(delta: float) -> void:
	if test_mode:
		_test_tick(delta)
	if peer == null:
		if server.is_connection_available():
			peer = server.take_connection()
			buffer.clear()
			print("Bridge verbunden")
		return
	peer.poll()
	if peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
		_disconnect()
		return
	var n := peer.get_available_bytes()
	if n > 0:
		var res := peer.get_data(n)
		if res[0] == OK:
			buffer.append_array(res[1])
	var start := 0
	while true:
		var i := buffer.find(10, start)
		if i < 0:
			break
		_handle(buffer.slice(start, i).get_string_from_utf8())
		start = i + 1
	if start > 0:
		buffer = buffer.slice(start)
	if buffer.size() > MAX_BUFFER:
		push_warning("Zeile zu lang, trenne")
		_disconnect()

func _disconnect() -> void:
	print("Bridge getrennt")
	if peer != null:
		peer.disconnect_from_host()
	peer = null
	buffer.clear()
	for id in units.keys():
		_remove_unit(id)
	_show("Warte auf Bridge ...")

func _handle(line: String) -> void:
	var msg = JSON.parse_string(line)
	if typeof(msg) != TYPE_DICTIONARY:
		push_warning("Ungueltige Zeile")
		return
	if int(msg.get("protocol_version", -1)) != 0:
		push_warning("Andere protocol_version")
		return
	match msg.get("msg", ""):
		"hello":
			hello_text = "%s / %s / %s" % [msg.get("engine", "?"), msg.get("game", "?"), msg.get("map", "?")]
			print("hello: ", hello_text)
			var size = msg.get("map_size")
			if size is Array and size.size() == 2:
				map_size = Vector2(size[0], size[1])
				_frame_map()
		"status":
			if msg.has("command_id"):
				status_text = "%s: %s" % [msg.get("command_id"), msg.get("text", "")]
				print("status: ", status_text)
				if msg.get("command_id") == test_command:
					test_accepted = true
			else:
				frame_text = str(int(msg.get("frame", 0)))
		"error":
			status_text = "Fehler %s: %s" % [msg.get("code", "?"), msg.get("text", "")]
			print("error: ", status_text, " command_id=", msg.get("command_id", "-"))
			if test_mode and msg.get("command_id", "") == test_command:
				_test_finish(false, status_text)
		"snapshot":
			frame_text = str(int(msg.get("frame", 0)))
			var seen := {}
			for u in msg.get("units", []):
				var id := _apply_unit(u)
				if id >= 0:
					seen[id] = true
			for id in units.keys():
				if not seen.has(id):
					_remove_unit(id)
		"unit_created":
			_apply_unit(msg.get("unit"))
		"unit_removed":
			_remove_unit(int(msg.get("id", -1)))
	_show("hello: %s\nFrame: %s  Einheiten: %d  Auswahl: %s\n%s" % [
		hello_text, frame_text, units.size(), str(selected) if selected >= 0 else "-", status_text])

func _apply_unit(u) -> int:
	if not (u is Dictionary and u.has("id") and u.get("pos") is Array and u["pos"].size() == 3):
		return -1
	var id := int(u["id"])
	var visibility: String = u.get("visibility", "")
	var body: MeshInstance3D = bodies.get(id)
	if body == null:
		body = MeshInstance3D.new()
		add_child(body)
		bodies[id] = body
	if not units.has(id) or units[id].get("visibility") != visibility:
		if visibility == "radar":
			var sphere := SphereMesh.new()
			sphere.radius = UNIT_SIZE * 0.5
			sphere.height = UNIT_SIZE
			body.mesh = sphere
		else:
			var box := BoxMesh.new()
			box.size = Vector3(UNIT_SIZE, UNIT_SIZE, UNIT_SIZE * 1.5)
			body.mesh = box
	units[id] = u
	body.material_override = _material(_color(u))
	body.position = _position(id) + Vector3(0, UNIT_SIZE * 0.5, 0)
	body.rotation.y = float(u.get("dir", 0.0))
	if id == selected:
		if visibility == "own":
			marker.position = _position(id)
		else:
			_select(-1)
	return id

func _remove_unit(id: int) -> void:
	if bodies.has(id):
		bodies[id].queue_free()
		bodies.erase(id)
	units.erase(id)
	if id == selected:
		_select(-1)

func _position(id: int) -> Vector3:
	var p: Array = units[id]["pos"]
	return Vector3(p[0], p[1], p[2])

func _select(id: int) -> void:
	selected = id
	marker.visible = id >= 0
	if id >= 0:
		marker.position = _position(id)
		print("Auswahl: ", id)

func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT):
		return
	var best := -1
	var best_distance := PICK_RADIUS_PX
	for id in units:
		if units[id].get("visibility") != "own" or camera.is_position_behind(bodies[id].position):
			continue
		var d := camera.unproject_position(bodies[id].position).distance_to(event.position)
		if d <= best_distance:
			best = id
			best_distance = d
	if best >= 0:
		_select(best)
		return
	if selected < 0:
		return
	# Boden: Ebene auf Hoehe der Einheit (Gelaende unbekannt, die Bridge setzt die Zielhoehe).
	var plane := Plane(Vector3.UP, _position(selected).y)
	var hit = plane.intersects_ray(camera.project_ray_origin(event.position), camera.project_ray_normal(event.position))
	if hit == null or hit.x < 0 or hit.z < 0 or hit.x > map_size.x or hit.z > map_size.y:
		return
	send_move(selected, hit)

func send_move(unit: int, target: Vector3) -> String:
	if peer == null or peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
		return ""
	command_seq += 1
	# Zeitanteil haelt die id ueber Neustarts des Clients eindeutig.
	var id := "g%d-%d" % [int(Time.get_unix_time_from_system()), command_seq]
	var line := JSON.stringify({"protocol_version": 0, "msg": "command", "id": id, "seq": command_seq,
		"type": "move", "unit": unit, "target": [target.x, target.y, target.z]}) + "\n"
	if peer.put_data(line.to_utf8_buffer()) != OK:
		return ""
	print("move gesendet: id=%s unit=%d target=%s" % [id, unit, _fmt(target)])
	return id

func _fmt(v: Vector3) -> String:
	return "(%.1f, %.1f, %.1f)" % [v.x, v.y, v.z]

func _test_tick(delta: float) -> void:
	test_time += delta
	if test_time > TEST_TIMEOUT and test_unit < 0:
		_test_finish(false, "keine eigene Einheit")
		return
	if test_unit < 0:
		var own := units.keys().filter(func(id): return units[id].get("visibility") == "own")
		# Erst nach Spielstart: vorher nimmt die Engine keine Befehle an.
		if own.is_empty() or int(frame_text) < 90:
			return
		own.sort()
		test_unit = own[0]
		test_start = _position(test_unit)
		var toward := Vector3(map_size.x / 2.0 - test_start.x, 0, map_size.y / 2.0 - test_start.z)
		toward = toward.normalized() if toward.length() > 1.0 else Vector3.RIGHT
		test_target = test_start + toward * TEST_DISTANCE
		_select(test_unit)
		print("TEST start: unit=%d defid=%s frame=%s pos=%s" % [test_unit, units[test_unit].get("defid"), frame_text, _fmt(test_start)])
		test_command = send_move(test_unit, test_target)
		if test_command == "":
			_test_finish(false, "Senden fehlgeschlagen")
			return
		print("TEST ziel: ", _fmt(test_target))
		test_time = 0.0
		return
	if not units.has(test_unit):
		_test_finish(false, "Einheit verschwunden")
		return
	var pos := _position(test_unit)
	var rest := Vector2(pos.x - test_target.x, pos.z - test_target.z).length()
	test_report += delta
	var arrived := test_accepted and rest <= TEST_ARRIVED
	if test_report >= 1.0 or arrived or test_time > TEST_TIMEOUT:
		test_report = 0.0
		print("TEST pos: frame=%s pos=%s rest=%.1f" % [frame_text, _fmt(pos), rest])
	if arrived:
		_test_finish(true, "Ziel erreicht, Start-Rest %.1f, jetzt %.1f" % [TEST_DISTANCE, rest])
	elif test_time > TEST_TIMEOUT:
		_test_finish(false, "Ziel nicht erreicht, rest=%.1f accepted=%s" % [rest, test_accepted])

func _test_finish(ok: bool, text: String) -> void:
	print("TEST %s: %s" % ["OK" if ok else "FAIL", text])
	test_mode = false
	get_tree().quit(0 if ok else 1)

func _show(t: String) -> void:
	label.text = t
