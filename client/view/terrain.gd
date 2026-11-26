extends Node3D
# Gelaende (flach, in Mapgroesse), Himmel und Sonne.

var ground: MeshInstance3D
var sun: DirectionalLight3D

func _ready() -> void:
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color(0.16, 0.27, 0.45)
	sky_material.sky_horizon_color = Color(0.62, 0.66, 0.7)
	sky_material.ground_horizon_color = Color(0.32, 0.34, 0.36)
	sky_material.ground_bottom_color = Color(0.06, 0.07, 0.08)
	var sky := Sky.new()
	sky.sky_material = sky_material
	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	environment.ambient_light_energy = 0.75
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var world := WorldEnvironment.new()
	world.environment = environment
	add_child(world)
	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48, 38, 0)
	sun.light_color = Color(1.0, 0.93, 0.82)
	sun.light_energy = 1.35
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	add_child(sun)
	var surface := ShaderMaterial.new()
	surface.shader = preload("res://view/ground.gdshader")
	ground = MeshInstance3D.new()
	ground.mesh = PlaneMesh.new()
	ground.material_override = surface
	add_child(ground)

func set_map(size: Vector2) -> void:
	# Rand um die Karte, damit die Kartengrenze sichtbar bleibt.
	(ground.mesh as PlaneMesh).size = size * 3.0
	ground.position = Vector3(size.x / 2.0, 0, size.y / 2.0)
	(ground.material_override as ShaderMaterial).set_shader_parameter("map_size", size)

func set_view_distance(distance: float) -> void:
	sun.directional_shadow_max_distance = distance * 2.2
