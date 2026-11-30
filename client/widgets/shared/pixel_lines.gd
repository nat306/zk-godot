extends MeshInstance3D
# A line in the world with its width in pixels, as engine line drawing (gl.LineWidth). The mesh changes only with
# the geometry; colour and width are material values and cost nothing to change.

const LIFT := 6.0  # elmos above the ground
const SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled, DEPTH shadows_disabled, fog_disabled;
uniform vec4 tint : source_color = vec4(1.0);
uniform float width = 1.0;
void vertex() {
	vec3 at = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 side = cross(mat3(MODELVIEW_MATRIX) * NORMAL, at);
	if (length(side) > 0.00001) {
		at += normalize(side) * UV.x * width * length(at) / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y);
	}
	POSITION = PROJECTION_MATRIX * vec4(at, 1.0);
}
void fragment() {
	ALBEDO = COLOR.rgb * tint.rgb;
	ALPHA = COLOR.a * tint.a;
}
"""
static var _shaders := {}

var shape: Array = []     # [centre, radius, segments] of the ring shown
var points := PackedVector3Array()
var colour := Color.WHITE
var width := 1.0
var builds := 0           # mesh rebuilds (tests)

func _init(depth_test := false) -> void:
	if not _shaders.has(depth_test):
		var shader := Shader.new()
		shader.code = SHADER.replace("DEPTH ", "" if depth_test else "depth_test_disabled, ")
		_shaders[depth_test] = shader
	var material := ShaderMaterial.new()
	material.shader = _shaders[depth_test]
	material_override = material
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func look(new_colour: Color, new_width: float) -> void:
	colour = new_colour
	width = new_width
	material_override.set_shader_parameter("tint", colour)
	material_override.set_shader_parameter("width", width)

# Ground-following circle; ground: Vector2 -> Vector3 terrain point. The radius counts in whole elmos.
func ring(center: Vector2, radius: float, segments: int, ground: Callable) -> void:
	var wanted := [center, roundf(radius), segments]
	if wanted == shape:
		return
	shape = wanted
	var path := PackedVector3Array()
	for i in segments + 1:
		path.append(ground.call(center + Vector2.from_angle(TAU * (i % segments) / segments) * radius)
			+ Vector3(0, LIFT, 0))
	strip(path)

# Next ring() builds again (new ground).
func forget() -> void:
	shape = []

# path: world points; alphas (optional): opacity per point.
func strip(path: PackedVector3Array, alphas := []) -> void:
	points = path
	builds += 1
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in path.size() - 1:
		var along := (path[i + 1] - path[i]).normalized()
		for corner in [[0, -1], [0, 1], [1, 1], [0, -1], [1, 1], [1, -1]]:
			var at: int = i + corner[0]
			surface.set_color(Color(1, 1, 1, 1.0 if alphas.is_empty() else alphas[at]))
			surface.set_uv(Vector2(corner[1], 0))
			surface.set_normal(along)
			surface.add_vertex(path[at])
	mesh = surface.commit() if path.size() > 1 else null

# ZK GetThicknessFactor of the world circles: full width below limit elmos of camera height, then thinner.
static func thickness_factor(height: float, limit: float) -> float:
	return 1.0 if height < limit else limit / (limit + height) + 0.5

# Height of the camera over the ground below it.
static func camera_height(camera: Camera3D, ground: Callable) -> float:
	if camera == null:
		return 0.0
	var at := camera.global_position
	return at.y - ground.call(Vector2(at.x, at.z)).y
