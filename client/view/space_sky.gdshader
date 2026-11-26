shader_type sky;
// Weltraumhimmel: Sterne, Nebel in den Kartenfarben (SMD SkyColor/CloudColor), Sonnenscheibe.
uniform vec3 nebula_a : source_color = vec3(0.45, 0.1, 0.6);
uniform vec3 nebula_b : source_color = vec3(0.85, 0.6, 0.8);
uniform vec3 deep : source_color = vec3(0.012, 0.01, 0.03);
uniform float nebula_strength = 0.95;

float hash3(vec3 p) {
	p = fract(p * vec3(443.897, 441.423, 437.195));
	p += dot(p, p.yzx + 19.19);
	return fract((p.x + p.y) * p.z);
}
float noise3(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash3(i), hash3(i + vec3(1, 0, 0)), f.x), mix(hash3(i + vec3(0, 1, 0)), hash3(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash3(i + vec3(0, 0, 1)), hash3(i + vec3(1, 0, 1)), f.x), mix(hash3(i + vec3(0, 1, 1)), hash3(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}
float fbm(vec3 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 5; i++) {
		v += a * noise3(p);
		p = p * 2.03 + 7.1;
		a *= 0.5;
	}
	return v;
}
float stars(vec3 d, float scale, float density) {
	vec3 p = d * scale;
	vec3 cell = floor(p);
	float h = hash3(cell);
	vec3 centre = cell + 0.5 + (vec3(hash3(cell + 3.1), hash3(cell + 7.7), hash3(cell + 1.3)) - 0.5) * 0.7;
	float dist = length(p - centre);
	return step(1.0 - density, h) * smoothstep(0.09, 0.0, dist) * (0.4 + 0.6 * fract(h * 37.0));
}
void sky() {
	vec3 d = EYEDIR;
	float n = fbm(d * 2.2 + vec3(0.0, 0.0, 3.0));
	float band = exp(-pow((d.y * 0.8 + d.x * 0.35 - 0.15) * 2.4, 2.0));
	float cloud = smoothstep(0.35, 0.85, n) * (0.35 + 0.65 * band);
	vec3 col = deep;
	col += nebula_a * cloud * nebula_strength;
	col += nebula_b * pow(cloud, 3.0) * nebula_strength * 0.8;
	float s = stars(d, 180.0, 0.06) + stars(d, 420.0, 0.05) * 0.6;
	col += vec3(0.9, 0.92, 1.0) * s * (1.0 - cloud * 0.6) * 2.2;
	float sun = dot(d, LIGHT0_DIRECTION);
	col += LIGHT0_COLOR * (smoothstep(0.9993, 0.9997, sun) * 6.0 + pow(max(sun, 0.0), 180.0) * 0.6 + pow(max(sun, 0.0), 12.0) * 0.06);
	COLOR = col;
}
