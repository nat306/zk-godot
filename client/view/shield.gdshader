shader_type spatial;
render_mode blend_add, unshaded, cull_back, depth_draw_never, shadows_disabled;
// Schildblase: Fresnelrand, Wabenmuster, wandernde Welle; Farbe nach Team.
uniform vec3 tint : source_color = vec3(0.35, 0.75, 1.0);
uniform float strength = 1.0;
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
	float fres = pow(1.0 - abs(dot(NORMAL, VIEW)), 2.5);
	vec2 uv = vec2(atan(n.x, n.z) * 3.0, n.y * 9.0);
	vec2 h = hex_cell(uv * 4.0);
	float edge = smoothstep(0.38, 0.5, max(abs(h.x) * 1.0 + abs(h.y) * 0.5773, abs(h.y) * 1.1547));
	float wave = 0.5 + 0.5 * sin(n.y * 14.0 - TIME * 2.2);
	float ground = smoothstep(0.0, 0.12, n.y + 0.02);
	float a = (fres * 0.5 + edge * (0.05 + 0.12 * wave) * (0.3 + fres) + 0.012) * ground * strength;
	ALBEDO = tint * a;
}
