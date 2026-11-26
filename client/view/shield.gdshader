shader_type spatial;
render_mode blend_add, unshaded, cull_back, depth_draw_never, shadows_disabled, fog_disabled;
// Schildblase, zurueckhaltend: fast durchsichtig, Fresnelsaum, Waben nur am Rand und in einer
// langsam wandernden Welle, weicher Fuss am Boden. Farbe nach Team, hellt nur auf (nie dunkler als dahinter).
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
	float facing = abs(dot(NORMAL, VIEW));
	float fres = pow(1.0 - facing, 3.0);
	vec2 uv = vec2(atan(n.x, n.z) * 3.0, n.y * 9.0);
	vec2 h = hex_cell(uv * 4.0);
	float edge = smoothstep(0.42, 0.5, max(abs(h.x) + abs(h.y) * 0.5773, abs(h.y) * 1.1547));
	// Kleine Waben werden in der Ferne zu Rauschen: dann ausblenden.
	float cells = clamp(1.6 - fwidth(uv.y * 4.0) * 3.0, 0.0, 1.0);
	float wave = pow(0.5 + 0.5 * sin(n.y * 10.0 - TIME * 1.4), 8.0);
	float foot = smoothstep(0.0, 0.05, n.y);
	// Saum am Boden, wo die Kuppel aufsetzt.
	float rim_ground = (1.0 - smoothstep(0.0, 0.035, n.y)) * foot;
	float a = fres * 0.16 + edge * cells * (0.004 + 0.06 * wave) * (0.25 + fres) + wave * 0.006 + rim_ground * 0.05;
	a = clamp(a * foot * strength, 0.0, 0.35);
	ALBEDO = mix(tint, vec3(1.0), 0.25) * 1.4;
	ALPHA = a;
}
