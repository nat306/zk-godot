shader_type spatial;
render_mode blend_add, unshaded, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
// Flat shock wave: bright front, fading tail towards the centre.
uniform vec3 tint : source_color = vec3(1.0, 0.6, 0.3);
uniform float intensity = 1.1;
uniform float fade = 1.0;
#include "res://view/fx/noise.gdshaderinc"
void fragment() {
	vec2 q = UV * 2.0 - 1.0;
	float r = length(q);
	float front = smoothstep(0.7, 0.94, r) * (1.0 - smoothstep(0.93, 1.0, r));
	float streak = 0.55 + 0.9 * noise3(vec3(normalize(q + 0.0001) * 11.0, r * 3.0));
	ALBEDO = tint * intensity * pow(front, 2.0) * streak * fade;
}
