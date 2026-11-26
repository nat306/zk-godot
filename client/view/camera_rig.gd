extends Camera3D
# Kamera ueber der Anzeigeebene y = 0: Schwenken, Zoom, Anfahren. Kennt keine Eingabegeraete.

const ZOOM_MIN := 260.0
const ZOOM_CLOSE := 620.0

var map_size := Vector2(8192, 8192)
var focus := Vector3(4096, 0, 4096)
var focus_goal := Vector3(4096, 0, 4096)
var distance := 8000.0
var distance_goal := 8000.0

func _ready() -> void:
	fov = 45.0
	far = 60000.0

func frame_map(size: Vector2) -> void:
	map_size = size
	focus = Vector3(size.x / 2.0, 0, size.y / 2.0)
	focus_goal = focus
	distance = maxf(size.x, size.y) * 1.1
	distance_goal = distance
	update(0.0)

func zoom_max() -> float:
	return maxf(map_size.x, map_size.y) * 1.4

func update(delta: float) -> void:
	var weight := 1.0 - exp(-12.0 * delta)
	focus = focus.lerp(focus_goal, weight)
	distance = lerpf(distance, distance_goal, weight)
	# Nah flacher, weit oben steiler.
	var pitch := deg_to_rad(lerpf(40.0, 66.0, clampf(inverse_lerp(ZOOM_MIN, 4000.0, distance), 0.0, 1.0)))
	var eye := focus + Vector3(0, sin(pitch), cos(pitch)) * distance
	near = maxf(5.0, distance * 0.03)
	look_at_from_position(eye, focus, Vector3.UP)

func pan(offset: Vector2) -> void:
	focus_goal = _clamp_focus(focus_goal + Vector3(offset.x, 0, offset.y))

# Verschiebt so, dass der Bodenpunkt unter "from" nach "to" wandert (Ziehen, ohne Nachlauf).
func drag(from: Vector2, to: Vector2) -> void:
	var before = ground_point(from)
	var now = ground_point(to)
	if before != null and now != null:
		pan(Vector2(before.x - now.x, before.z - now.z))
		focus = focus_goal

func zoom(factor: float, screen: Vector2) -> void:
	var wanted := clampf(distance_goal * factor, ZOOM_MIN, zoom_max())
	var hit = ground_point(screen)
	if hit != null:
		# Der Punkt unter dem Zeiger bleibt etwa an seiner Stelle.
		focus_goal += (hit - focus_goal) * (1.0 - wanted / distance_goal)
	distance_goal = wanted
	focus_goal = _clamp_focus(focus_goal)

func approach(point: Vector3) -> void:
	distance_goal = minf(distance_goal, ZOOM_CLOSE)
	focus_goal = _clamp_focus(Vector3(point.x, 0, point.z))

# Punkt auf der Anzeigeebene unter dem Bildschirmpunkt oder null.
func ground_point(screen: Vector2):
	return Plane(Vector3.UP, 0.0).intersects_ray(project_ray_origin(screen), project_ray_normal(screen))

func _clamp_focus(p: Vector3) -> Vector3:
	# Weit herausgezoomt rueckt der Blick zur Kartenmitte.
	var margin := map_size * 0.5 * smoothstep(0.25, 0.8, distance_goal / zoom_max())
	return Vector3(clampf(p.x, margin.x, map_size.x - margin.x), 0.0, clampf(p.z, margin.y, map_size.y - margin.y))
