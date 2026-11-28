extends Node3D
# A capped pool of small shadowless lights for everything that glows: buildings, shields, nanoframes, muzzle
# flashes and explosions. Callers request a light every frame; the pool serves those that matter most for the
# camera, so the cost has a fixed upper bound however large the battle is.

const Graphics := preload("res://view/graphics.gd")
const FALLOFF := 0.45  # distance exponent; elmo distances are far too large for Godot's default of 1
# defid -> [height, colour, brightness, reach, pulse speed]
const EMITTERS := {
	"factoryshield": [46.0, Color(0.35, 0.75, 1.0), 2.6, 230.0, 0.0],
	"factorycloak": [46.0, Color(0.45, 1.0, 0.75), 2.4, 230.0, 0.0],
	"staticmex": [26.0, Color(0.15, 0.75, 1.0), 2.4, 135.0, 2.2],
	"energysolar": [24.0, Color(1.0, 0.72, 0.28), 1.5, 120.0, 0.7],
	"energywind": [12.0, Color(1.0, 0.7, 0.3), 0.9, 80.0, 0.0],
	"staticradar": [34.0, Color(1.0, 0.22, 0.12), 1.8, 90.0, 3.4],
	"staticcon": [34.0, Color(0.35, 1.0, 0.7), 1.8, 120.0, 1.6],
}
const COMMANDER := [30.0, Color(0.5, 0.75, 1.0), 0.9, 100.0, 0.0]

var cap := 0
var shadows := 0
var wanted := []  # [position, colour, brightness, reach, weight]
var pool: Array[OmniLight3D] = []
var served := 0   # lights lit in the last frame (tests, measurements)

func _init() -> void:
	cap = Graphics.pick(0, 12, 32, 64)
	shadows = Graphics.pick(0, 0, 0, 6)

func request(at: Vector3, color: Color, brightness: float, reach: float, weight := 1.0) -> void:
	if cap > 0 and brightness > 0.02:
		wanted.append([at, color, brightness, reach, weight])

# Lights of the units: constant sources from EMITTERS, shields, and the green of anything under construction.
func units(views: Dictionary, states: Dictionary, clock: float) -> void:
	if cap == 0:
		return
	for id in views:
		var v: Node3D = views[id]
		var u: Dictionary = states.get(id, {})
		var at: Vector3 = v.position
		if v.build >= 0.0:
			request(at + Vector3(0, 26, 0), Color(0.25, 1.0, 0.7), 2.2, 130.0)
			continue
		if v.shield != null:
			var size: float = v.shield.mesh.radius
			# Faint: a strong dome light washes out the ground and the units under the shield.
			request(at + Vector3(0, size * 0.22, 0), v.team, 0.35, size * 0.9, 0.5)
		var defid: String = str(u.get("defid", ""))
		var e = EMITTERS.get(defid)
		if e == null and defid.begins_with("dyn"):
			e = COMMANDER
		if e != null:
			var beat := 1.0 if e[4] == 0.0 else 0.8 + 0.2 * sin(clock * e[4] + float(id))
			request(at + Vector3(0, e[0], 0), e[1], e[2] * beat, e[3], 0.7)

# Assigns the pool to the requests of this frame, most important first, and forgets them.
func apply(focus: Vector3) -> void:
	if wanted.size() > cap:
		for w in wanted:
			w[4] = w[2] * w[3] * w[4] / (200.0 + focus.distance_to(w[0]))
		wanted.sort_custom(func(a, b): return a[4] > b[4])
	served = mini(wanted.size(), cap)
	while pool.size() < served:
		var light := OmniLight3D.new()
		light.omni_attenuation = FALLOFF
		light.light_specular = 0.7
		add_child(light)
		pool.append(light)
	for i in pool.size():
		var light := pool[i]
		light.visible = i < served
		if not light.visible:
			continue
		var w: Array = wanted[i]
		light.position = w[0]
		light.light_color = w[1]
		light.omni_range = w[3]
		light.light_energy = w[2] * pow(w[3] * 0.2, FALLOFF)
		light.shadow_enabled = i < shadows
	wanted.clear()
