extends Node3D
# Eine dargestellte Einheit: Modell (im Bau als Nanoframe), Teamring, Schild, Staub beim Laufen, weiche
# Bewegung zwischen Snapshots.

const Shapes := preload("res://view/shapes.gd")
const UnitModel := preload("res://view/unit_model.gd")
const Nanoframe := preload("res://view/nanoframe.gd")
const SHIELD_SHADER := preload("res://view/shield.gdshader")
const SPAN_MARGIN := 1.1  # etwas laenger als der Snapshot-Abstand, damit Schwankungen nicht stocken
const TELEPORT_DISTANCE := 600.0

var model: Node3D
var rig
var base: Node3D
var shield: MeshInstance3D = null
var dust: CPUParticles3D = null
var radius := 18.0
var building := false
var from := Vector3.ZERO
var to := Vector3.ZERO
var t := 1.0
var heading := 0.0
var turn_from := 0.0
var span := 0.1
var phase := 0.0
var stride := 0.0
var still := 0.0
var clock := 0.0
var build := -1.0  # Baufortschritt 0..1; < 0: fertig
var team := Color.WHITE
var tall := 0.0     # Modellhoehe, erst fuer Baustellen bestimmt
var frame := []     # Nanoframe: voriger Stand je Teil (nanoframe.gd)
var frame_y := 0.0  # Bodenhoehe, fuer die die Bauhoehe gilt
var settled := false  # standing with the final pose applied: only clock driven parts still move
var ring_far := -1.0  # distance fade the team ring currently shows

# Baufortschritt anzeigen (< 0: fertig). Im Bau: Nanoframe, kein Schild, keine Bewegung der Teile.
func set_build(progress: float) -> void:
	if progress == build:
		return
	var was := build >= 0.0
	build = progress
	if shield != null:
		shield.visible = build < 0.0
	if build < 0.0:
		Nanoframe.restore(frame)
		frame = []
		return
	if not was:
		rig.animate(0.0, 0.0, 0.0)
		tall = Nanoframe.height(model)
		frame = Nanoframe.apply(model, team)
		if dust != null:
			dust.emitting = false
	_show_build()

func _show_build() -> void:
	frame_y = position.y
	Nanoframe.show_progress(frame, frame_y, tall, build)

func setup(unit: Dictionary, look: Dictionary, assets: RefCounted, start: Vector3) -> void:
	var built := UnitModel.build(unit, look, assets)
	model = built["node"]
	rig = built["rig"]
	radius = float(look["radius"])
	building = look["kind"] == "building" or look.get("building", false)
	add_child(model)
	var color := UnitModel.team_color(unit)
	team = color
	# Schmaler, durchscheinender Teamring dicht am Modell; in der Ferne uebernehmen die Symbole (unit_icons.gd).
	var ring := radius * (0.7 if building else 0.9)
	base = Shapes.instance(Shapes.ring(ring, ring + clampf(ring * 0.055, 0.9, 2.4)),
		Shapes.glow(color.lightened(0.15) * 1.25, 0.55))
	base.position.y = 1.5
	add_child(base)
	if float(look.get("shield", 0.0)) > 0.0:
		_add_shield(float(look["shield"]), color)
	if not building and look["kind"] != "radar":
		_add_dust(color)
	clock = randf() * 10.0
	position = start
	from = start
	to = start
	heading = float(unit.get("dir", 0.0))
	model.rotation.y = heading

func _add_shield(size: float, color: Color) -> void:
	var sphere := SphereMesh.new()
	sphere.radius = size
	sphere.height = size
	sphere.is_hemisphere = true
	sphere.radial_segments = 48
	sphere.rings = 16
	var m := ShaderMaterial.new()
	m.shader = SHIELD_SHADER
	m.set_shader_parameter("tint", color.lerp(Color(0.5, 0.85, 1.0), 0.5))
	shield = Shapes.instance(sphere, m)
	# Flache Kuppel: Reichweite am Boden wie im Spiel, aber weniger Wand im Bild.
	shield.scale = Vector3(1.0, 0.55, 1.0)
	shield.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(shield)

func _add_dust(color: Color) -> void:
	dust = CPUParticles3D.new()
	dust.amount = 14
	dust.lifetime = 1.1
	dust.emitting = false
	dust.local_coords = false
	dust.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	dust.emission_sphere_radius = radius * 0.5
	dust.direction = Vector3.UP
	dust.spread = 70.0
	dust.initial_velocity_min = 4.0
	dust.initial_velocity_max = 12.0
	dust.gravity = Vector3(0, -6, 0)
	dust.scale_amount_min = radius * 0.35
	dust.scale_amount_max = radius * 0.7
	var curve := Curve.new()
	curve.add_point(Vector2(0, 0.4))
	curve.add_point(Vector2(1, 1.4))
	dust.scale_amount_curve = curve
	var ramp := Gradient.new()
	ramp.set_color(0, Color(0.55, 0.36, 0.26, 0.32))
	ramp.set_color(1, Color(0.55, 0.36, 0.26, 0.0))
	dust.color_ramp = ramp
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	var soft := GradientTexture2D.new()
	soft.fill = GradientTexture2D.FILL_RADIAL
	soft.fill_from = Vector2(0.5, 0.5)
	soft.fill_to = Vector2(1.0, 0.5)
	var fall := Gradient.new()
	fall.set_color(0, Color(1, 1, 1, 1))
	fall.set_color(1, Color(1, 1, 1, 0))
	soft.gradient = fall
	m.albedo_texture = soft
	quad.material = m
	dust.mesh = quad
	dust.position.y = 2.0
	add_child(dust)

func move_to(target: Vector3, dir: float, interval := 0.1) -> void:
	span = interval * SPAN_MARGIN
	if settled and target == to and dir == heading:
		return  # same place and heading: nothing to blend
	settled = false
	if position.distance_to(target) > TELEPORT_DISTANCE:
		position = target
	from = position
	to = target
	t = 0.0
	turn_from = model.rotation.y
	heading = dir

# Ort und Drehung laufen in einem Snapshot-Abstand vom gezeigten zum gemeldeten Stand.
# far: 0 nah, 1 Uebersicht (Teamring blendet aus).
func animate(delta: float, far: float) -> void:
	clock += delta
	if settled:
		if build < 0.0:
			rig.idle(clock)
		_fade_ring(far)
		return
	t = minf(1.0, t + delta / span)
	var before := position
	position = from.lerp(to, t)
	var speed := Vector2(position.x - before.x, position.z - before.z).length() / maxf(delta, 0.001)
	still = 0.0 if speed > 5.0 else still + delta
	stride = move_toward(stride, 1.0 if still < 0.2 else 0.0, delta * 5.0)
	phase += delta * rig.cadence * stride
	if not building:
		model.rotation.y = lerp_angle(turn_from, heading, t)
	if build < 0.0:
		rig.animate(stride, phase, clock)
	elif position.y != frame_y:
		_show_build()
	if dust != null:
		dust.emitting = stride > 0.5 and build < 0.0
	_fade_ring(far)
	# Nothing left to blend: arrived, or snapshots repeat the place and heading the unit already shows (then t
	# starts over at every snapshot and never reaches 1).
	var blended := t >= 1.0 or from == to and (building or absf(angle_difference(turn_from, heading)) < 1e-5)
	settled = blended and position == before and stride == 0.0 and still >= 0.2

func _fade_ring(far: float) -> void:
	if far != ring_far:
		ring_far = far
		base.visible = far < 0.95
		base.transparency = far
