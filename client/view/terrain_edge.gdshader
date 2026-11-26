shader_type spatial;
render_mode cull_disabled;
// Bruchkante des Kometen: Gestein mit Schichten, gluehende Risse unter der Oberkante, nach unten ins Dunkel.
uniform vec3 rock : source_color = vec3(0.32, 0.17, 0.12);
uniform vec3 ember : source_color = vec3(1.0, 0.36, 0.12);
uniform float depth = 900.0;
varying vec3 world;
varying float top;

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}
float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0)), f.x), f.y);
}
void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	top = UV.y;
}
void fragment() {
	float along = world.x + world.z;
	float strata = noise(vec2(along / 40.0, world.y / 9.0)) * 0.6 + noise(vec2(along / 150.0, world.y / 31.0)) * 0.4;
	float fall = clamp(-world.y / depth, 0.0, 1.0);
	vec3 col = rock * (0.55 + 0.6 * strata) * (1.0 - fall * 0.85);
	ALBEDO = col;
	ROUGHNESS = 0.95;
	float crack = smoothstep(0.62, 0.7, noise(vec2(along / 18.0, world.y / 7.0))) * smoothstep(0.75, 0.0, fall);
	EMISSION = ember * (crack * 2.2 + exp(-fall * 9.0) * 0.12);
}
