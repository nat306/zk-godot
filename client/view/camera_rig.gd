extends Camera3D
# Kamera ueber dem Gelaende: Schwenken, Drehen, Zoom, Anfahren. Kennt keine Eingabegeraete.

const ZOOM_MIN := 90.0
const ZOOM_CLOSE := 420.0
const START_BELOW := 0.52  # align(): screen position of the origin below the centre
const AHEAD_MAX := 0.66    # align(): largest part of the reach to look ahead
const START_LOWEST := 0.8   # align(): lowest screen position of the origin
# Smoothing: after smooth_time seconds all but exp(-SETTLE) of a camera movement is done (frame rate independent).
const SMOOTH_TIME := 0.3    # ZK camera_smoothcam.lua "camSpeed"
const SETTLE := 3.6

var terrain: Node3D = null  # height_at, ray_hit; ohne: Ebene y = 0
var map_size := Vector2(8192, 8192)
var focus := Vector3(4096, 0, 4096)
var focus_goal := Vector3(4096, 0, 4096)
var distance := 8000.0
var distance_goal := 8000.0
var yaw := 0.0        # 0: Blick nach Norden (-z)
var yaw_goal := 0.0
var pitch_fixed := -1.0  # Grad; < 0: nach Abstand
var lift := 0.0  # Blickpunkt ueber dem Boden (Bilder)
var fixed := false  # Bilder: Kamera steht fest (set_view), update() aendert nichts
var smooth_time := SMOOTH_TIME  # 0: the camera follows at once
var glide_time := 0.0  # smooth time of a running restore(), until the player moves the camera
var glide_left := 0.0

func _ready() -> void:
	fov = 45.0
	far = 60000.0

func frame_map(size: Vector2) -> void:
	map_size = size
	focus = Vector3(size.x / 2.0, 0, size.y / 2.0)
	focus_goal = focus
	distance = maxf(size.x, size.y) * 1.1
	distance_goal = distance
	yaw = 0.0
	yaw_goal = 0.0
	update(0.0)

func zoom_max() -> float:
	return maxf(map_size.x, map_size.y) * 1.4

# Nah flacher, weit oben steiler.
func pitch_deg() -> float:
	return pitch_deg_at(distance)

func pitch_deg_at(at: float) -> float:
	if pitch_fixed >= 0.0:
		return pitch_fixed
	return lerpf(24.0, 66.0, clampf(inverse_lerp(ZOOM_MIN, 4000.0, at), 0.0, 1.0))

func update(delta: float) -> void:
	if fixed:
		return
	var time := glide_time if glide_left > 0.0 else smooth_time
	glide_left = maxf(glide_left - delta, 0.0)
	var weight := 1.0 - exp(-SETTLE / time * delta) if delta > 0.0 and time > 0.0 else 1.0
	# Nur waagerecht zum Ziel; die Hoehe folgt dem Boden (vorher zog focus_goal.y = 0 den Blick unter den Boden).
	var flat := Vector3(focus.x, 0.0, focus.z).lerp(focus_goal, weight)
	focus = Vector3(flat.x, focus.y, flat.z)
	distance = lerpf(distance, distance_goal, weight)
	yaw = lerp_angle(yaw, yaw_goal, weight)
	var ground := _height(focus.x, focus.z) + lift
	focus.y = lerpf(focus.y, ground, weight)
	var pitch := deg_to_rad(pitch_deg())
	var eye := focus + Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * distance
	# Nicht unter das Gelaende.
	eye.y = maxf(eye.y, _height(eye.x, eye.z) + 12.0)
	near = clampf(distance * 0.02, 1.0, 40.0)
	look_at_from_position(eye, focus, Vector3.UP)

# Sofort setzen (ohne Nachlauf), fuer Bilder und Tests.
func place(at: Vector3, dist: float, turn_deg: float, pitch: float) -> void:
	glide_left = 0.0
	focus_goal = Vector3(at.x, 0, at.z)
	lift = at.y - _height(at.x, at.z) if at.y > _height(at.x, at.z) else 0.0
	focus = Vector3(at.x, _height(at.x, at.z) + lift, at.z)
	distance_goal = dist
	distance = dist
	yaw_goal = deg_to_rad(turn_deg)
	yaw = yaw_goal
	pitch_fixed = pitch
	fixed = false
	update(0.0)

# Feste Kamera aus Augpunkt und Ziel (Bildvergleiche mit aufgezeichneten Kameras).
func set_view(eye: Vector3, target: Vector3) -> void:
	fixed = true
	focus = target
	focus_goal = Vector3(target.x, 0, target.z)
	distance = eye.distance_to(target)
	distance_goal = distance
	near = clampf(distance * 0.02, 1.0, 40.0)
	look_at_from_position(eye, target, Vector3.UP)

# Kameraangaben in Recoil-Koordinaten (Elmos, x Ost, y oben, z Sued).
func describe() -> Dictionary:
	var eye := global_position
	var forward := -global_basis.z
	return {"eye": [snappedf(eye.x, 0.1), snappedf(eye.y, 0.1), snappedf(eye.z, 0.1)],
		"target": [snappedf(focus.x, 0.1), snappedf(focus.y, 0.1), snappedf(focus.z, 0.1)],
		"distance": snappedf(distance, 0.1),
		"heading_deg": snappedf(fposmod(rad_to_deg(atan2(forward.x, forward.z)), 360.0), 0.1),
		"pitch_down_deg": snappedf(rad_to_deg(-asin(clampf(forward.y, -1.0, 1.0))), 0.1),
		"fov_vertical_deg": fov}

