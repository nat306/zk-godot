shader_type spatial;
render_mode cull_back;
// Gelaende aus assets-extern: Farbtextur der Karte, Normalen und Verdeckung aus den Hoehen (Original), dazu
// eigene prozedurale Details (das Kartenarchiv enthaelt keine Detail-, Splat- oder Glanzkarten):
// grossflaechige Farbvariation, feiner Staub und Windriffel als sanftes Relief, Koernung nur in der Farbe.
// Ausserhalb der Karte (Rand des Kometen, eigenes Netz) gelten die Normalen des Netzes und Gestein.
uniform sampler2D color_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D normal_tex : filter_linear, repeat_disable;
uniform sampler2D occlusion_tex : filter_linear, repeat_disable;
uniform bool has_occlusion = false;
uniform vec2 map_size = vec2(6144.0, 4096.0);
uniform vec2 normal_size = vec2(769.0, 513.0);
uniform float detail = 1.0;
uniform vec3 rim_rock : source_color = vec3(0.28, 0.15, 0.11);
varying vec3 world;
varying vec3 mesh_normal;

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
// Koerner: verstreute kleine Flecken je Zelle (Helligkeit -1..1, 0 zwischen den Koernern), nur Farbe.
float speckle(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	float v = 0.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 o = vec2(float(x), float(y));
			vec2 h = hash2(i + o);
			vec2 r = o + h - f;
			float size = 0.06 + 0.22 * h.y * h.y * h.y;
			r *= vec2(1.0 + 0.6 * (h.y - 0.5), 1.0 - 0.6 * (h.y - 0.5));  // laenglich, nicht rund
			v += (h.x * 2.0 - 1.0) * (1.0 - smoothstep(size * 0.3, size, length(r)));
		}
	}
	return v;
}
void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	mesh_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}
void fragment() {
	vec2 p = world.xz;
	vec2 uv = clamp(p / map_size, vec2(0.0), vec2(1.0));
	float outside = max(max(-p.x, p.x - map_size.x), max(-p.y, p.y - map_size.y));
	float beyond = smoothstep(0.0, 24.0, outside);
	// Ausserhalb der Karte waere der Randpixel zu Streifen gezogen: dort stark gefiltert (hohe Mipstufe).
	vec3 base = mix(texture(color_tex, uv).rgb, textureLod(color_tex, uv, 7.0).rgb, smoothstep(0.0, 40.0, outside));
	vec3 n = normalize(texture(normal_tex, (clamp(p, vec2(0.0), map_size) / 8.0 + 0.5) / normal_size).rgb * 2.0 - 1.0);
	n = normalize(mix(n, mesh_normal, beyond));
	float occ = has_occlusion ? texture(occlusion_tex, (clamp(p, vec2(0.0), map_size) / 8.0 + 0.5) / normal_size).r : 1.0;
	occ = mix(occ, 0.85, smoothstep(0.0, 300.0, outside));
	float px = max(fwidth(p.x), fwidth(p.y));  // Elmos je Bildpunkt
	// Grossflaechig: helle und dunkle Felder, leichte Farbverschiebung.
	float macro = gnoise(p / 900.0).z * 0.6 + gnoise(p / 260.0).z * 0.4;
	base *= 1.0 + macro * 0.22;
	base = mix(base, base * vec3(0.86, 0.78, 0.82), smoothstep(0.1, 0.5, gnoise(p / 520.0 + 17.0).z));
	// Sanftes Relief: zwei weiche Oktaven und Windriffel; jede blendet aus, bevor sie kleiner als 4 Bildpunkte wird.
	// Weite Wellen im Staub: Lichtwechsel auch in der Ferne (sanft, grosse Massstaebe).
	vec3 dune = gnoise(p / 420.0 + 7.0) * 0.6 + gnoise(p / 170.0 + 2.0) * 0.4;
	vec2 slope = dune.xy / 300.0 * 1.6;
	float shade = 0.0;
	float scale = 40.0;
	float amp = 1.0;
	for (int k = 0; k < 3; k++) {
		float fade = clamp(scale / (px * 4.0) - 1.0, 0.0, 1.0) * detail;
		vec3 g = gnoise(p / scale + float(k) * 13.7);
		slope += g.xy / scale * amp * fade;
		shade += g.z * amp * fade;
		scale *= 0.45;
		amp *= 0.5;
	}
	vec2 wind = normalize(vec2(0.8, 0.6));
	float warp = gnoise(p / 30.0).z * 3.0;
	float phase = dot(p, wind) / 2.6 + warp;
	float rfade = clamp(2.6 / (px * 4.0) - 1.0, 0.0, 1.0) * detail * smoothstep(-0.2, 0.4, gnoise(p / 70.0 + 5.0).z);
	slope += wind * cos(phase) * 0.12 * rfade;
	n = normalize(n + vec3(-slope.x, 0.0, -slope.y) * 0.9 * (1.0 - beyond));
	// Koernung nur als Farbe (kein Licht-Relief, daher keine "Orangenhaut").
	float grain = gnoise(p / 1.3).z * 0.08 * clamp(1.3 / (px * 2.5) - 0.5, 0.0, 1.0) * detail
		+ gnoise(p / 4.0 + 3.1).z * 0.07 * clamp(4.0 / (px * 3.0) - 0.5, 0.0, 1.0) * detail
		+ speckle(p / 1.1) * 0.14 * clamp(1.1 / (px * 2.0) - 0.5, 0.0, 1.0) * detail
		+ speckle(p / 3.2 + 11.0) * 0.07 * clamp(3.2 / (px * 2.0) - 0.5, 0.0, 1.0) * detail;
	float steep = 1.0 - n.y;
	vec3 rock = base * vec3(0.62, 0.5, 0.48);
	vec3 col = mix(base, rock, smoothstep(0.12, 0.45, steep));
	// Ausserhalb der Karte: dunkleres, kaelteres Gestein mit Schichten.
	float strata = gnoise(vec2(dot(p, vec2(0.7, 0.7)) / 60.0, world.y / 18.0)).z;
	// Oben bleibt der Boden der Karte (gefiltert), an steilen Flanken Gestein mit Schichten; nach aussen dunkler.
	vec3 outer = mix(col, rim_rock * (0.75 + 0.45 * strata), smoothstep(0.2, 0.55, steep) * smoothstep(0.0, 250.0, outside));
	outer *= 1.0 - 0.4 * smoothstep(100.0, 1600.0, outside);
	col = mix(col, outer, beyond);
	col *= 1.0 + shade * 0.10 + grain;
	ALBEDO = col * mix(0.45, 1.0, occ);
	AO = occ;
	AO_LIGHT_AFFECT = 0.25;
	ROUGHNESS = mix(0.95, 0.78, smoothstep(0.1, 0.45, steep));
	SPECULAR = 0.25;
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
}
