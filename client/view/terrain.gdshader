shader_type spatial;
render_mode cull_back;
// Gelaende aus assets-extern: Farbtextur der Karte, Normalen und Verdeckung aus den Hoehen (Original), dazu
// eigene Details (das Kartenarchiv enthaelt keine Detail-, Splat- oder Glanzkarten): Staub- und Basaltfelder,
// rissige Gesteinsplatten und Kies (ground_detail.gd), Windriffel, Fels an Haengen, Metallvorkommen an den
// Stellen, die die Karte nur als blasse Flecken malt. rim = Felskante um den Kometen (eigenes Netz).
uniform sampler2D color_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D normal_tex : filter_linear, repeat_disable;
uniform sampler2D occlusion_tex : filter_linear, repeat_disable;
uniform bool has_occlusion = false;
uniform vec2 map_size = vec2(6144.0, 4096.0);
uniform vec2 normal_size = vec2(769.0, 513.0);
uniform float detail = 1.0;
uniform bool rim = false;
uniform vec4 spots[128];  // x, z, Radius der Metallflecken
uniform int spot_count = 0;
uniform sampler2D crack_h : filter_linear_mipmap_anisotropic;
uniform sampler2D crack_n : hint_normal, filter_linear_mipmap_anisotropic;
uniform sampler2D pebble_h : filter_linear_mipmap_anisotropic;
uniform sampler2D pebble_n : hint_normal, filter_linear_mipmap_anisotropic;
uniform sampler2D grain_h : filter_linear_mipmap;
uniform float gain = 1.08;
varying vec3 world;
varying vec3 mesh_normal;
#include "res://view/fog.gdshaderinc"
#include "res://view/range_rings.gdshaderinc"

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
// Neigung (Steigung je Elmo) aus einer Normalkarte, deren Kachel "tile" Elmos misst.
vec2 tilt(sampler2D map, vec2 uv) {
	return texture(map, uv).xy * 2.0 - 1.0;
}
// Zellen fuer die Erzbrocken: xy Versatz zum naechsten Kern, z dessen Zufallswert, w Abstand zur Zellgrenze.
vec4 cells(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	float first = 8.0;
	float second = 8.0;
	vec3 best = vec3(0.0);
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 o = vec2(float(x), float(y));
			vec2 h = hash2(i + o);
			vec2 r = o + 0.15 + 0.7 * h - f;
			float d = dot(r, r);
			if (d < first) {
				second = first;
				first = d;
				best = vec3(r, fract(h.x * 7.31 + h.y * 3.17));
			} else if (d < second) {
				second = d;
			}
		}
	}
	return vec4(best, sqrt(second) - sqrt(first));
}
void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	mesh_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}
void fragment() {
	vec2 p = world.xz;
	vec2 uv = clamp(p / map_size, vec2(0.0), vec2(1.0));
	vec2 uv_x = dFdx(uv);
	vec2 uv_y = dFdy(uv);
	float beyond = rim ? smoothstep(0.0, 0.1, UV.x) : 0.0;
	vec3 base = textureGrad(color_tex, uv, uv_x, uv_y).rgb;
	// Metallflecken der Karte mit dem Boden ringsum uebermalen (am Rand gespiegelt, daher ohne Naht).
	float ore = 0.0;      // Deckung des Vorkommens
	float halo = 0.0;     // dunkler Saum
	if (!rim) {
		for (int i = 0; i < spot_count; i++) {
			vec2 d = p - spots[i].xy;
			float reach = max(spots[i].z * 1.6, 34.0);
			if (abs(d.x) < reach && abs(d.y) < reach) {
				float r = length(d);
				if (r < reach) {
					vec2 q = spots[i].xy + d / max(r, 0.01) * (2.0 * reach - r);
					float w = 1.0 - smoothstep(reach * 0.82, reach, r);
					base = mix(base, textureGrad(color_tex, clamp(q / map_size, vec2(0.0), vec2(1.0)), uv_x, uv_y).rgb, w);
					float core = clamp(spots[i].z, 24.0, 40.0);
					float edge = r / core + gnoise(p / 11.0).z * 0.45 + gnoise(p / 4.0 + 9.0).z * 0.2;
					ore = max(ore, 1.0 - smoothstep(0.72, 0.92, edge));
					halo = max(halo, 1.0 - smoothstep(0.8, 1.45, edge));
				}
			}
		}
	}
	vec3 n = normalize(texture(normal_tex, (clamp(p, vec2(0.0), map_size) / 8.0 + 0.5) / normal_size).rgb * 2.0 - 1.0);
	if (rim) {
		n = normalize(mix(n, mesh_normal, beyond));
	}
	float occ = has_occlusion ? texture(occlusion_tex, (clamp(p, vec2(0.0), map_size) / 8.0 + 0.5) / normal_size).r : 1.0;
	occ = mix(occ, 1.0, beyond);
	float px = max(fwidth(p.x), fwidth(p.y));  // Elmos je Bildpunkt
	float steep = clamp(1.0 - n.y, 0.0, 1.0);

	// Grossflaechig: heller Ockerstaub, dunkle Basaltfelder, Helligkeitswechsel; ausgefranste Raender.
	float fray = texture(grain_h, p / 330.0).r - 0.5;
	float macro = gnoise(p / 900.0).z * 0.6 + gnoise(p / 260.0).z * 0.4;
	float dust = smoothstep(0.02, 0.42, gnoise(p / 620.0 + 3.0).z + fray * 0.55);
	float basalt = smoothstep(0.08, 0.40, gnoise(p / 480.0 + 17.0).z + fray * 0.7) * (1.0 - dust);
	float lum = dot(base, vec3(0.299, 0.587, 0.114));
	vec3 col = base * gain * (1.0 + macro * 0.26);
	col = mix(col, vec3(lum) * vec3(1.9, 1.25, 0.8) * gain, dust * 0.55);
	col = mix(col, vec3(lum) * vec3(0.98, 0.82, 0.80) * gain, basalt * 0.8);
	col *= 1.0 + (texture(grain_h, p / 1250.0 + 0.37).r - 0.5) * 0.35 + (texture(grain_h, p / 170.0).r - 0.5) * 0.28;

	// Sanftes Relief: weite Wellen im Staub, dazu zwei weiche Oktaven, die vor der Pixelgroesse ausblenden.
	vec3 dune = gnoise(p / 420.0 + 7.0) * 0.6 + gnoise(p / 170.0 + 2.0) * 0.4;
	vec2 slope = dune.xy / 300.0 * 1.05;
	float shade = 0.0;
	float scale = 40.0;
	float amp = 1.0;
	for (int k = 0; k < 2; k++) {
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
	float rfade = clamp(2.6 / (px * 4.0) - 1.0, 0.0, 1.0) * detail * dust;
	slope += wind * cos(phase) * 0.22 * rfade;

	// Rissige Gesteinsplatten in Feldern (nicht auf Staub), zwei Massstaebe gegen sichtbare Wiederholung.
	float plates = smoothstep(-0.12, 0.22, gnoise(p / 380.0 + 41.0).z + fray * 0.5) * (1.0 - dust) * detail;
	// Verbogene Koordinaten: Risse laufen unregelmaessig statt als Wabenmuster.
	vec2 bent = p + vec2(gnoise(p / 95.0).z, gnoise(p / 95.0 + 5.3).z) * 46.0 + gnoise(p / 27.0 + 1.7).xy * 3.0;
	vec2 c1 = bent / 520.0;
	vec2 c2 = vec2(bent.x * 0.8 - bent.y * 0.6, bent.x * 0.6 + bent.y * 0.8) / 170.0;
	float seam1 = 1.0 - smoothstep(0.02, 0.16, texture(crack_h, c1).r);
	float seam2 = (1.0 - smoothstep(0.02, 0.12, texture(crack_h, c2).r)) * clamp(1.6 - px / 1.4, 0.0, 1.0);
	float broken = smoothstep(-0.25, 0.25, gnoise(p / 70.0 + 23.0).z);  // Risse stellenweise verweht
	col *= 1.0 - plates * (seam1 * 0.28 + seam2 * 0.18 * broken);
	slope -= tilt(crack_n, c1) * 0.55 * plates;
	vec2 t2 = tilt(crack_n, c2) * 0.35 * plates;
	slope -= vec2(t2.x * 0.8 + t2.y * 0.6, -t2.x * 0.6 + t2.y * 0.8);

	// Kies: Kuppen mit eigenem Licht und hellerer Oberseite, in Nestern dichter.
	float gravel = (0.35 + 0.65 * smoothstep(-0.15, 0.3, gnoise(p / 140.0 + 5.0).z + fray)) * detail
		* clamp(2.2 - px / 1.1, 0.0, 1.0);
	vec2 g1 = p / 150.0;
	float stone = smoothstep(0.55, 0.85, texture(pebble_h, g1).r) * smoothstep(0.42, 0.62, texture(grain_h, p / 95.0 + 0.5).r);
	col *= 1.0 + (stone * 0.30 - 0.03) * gravel;
	slope -= tilt(pebble_n, g1) * 0.5 * stone * gravel;
	vec2 g2 = p.yx / 52.0 + 0.31;
	float gfade = clamp(1.4 - px / 0.45, 0.0, 1.0) * gravel;
	col *= 1.0 + (texture(pebble_h, g2).r - 0.6) * 0.28 * gfade;
	slope -= tilt(pebble_n, g2).yx * 0.22 * gfade;

	// Nahbereich: Staubkoernung, kleine Steine mit Licht und Schatten.
	float close = clamp(1.3 - px / 0.5, 0.0, 1.0) * detail;
	if (close > 0.0) {
		float soil = texture(grain_h, p / 34.0 + 0.13).r - 0.5;
		col *= 1.0 + soil * 0.34 * close;
		vec2 g3 = vec2(p.x * 0.6 + p.y * 0.8, p.y * 0.6 - p.x * 0.8) / 23.0;
		float chip = smoothstep(0.7, 0.9, texture(pebble_h, g3).r) * smoothstep(0.5, 0.68, texture(grain_h, p / 41.0).r)
			* smoothstep(0.0, 0.3, gnoise(p / 58.0 + 31.0).z);
		col *= 1.0 + chip * 0.22 * close;
		vec2 t3 = tilt(pebble_n, g3) * 0.8 * chip * close;
		slope -= vec2(t3.x * 0.6 - t3.y * 0.8, t3.x * 0.8 + t3.y * 0.6);
		// Feine Trockenrisse zwischen den Steinen.
		vec2 c3 = vec2(bent.x * 0.28 + bent.y * 0.96, -bent.x * 0.96 + bent.y * 0.28) / 64.0;
		float hair = (1.0 - smoothstep(0.01, 0.09, texture(crack_h, c3).r)) * smoothstep(-0.2, 0.2, gnoise(p / 45.0 + 8.0).z);
		col *= 1.0 - hair * 0.3 * close;
	}

	// Koernung nur als Farbe.
	float grain = speckle(p / 1.1) * 0.12 * clamp(1.1 / (px * 2.0) - 0.5, 0.0, 1.0) * detail
		+ speckle(p / 3.2 + 11.0) * 0.08 * clamp(3.2 / (px * 2.0) - 0.5, 0.0, 1.0) * detail;
	col *= 1.0 + shade * 0.10 + grain;

	// Haenge: graubrauner Fels mit Schichten, helle Kanten.
	float rocky = smoothstep(0.06, 0.30, steep + fray * 0.1);
	float strata = gnoise(vec2(dot(p, vec2(0.7, 0.7)) / 90.0, world.y / 9.0)).z;
	vec3 rock = (vec3(lum) * 1.6 + 0.05) * vec3(1.35, 1.02, 0.86) * gain * (1.0 + 0.7 * strata);
	rock *= 1.0 - (1.0 - smoothstep(0.02, 0.2, texture(crack_h, vec2(p.x + p.y, world.y * 2.2) / 260.0).r)) * 0.28;
	col = mix(col, rock, rocky);

	float rough = mix(0.93, 0.78, rocky);
	float metal = 0.0;
	vec3 glint = vec3(0.0);
	if (halo > 0.0) {
		// Vorkommen: dunkles Muttergestein, darin kantige Erzbrocken, einzelne mit kuehlem Leuchten.
		col *= 1.0 - 0.5 * halo * (1.0 - ore);
		vec4 c = cells(p / 6.0 + gnoise(p / 5.0).xy * 0.12);
		float chunk = smoothstep(0.14, 0.42, c.w) * step(0.48, c.z) * ore;
		float sharp = clamp(2.0 - px / 2.6, 0.0, 1.0);
		float cover = mix(0.2 * ore, chunk, sharp);
		float vein = step(0.84, c.z);
		col = mix(col, vec3(0.032, 0.036, 0.045), ore * 0.93);
		float facet = 0.65 + 0.7 * smoothstep(-0.35, 0.35, dot(c.xy, vec2(0.6, 0.8)));  // Bruchflaechen hell/dunkel
		col = mix(col, mix(vec3(0.09, 0.12, 0.17), vec3(0.24, 0.31, 0.39), c.z) * mix(1.0, facet, sharp), cover);
		slope = mix(slope, c.xy * 1.1 + (vec2(c.z, fract(c.z * 9.0)) - 0.5) * 1.2, chunk * sharp);
		metal = cover * 0.8;
		rough = mix(rough, 0.26, cover);
		glint = vec3(0.02, 0.42, 0.55) * mix(0.07 * ore, chunk * vein * 0.28 + 0.03 * ore, sharp);
	}
	n = normalize(n + vec3(-slope.x, 0.0, -slope.y) * 0.9 * (1.0 - beyond));

	if (rim) {
		// Felskante: Gesteinsbaender, Kluefte und Verschattung nach unten; oben laeuft der Kartenboden aus.
		float along = abs(mesh_normal.x) > abs(mesh_normal.z) ? p.y : p.x;
		float wob = gnoise(vec2(along / 260.0, world.y / 120.0)).z * 40.0;
		float band = gnoise(vec2(along / 700.0, (world.y + wob) / 34.0)).z * 0.7
			+ gnoise(vec2(along / 190.0, (world.y + wob) / 9.0)).z * 0.3;
		vec3 stone_col = mix(vec3(0.16, 0.085, 0.065), vec3(0.46, 0.27, 0.17), smoothstep(-0.35, 0.4, band));
		stone_col = mix(stone_col, vec3(0.24, 0.20, 0.20), smoothstep(0.1, 0.4, gnoise(vec2(along / 420.0, world.y / 55.0) + 31.0).z));
		vec2 face = vec2(along, world.y * 1.6);
		float seam = 1.0 - smoothstep(0.02, 0.18, texture(crack_h, face / 420.0).r);
		stone_col *= (1.0 - seam * 0.5) * (0.8 + 0.4 * texture(grain_h, face / 230.0).r);
		stone_col *= mix(1.0, 0.28, smoothstep(40.0, 820.0, -world.y));
		// Heller Grat direkt unter der Oberkante zeichnet die Kartengrenze.
		stone_col = mix(stone_col * 0.78, vec3(0.38, 0.2, 0.11), (1.0 - smoothstep(0.06, 0.16, UV.x)) * 0.5);
		col = mix(col, stone_col, beyond);
		rough = mix(rough, 0.9, beyond);
		vec2 ct = tilt(crack_n, face / 420.0) * beyond * 0.8;
		vec3 side = normalize(cross(vec3(0.0, 1.0, 0.0), mesh_normal) + vec3(0.0001));
		n = normalize(n - side * ct.x - vec3(0.0, ct.y, 0.0));
	}
	ALBEDO = col * mix(0.65, 1.0, occ);
	AO = occ;
	AO_LIGHT_AFFECT = 0.25;
	ROUGHNESS = rough;
	METALLIC = metal;
	vec3 albedo = ALBEDO;
	vec3 shine = glint + rock * (0.09 * rocky * (1.0 - beyond));  // Haenge im Schatten bleiben lesbar
	float spec = 0.25;
	// Die Felskante uebernimmt den Nebel vom Kartenrand, ohne eigene Linien.
	fog_apply(clamp(p, vec2(0.0), map_size), !rim, albedo, shine, spec);
	if (!rim) {
		rings_apply(p, albedo, shine, spec);  // rim ist je Material fest, kein bildpunktabhaengiger Zweig
	}
	ALBEDO = albedo;
	SPECULAR = spec;
	EMISSION = shine;
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
}