# What a saved camera position needs.
func snapshot() -> Dictionary:
	return {"focus": Vector2(focus_goal.x, focus_goal.z), "distance": distance_goal, "yaw": yaw_goal,
		"pitch": pitch_fixed, "lift": lift}

# Back to a snapshot(). seconds: duration of the movement, 0 jumps. Without zoom only the point changes.
func restore(saved: Dictionary, seconds: float, with_zoom := true) -> void:
	if fixed:
		return
	if with_zoom:
		distance_goal = clampf(saved["distance"], ZOOM_MIN, zoom_max())
		yaw_goal = saved["yaw"]
		pitch_fixed = saved["pitch"]
		lift = saved["lift"]
	var at: Vector2 = saved["focus"]
	focus_goal = _clamp_focus(Vector3(at.x, 0, at.y))
	glide_time = seconds
	glide_left = seconds * 2.0
	if seconds <= 0.0:
		distance = distance_goal
		yaw = yaw_goal
		focus = Vector3(focus_goal.x, _height(focus_goal.x, focus_goal.z) + lift, focus_goal.z)
		update(0.0)

func pan(offset: Vector2) -> void:
	glide_left = 0.0
	var turned := offset.rotated(-yaw)
	focus_goal = _clamp_focus(focus_goal + Vector3(turned.x, 0, turned.y))

func turn(radians: float) -> void:
	glide_left = 0.0
	yaw_goal += radians

# Heading along direction (unit vector on the ground), looking ahead of origin so that origin appears
# START_BELOW of the half screen height below the centre, at most AHEAD_MAX of reach ahead. Where the camera
# limits hold the view near the map centre, it zooms out as far as needed (up to zoom_max) to keep origin
# within START_LOWEST. Applies at once.
func align(origin: Vector2, direction: Vector2, reach: float) -> void:
	if fixed or direction.is_zero_approx():
		return
	glide_left = 0.0
	yaw_goal = atan2(-direction.x, -direction.y)
	var down := deg_to_rad(pitch_deg_at(distance_goal))
	var slope := START_BELOW * tan(deg_to_rad(fov) / 2.0)
	var ahead := minf(distance_goal * slope / (sin(down) + slope * cos(down)), maxf(reach, 0.0) * AHEAD_MAX)
	var look := origin + direction.normalized() * ahead
	focus_goal = _clamp_focus(Vector3(look.x, 0, look.y))
	var behind := (Vector2(focus_goal.x, focus_goal.z) - origin).dot(direction.normalized())
	var needed := behind * (sin(down) / (START_LOWEST * tan(deg_to_rad(fov) / 2.0)) + cos(down))
	if needed > distance_goal:
		distance_goal = minf(needed, zoom_max())
		distance = distance_goal
		focus_goal = _clamp_focus(Vector3(look.x, 0, look.y))
	yaw = yaw_goal
	focus = Vector3(focus_goal.x, _height(focus_goal.x, focus_goal.z) + lift, focus_goal.z)
	update(0.0)

# Verschiebt so, dass der Bodenpunkt unter "from" nach "to" wandert (Ziehen, ohne Nachlauf).
func drag(from: Vector2, to: Vector2) -> void:
	glide_left = 0.0
	var before = ground_point(from)
	var now = ground_point(to)
	if before != null and now != null:
		focus_goal = _clamp_focus(focus_goal + Vector3(before.x - now.x, 0, before.z - now.z))
		focus.x = focus_goal.x
		focus.z = focus_goal.z

func zoom(factor: float, screen: Vector2) -> void:
	glide_left = 0.0
	pitch_fixed = -1.0
	lift = 0.0
	var wanted := clampf(distance_goal * factor, ZOOM_MIN, zoom_max())
	var hit = ground_point(screen)
	if hit != null:
		# Der Punkt unter dem Zeiger bleibt etwa an seiner Stelle.
		var shift: Vector3 = (hit - focus_goal) * (1.0 - wanted / distance_goal)
		focus_goal += Vector3(shift.x, 0, shift.z)
	distance_goal = wanted
	focus_goal = _clamp_focus(focus_goal)

func approach(point: Vector3) -> void:
	glide_left = 0.0
	distance_goal = minf(distance_goal, ZOOM_CLOSE)
	focus_goal = _clamp_focus(Vector3(point.x, 0, point.z))

# Bodenpunkt unter dem Bildschirmpunkt oder null.
func ground_point(screen: Vector2):
	var origin := project_ray_origin(screen)
	var dir := project_ray_normal(screen)
	if terrain != null:
		return terrain.ray_hit(origin, dir)
	return Plane(Vector3.UP, 0.0).intersects_ray(origin, dir)

func _height(x: float, z: float) -> float:
	return terrain.height_at(x, z) if terrain != null else 0.0

func _clamp_focus(p: Vector3) -> Vector3:
	# Weit herausgezoomt rueckt der Blick zur Kartenmitte.
	var margin := map_size * 0.5 * smoothstep(0.25, 0.8, distance_goal / zoom_max())
	return Vector3(clampf(p.x, margin.x, map_size.x - margin.x), 0.0, clampf(p.z, margin.y, map_size.y - margin.y))
