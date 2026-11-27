// Fog of War auf Gelaende und Deko nach den globalen Parametern zkg_sight* (state/sight.gd) und zkg_fog*
// (view/fog_control.gd). Der Nebel dimmt nur: In Sicht und ohne Sichtdaten (zkg_sight_on false) bleibt das Bild
// gleich, abgesehen von den Kanten und dem roten Schein des eigenen Stoersenders. Eingebunden in
// terrain.gdshader, rock.gdshader und ground.gdshader.
global uniform sampler2D zkg_sight : filter_linear, repeat_disable;
global uniform sampler2D zkg_sight_prev : filter_linear, repeat_disable;
global uniform float zkg_sight_blend;
global uniform float zkg_sight_cell;
global uniform bool zkg_sight_on;
global uniform float zkg_fog_gain;     // Helligkeit des Nebels, 1: wie gezeichnet
global uniform bool zkg_fog_explored;  // "erkundet" heller zeigen als unbekannt

// Linearer Rest des Lichts. Die Tonwertkurve (AgX) drueckt dunkle Werte stark: Am Bildschirm ergibt das etwa
// 45 % (erkundet) bzw. 65 % (unbekannt) weniger Helligkeit, gemessen an der Uebersicht.
const float FOG_EXPLORED = 0.65;
const float FOG_UNKNOWN = 0.53;

// Quadratische B-Spline ueber 3 x 3 Zellen (jetzt und vorher gemischt): runde Konturen und stetige Ableitung,
// unabhaengig von der Rechengenauigkeit der Texturfilter, damit die Kanten auch ganz nah geschlossen bleiben.
vec4 fog_cells(vec2 map_pos) {
	ivec2 last = textureSize(zkg_sight, 0) - 1;
	vec2 at = map_pos / zkg_sight_cell - 0.5;
	vec2 mid = floor(at + 0.5);
	vec2 f = at - mid;
	vec2 w[3] = { 0.5 * (0.5 - f) * (0.5 - f), 0.75 - f * f, 0.5 * (0.5 + f) * (0.5 + f) };
	vec4 sum = vec4(0.0);
	for (int y = 0; y < 3; y++) {
		for (int x = 0; x < 3; x++) {
			ivec2 c = clamp(ivec2(mid) + ivec2(x - 1, y - 1), ivec2(0), last);
			vec4 v = texelFetch(zkg_sight, c, 0);
			if (zkg_sight_blend < 1.0) {
				v = mix(texelFetch(zkg_sight_prev, c, 0), v, zkg_sight_blend);
			}
			sum += v * (w[x].x * w[y].y);
		}
	}
	return sum;
}

// Deckung einer duennen Linie (rund 2 Bildpunkte) bei s = 0.5.
float fog_line(float s) {
	return 1.0 - smoothstep(0.5, 1.5, abs(s - 0.5) / max(fwidth(s), 0.00001));
}

// map_pos: x, z in Elmos. edges: Sicht- und Radarkante zeichnen.
void fog_apply(vec2 map_pos, bool edges, inout vec3 albedo, inout vec3 emission, inout float specular) {
	if (!zkg_sight_on) {
		return;
	}
	vec4 s = fog_cells(map_pos);  // r Sicht, g Radar, b eigener Stoersender, a erkundet
	float seen = smoothstep(0.2, 0.8, s.r);
	float explored = zkg_fog_explored ? smoothstep(0.2, 0.8, s.a) : 0.0;
	float radar = smoothstep(0.2, 0.8, s.g) * (1.0 - seen);
	float jam = smoothstep(0.2, 0.8, s.b);

	// Ausser Sicht: dunkler und entsaettigt, unbekannt zusaetzlich blaugrau.
	float lum = dot(albedo, vec3(0.299, 0.587, 0.114));
	vec3 hidden = mix(albedo, vec3(lum), mix(0.72, 0.6, explored)) * mix(vec3(0.8, 0.96, 1.2), vec3(1.0), explored);
	float light = min(1.0, mix(FOG_UNKNOWN, FOG_EXPLORED, explored) * zkg_fog_gain);
	albedo = mix(hidden * light, albedo, seen);
	float keep = mix(light, 1.0, seen);
	emission *= keep;
	specular *= keep;

	// Radar ohne Sicht schwach gruen, eigener Stoersender schwach rot (in Sicht noch schwaecher).
	albedo *= mix(vec3(1.0), vec3(0.9, 1.14, 0.94), radar);
	emission += vec3(0.0, 0.008, 0.003) * radar;
	float red = jam * mix(1.0, 0.45, seen);
	albedo *= mix(vec3(1.0), vec3(1.2, 0.88, 0.88), red);
	emission += vec3(0.016, 0.001, 0.001) * red;

	if (edges) {
		float far_line = fog_line(s.g) * mix(0.9, 0.35, seen);
		emission = mix(emission, vec3(0.03, 0.22, 0.85), far_line * 0.8);
		albedo *= 1.0 - far_line * 0.6;
		float near_line = fog_line(s.r);
		emission = mix(emission, vec3(0.72, 0.82, 0.86), near_line * 0.8);
		albedo *= 1.0 - near_line * 0.6;
	}
}
