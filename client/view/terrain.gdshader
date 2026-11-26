shader_type spatial;
render_mode cull_back;
// Gelaende aus assets-extern: Farbtextur der Karte und Normalen aus den Hoehen (Original), dazu eigene
// prozedurale Details (das Kartenarchiv enthaelt keine Detail-, Splat- oder Glanzkarten):
// Grossflaechige Farbvariation, Geroell und Koernung mit Relief, gefiltert nach Pixelgroesse gegen Flimmern.
uniform sampler2D color_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D normal_tex : filter_linear, repeat_disable;
uniform vec2 map_size = vec2(6144.0, 4096.0);
uniform vec2 normal_size = vec2(769.0, 513.0);
uniform float detail = 1.0;
varying vec3 world;

vec2 hash2(vec2 p) {
	p = vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)));
	return fract(sin(p) * 43758.5453);
}
// Gradientenrauschen mit Ableitung (xy) und Wert (z).
vec3 gnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
	vec2 du = 30.0 * f * f * (f * (f - 2.0) + 1.0);
	vec2 ga = hash2(i) * 2.0 - 1.0;
	vec2 gb = hash2(i + vec2(1, 0)) * 2.0 - 1.0;
	vec2 gc = hash2(i + vec2(0, 1)) * 2.0 - 1.0;
	vec2 gd = hash2(i + vec2(1, 1)) * 2.0 - 1.0;
	float va = dot(ga, f);
	float vb = dot(gb, f - vec2(1, 0));
	float vc = dot(gc, f - vec2(0, 1));
	float vd = dot(gd, f - vec2(1, 1));
	float v = va + u.x * (vb - va) + u.y * (vc - va) + u.x * u.y * (va - vb - vc + vd);
	vec2 g = ga + u.x * (gb - ga) + u.y * (gc - ga) + u.x * u.y * (ga - gb - gc + gd)
		+ du * (u.yx * (va - vb - vc + vd) + vec2(vb, vc) - va);
	return vec3(g, v);
}
// Steinchen: Zellrauschen, liefert Hoehe 0..1 (Kuppe in Zellmitte).
float pebbles(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	float best = 1.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 o = vec2(float(x), float(y));
			vec2 r = o + hash2(i + o) * 0.8 + 0.1 - f;
			best = min(best, dot(r, r));
		}
	}
	return 1.0 - smoothstep(0.0, 0.55, sqrt(best));
}
void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
void fragment() {
	vec2 p = world.xz;
	vec3 base = texture(color_tex, p / map_size).rgb;
	vec3 n = normalize(texture(normal_tex, (p / 8.0 + 0.5) / normal_size).rgb * 2.0 - 1.0);
	float px = max(fwidth(p.x), fwidth(p.y));  // Elmos je Bildpunkt
	// Grossflaechig: helle und dunkle Felder, leichte Farbverschiebung.
	float macro = gnoise(p / 900.0).z * 0.6 + gnoise(p / 260.0).z * 0.4;
	base *= 1.0 + macro * 0.28;
	base = mix(base, base * vec3(0.86, 0.78, 0.82), smoothstep(0.1, 0.5, gnoise(p / 520.0 + 17.0).z));
	// Detailoktaven mit Relief; jede blendet aus, sobald sie kleiner als etwa 3 Bildpunkte wird.
	vec2 slope_sum = vec2(0.0);
	float shade = 0.0;
	float scale = 48.0;
	float amp = 1.0;
	for (int k = 0; k < 5; k++) {
		float fade = clamp(scale / (px * 3.0) - 1.0, 0.0, 1.0) * detail;
		vec3 g = gnoise(p / scale + float(k) * 13.7);
		slope_sum += g.xy / scale * amp * fade;
		shade += g.z * amp * fade;
		scale *= 0.42;
		amp *= 0.62;
	}
	float pfade = clamp(0.9 / (px * 3.0) - 1.0, 0.0, 1.0) * detail;
	float stone = pebbles(p / 1.1 + gnoise(p / 3.0).xy * 0.35);
	float e = 0.08;
	vec2 sgrad = vec2(pebbles((p + vec2(e, 0)) / 1.1 + gnoise(p / 3.0).xy * 0.35) - stone, pebbles((p + vec2(0, e)) / 1.1 + gnoise(p / 3.0).xy * 0.35) - stone) / e;
	slope_sum += sgrad * 0.05 * pfade;
	float relief = 2.4;
	n = normalize(n + vec3(-slope_sum.x, 0.0, -slope_sum.y) * relief);
	float steep = 1.0 - n.y;
	vec3 rock = base * vec3(0.62, 0.5, 0.48);
	vec3 col = mix(base, rock, smoothstep(0.1, 0.4, steep));
	col *= 1.0 + shade * 0.16 + (stone - 0.4) * 0.12 * pfade;
	ALBEDO = col;
	ROUGHNESS = mix(0.94, 0.72, smoothstep(0.1, 0.45, steep)) - stone * 0.08 * pfade;
	SPECULAR = 0.3;
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
}
