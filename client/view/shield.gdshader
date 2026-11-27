shader_type spatial;
render_mode blend_add, unshaded, cull_back, depth_draw_never, shadows_disabled, fog_disabled;
// Shield bubble: nearly transparent, fresnel rim, honeycomb at the rim and in slowly moving waves, a glowing
// seam where the dome cuts terrain or units. Team colour; additive only (never darker than what is behind).
uniform vec3 tint : source_color = vec3(0.35, 0.75, 1.0);
uniform float strength = 1.0;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
#include "res://view/fx/depth.gdshaderinc"
varying vec3 local;

vec2 hex_cell(vec2 p) {
	vec2 s = vec2(1.0, 1.7320508);
	vec2 a = mod(p, s) - s * 0.5;
	vec2 b = mod(p - s * 0.5, s) - s * 0.5;
	return dot(a, a) < dot(b, b) ? a : b;
}
void vertex() {
	local = VERTEX;
}
void fragment() {
	vec3 n = normalize(local);
	float facing = abs(dot(NORMAL, VIEW));
	float fres = pow(1.0 - facing, 3.0);
	vec2 uv = vec2(atan(n.x, n.z) * 3.0, n.y * 9.0);
	vec2 h = hex_cell(uv * 4.0);
	float edge = smoothstep(0.40, 0.5, max(abs(h.x) + abs(h.y) * 0.5773, abs(h.y) * 1.1547));
	// Small cells turn into noise in the distance: fade them out.
	float cells = clamp(1.6 - fwidth(uv.y * 4.0) * 3.0, 0.0, 1.0);
	float wave = pow(0.5 + 0.5 * sin(n.y * 10.0 - TIME * 1.4), 8.0);
	float drift = pow(0.5 + 0.5 * sin(n.x * 7.0 + n.z * 5.0 + TIME * 0.7) * sin(n.z * 9.0 - TIME * 0.5), 3.0);
	float foot = smoothstep(0.0, 0.03, n.y);
	// Seam at terrain and units (depth buffer).
	float depth = textureLod(depth_tex, SCREEN_UV, 0.0).r;
	float gap = scene_distance(depth, SCREEN_UV, INV_PROJECTION_MATRIX) + VERTEX.z;
	float seam = pow(1.0 - clamp(gap / 14.0, 0.0, 1.0), 3.0);
	float a = fres * 0.13 + edge * cells * (0.004 + 0.07 * wave + 0.045 * drift) * (0.3 + fres) + wave * 0.003
		+ drift * 0.002 + seam * 0.2;
	a = clamp(a * mix(1.0, foot, 0.7) * strength, 0.0, 0.5);
	ALBEDO = mix(tint, vec3(1.0), seam * 0.2) * 1.25;
	ALPHA = a;
}
