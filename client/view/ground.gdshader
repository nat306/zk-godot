shader_type spatial;
render_mode cull_back, specular_disabled;
uniform vec2 map_size = vec2(8192.0);
varying vec3 world;
#include "res://view/fog.gdshaderinc"
#include "res://view/range_rings.gdshaderinc"

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}
float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0)), f.x), f.y);
}
float grid(vec2 p, float step_size) {
	vec2 d = abs(fract(p / step_size - 0.5) - 0.5) * step_size / fwidth(p);
	return 1.0 - clamp(min(d.x, d.y), 0.0, 1.0);
}
void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
void fragment() {
	vec2 p = world.xz;
	float wide = noise(p / 900.0) * 0.65 + noise(p / 330.0) * 0.35;
	float fine = noise(p / 70.0) * 0.6 + noise(p / 17.0) * 0.4;
	vec3 color = mix(vec3(0.105, 0.155, 0.085), vec3(0.27, 0.215, 0.13), smoothstep(0.38, 0.68, wide));
	color = mix(color, vec3(0.2, 0.195, 0.18), smoothstep(0.62, 0.8, noise(p / 520.0 + 31.0)));
	color *= (0.82 + 0.36 * fine) * 1.3;
	color = mix(color, vec3(0.55, 0.7, 0.75), grid(p, 256.0) * 0.07);
	vec2 edge = min(p, map_size - p);
	float inside = step(0.0, min(edge.x, edge.y));
	float border = 1.0 - smoothstep(0.0, max(fwidth(p.x) * 2.0, 6.0), abs(min(edge.x, edge.y)));
	color = mix(vec3(0.018, 0.024, 0.032), color, inside);
	vec3 albedo = mix(color, vec3(0.35, 0.75, 0.9), border * 0.6);
	vec3 shine = vec3(0.0);
	float spec = 0.5;
	// Immer rechnen und danach mischen: die Ableitungen der Nebellinien gelten in keinem bildpunktabhaengigen Zweig.
	vec3 fogged = albedo;
	fog_apply(p, true, fogged, shine, spec);
	rings_apply(p, fogged, shine, spec);
	ALBEDO = mix(albedo, fogged, inside);
	shine *= inside;
	EMISSION = shine;
	ROUGHNESS = 1.0;
}
