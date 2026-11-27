shader_type spatial;
render_mode blend_add, unshaded, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
// Camera facing glow with a hot core, optional star rays and a soft edge where it meets geometry.
uniform vec3 tint : source_color = vec3(1.0, 0.7, 0.3);
uniform float intensity = 4.0;
uniform float rays = 0.0;
uniform float turn = 0.0;
uniform float soft = 14.0;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
#include "res://view/fx/depth.gdshaderinc"
void vertex() {
	vec3 scale = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0] * scale.x, INV_VIEW_MATRIX[1] * scale.y,
		INV_VIEW_MATRIX[2] * scale.z, MODEL_MATRIX[3]);
}
void fragment() {
	vec2 q = UV * 2.0 - 1.0;
	float r = length(q);
	float core = exp(-r * r * 22.0);
	float halo = pow(max(1.0 - r, 0.0), 2.4);
	float a = atan(q.y, q.x) + turn;
	float star = (pow(abs(cos(a * 2.0)), 28.0) + 0.6 * pow(abs(cos(a * 3.0 + 1.3)), 40.0)) * pow(max(1.0 - r, 0.0), 1.6);
	float depth = textureLod(depth_tex, SCREEN_UV, 0.0).r;
	float fade = clamp((scene_distance(depth, SCREEN_UV, INV_PROJECTION_MATRIX) + soft * 0.35 + VERTEX.z) / soft, 0.0, 1.0);
	ALBEDO = (tint * (halo * 0.55 + star * rays) + mix(tint, vec3(1.0), 0.6) * core) * intensity;
	ALPHA = fade;
}
