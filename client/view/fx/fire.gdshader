shader_type spatial;
render_mode blend_premul_alpha, unshaded, depth_draw_never, cull_back, shadows_disabled, fog_disabled;
// One fireball puff: a displaced sphere that starts white hot, cools through orange to dark soot and tears apart.
uniform float age = 0.0;      // 0..1
uniform float seed = 0.0;
uniform float intensity = 3.2;
uniform vec3 hot : source_color = vec3(1.0, 0.62, 0.2);
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
varying vec3 local;
#include "res://view/fx/noise.gdshaderinc"
#include "res://view/fx/depth.gdshaderinc"
void vertex() {
	local = VERTEX;
	float bump = fbm3(VERTEX * 2.1 + vec3(seed, -age * 2.0, seed * 0.7));
	VERTEX *= 0.72 + bump * 0.62;
}
void fragment() {
	float n = fbm3(local * 3.4 + vec3(seed * 1.7, -age * 3.0, seed));
	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float heat = clamp(n * 1.9 - 0.45 - age * 1.15 + facing * 0.55, 0.0, 1.0);
	// Soft, ragged outline: the noise eats into the rim, so no polygon edge shows.
	float body = smoothstep(0.04, 0.78, facing - (1.0 - n) * 0.34) * smoothstep(age * 0.85 - 0.18, age * 0.85 + 0.12, n);
	body *= 1.0 - smoothstep(0.65, 1.0, age);
	float depth = textureLod(depth_tex, SCREEN_UV, 0.0).r;
	body *= clamp((scene_distance(depth, SCREEN_UV, INV_PROJECTION_MATRIX) + VERTEX.z) / 22.0, 0.0, 1.0);
	vec3 ember = vec3(0.85, 0.16, 0.015);
	vec3 glow = mix(ember * smoothstep(0.02, 0.4, heat), hot, smoothstep(0.35, 0.75, heat));
	glow = mix(glow, vec3(1.0, 0.88, 0.6), smoothstep(0.82, 1.0, heat));
	vec3 soot = vec3(0.025, 0.018, 0.016);
	float alpha = body * mix(0.9, 0.75, heat);
	ALBEDO = (soot * (1.0 - heat) + glow * intensity * heat * heat * 1.3) * body;
	ALPHA = alpha;
}
