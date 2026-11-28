shader_type spatial;
render_mode blend_mix, unshaded, depth_draw_never, cull_disabled, shadows_disabled;
// Billboard smoke with noisy density, lighter on top and lit warm from the fire below while young.
uniform float age = 0.0;
uniform float seed = 0.0;
uniform float density = 0.7;
uniform float fire = 1.0;
uniform vec3 tint : source_color = vec3(0.2, 0.16, 0.15);
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
#include "res://view/fx/noise.gdshaderinc"
#include "res://view/fx/depth.gdshaderinc"
void vertex() {
	vec3 scale = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0] * scale.x, INV_VIEW_MATRIX[1] * scale.y,
		INV_VIEW_MATRIX[2] * scale.z, MODEL_MATRIX[3]);
}
void fragment() {
	vec2 q = UV * 2.0 - 1.0;
	float n = fbm3(vec3(q * 2.2 + seed, age * 1.6 + seed));
	float m = fbm3(vec3(q * 4.6 - seed, age * 2.4));
	float r = length(q) + (n - 0.5) * 0.95 + (m - 0.5) * 0.4;
	float a = smoothstep(0.95, 0.25, r) * density * smoothstep(0.0, 0.08, age) * (1.0 - smoothstep(0.45, 1.0, age));
	float depth = textureLod(depth_tex, SCREEN_UV, 0.0).r;
	a *= clamp((scene_distance(depth, SCREEN_UV, INV_PROJECTION_MATRIX) + VERTEX.z) / 22.0 + 0.1, 0.0, 1.0);
	float top = clamp(0.5 - q.y * 0.5 + (m - 0.5) * 0.8, 0.0, 1.0);
	vec3 col = tint * (0.35 + 1.1 * top);
	col += vec3(1.0, 0.32, 0.05) * fire * pow(1.0 - top, 2.0) * (1.0 - smoothstep(0.0, 0.45, age)) * 1.6;
	ALBEDO = col;
	ALPHA = a;
}
