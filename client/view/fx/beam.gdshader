shader_type spatial;
render_mode blend_add, unshaded, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled, skip_vertex_transform;
// Streak along the model's z axis (length = its scale), turned towards the camera: weapon beams, tracers,
// sparks and (with "flow") nano streams.
uniform vec3 tint : source_color = vec3(0.4, 0.8, 1.0);
uniform float intensity = 5.0;
uniform float width = 4.0;
uniform float flow = 0.0;     // > 0: dashes running to the end
uniform float clock = 0.0;
uniform float taper = 0.0;    // 1: thin at the start (tracer, spark)
varying float len;
void vertex() {
	vec3 start = MODEL_MATRIX[3].xyz;
	vec3 axis = MODEL_MATRIX[2].xyz;
	len = length(axis);
	vec3 at = start + axis * UV.y;
	vec3 side = normalize(cross(axis, INV_VIEW_MATRIX[3].xyz - at) + vec3(0.00001));
	float w = width * mix(1.0, 0.15 + 0.85 * UV.y, taper);
	at += side * (UV.x - 0.5) * w;
	VERTEX = (VIEW_MATRIX * vec4(at, 1.0)).xyz;
	NORMAL = vec3(0.0, 0.0, 1.0);
}
float hash1(float x) {
	return fract(sin(x * 91.3458) * 47453.5453);
}
void fragment() {
	float x = abs(UV.x - 0.5) * 2.0;
	float core = exp(-x * x * 30.0);
	float halo = pow(max(1.0 - x, 0.0), 2.2);
	float ends = smoothstep(0.0, 0.04, UV.y) * smoothstep(0.0, 0.04, 1.0 - UV.y);
	float s = UV.y * len;
	float cell = floor(s / 9.0 - clock * 14.0);
	float flicker = 0.85 + 0.3 * mix(hash1(cell), hash1(cell + 1.0), fract(s / 9.0 - clock * 14.0));
	if (flow > 0.0) {
		float dash = smoothstep(0.55, 1.0, sin(s * 0.42 - clock * 26.0) * 0.5 + 0.5);
		float swirl = exp(-pow((UV.x - 0.5) * 2.0 - 0.55 * sin(s * 0.16 - clock * 9.0), 2.0) * 26.0);
		float spray = step(0.93, hash1(cell * 3.1 + floor(UV.x * 9.0))) * halo;
		ALBEDO = tint * (halo * 0.22 + core * 0.35 + swirl * dash * 1.3 + spray) * intensity * ends;
	} else {
		ALBEDO = (tint * halo * 0.6 + mix(tint, vec3(1.0), 0.5) * core * 1.2) * intensity * flicker * ends;
	}
}
