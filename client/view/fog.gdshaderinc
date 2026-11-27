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

// Quadratische B-Spline ueber 3 x 3 Zellen (jetzt und vorher gemischt): runde Konturen und stetige Ableitung.
// 4 lineare Abfragen statt 9 einzelner (beim Ueberblenden 8): je Achse fasst eine Abfrage zwei Nachbarzellen
// zusammen, die mittlere Zelle ist im Verhaeltnis a : 1 - a aufgeteilt. Mit a = 0.5 - f liegt an der Zellgrenze das
// ganze Gewicht auf einer Abfrage an derselben Stelle, so bleibt das Bild dort auch bei grob gerundeten
// Filtergewichten stetig.
vec4 fog_cells(vec2 map_pos) {
	vec2 at = map_pos / zkg_sight_cell - 0.5;
	vec2 mid = floor(at + 0.5);
	vec2 f = at - mid;
	vec2 a = 0.5 - f;
	vec2 w1 = 0.75 - f * f;
	vec2 w2 = 0.5 * (0.5 + f) * (0.5 + f);
	vec2 g0 = 0.5 * a * a + a * w1;
	vec2 g1 = w2 + (1.0 - a) * w1;
	vec2 texel = 1.0 / vec2(textureSize(zkg_sight, 0));
	vec2 p0 = (mid - 0.5 + a * w1 / max(g0, vec2(0.00001))) * texel;
	vec2 p1 = (mid + 0.5 + w2 / max(g1, vec2(0.00001))) * texel;
	vec4 weight = vec4(g0.x * g0.y, g1.x * g0.y, g0.x * g1.y, g1.x * g1.y);
	vec4 sum = mat4(
		textureLod(zkg_sight, p0, 0.0), textureLod(zkg_sight, vec2(p1.x, p0.y), 0.0),
		textureLod(zkg_sight, vec2(p0.x, p1.y), 0.0), textureLod(zkg_sight, p1, 0.0)) * weight;
	if (zkg_sight_blend < 1.0) {
		vec4 before = mat4(
			textureLod(zkg_sight_prev, p0, 0.0), textureLod(zkg_sight_prev, vec2(p1.x, p0.y), 0.0),
			textureLod(zkg_sight_prev, vec2(p0.x, p1.y), 0.0), textureLod(zkg_sight_prev, p1, 0.0)) * weight;
		sum = mix(before, sum, zkg_sight_blend);
	}
	return sum;
}

// Deckung der duennen Linien (rund 2 Bildpunkte) bei 0.5, r Sicht, g Radar: dieselbe B-Spline einzeln aus den
// Zellen, mit gerechneter Ableitung. Nur nahe an einer Linie noetig; die gefilterten Werte aus fog_cells taugen dafuer
// nicht, ganz nah werden ihre gerundeten Filtergewichte zu Stufen und die Linie reisst. Flache Bereiche (Ableitung 0)
// haben keine Linie, sonst leuchtete beim Ueberblenden eine ganze Flaeche auf, die gerade genau bei 0.5 steht.
// step_x, step_y: ein Bildpunkt weiter, in Zellen.
vec2 fog_lines(vec2 map_pos, vec2 step_x, vec2 step_y) {
	ivec2 last = textureSize(zkg_sight, 0) - 1;
	vec2 at = map_pos / zkg_sight_cell - 0.5;
	vec2 mid = floor(at + 0.5);
	vec2 f = at - mid;
	vec2 w[3] = { 0.5 * (0.5 - f) * (0.5 - f), 0.75 - f * f, 0.5 * (0.5 + f) * (0.5 + f) };
	vec2 d[3] = { f - 0.5, -2.0 * f, f + 0.5 };
	vec2 sum = vec2(0.0);
	vec2 slope_x = vec2(0.0);
	vec2 slope_y = vec2(0.0);
	for (int y = 0; y < 3; y++) {
		for (int x = 0; x < 3; x++) {
			ivec2 c = clamp(ivec2(mid) + ivec2(x - 1, y - 1), ivec2(0), last);
			vec2 v = texelFetch(zkg_sight, c, 0).rg;
			if (zkg_sight_blend < 1.0) {
				v = mix(texelFetch(zkg_sight_prev, c, 0).rg, v, zkg_sight_blend);
			}
			sum += v * (w[x].x * w[y].y);
			slope_x += v * (d[x].x * w[y].y);
			slope_y += v * (w[x].x * d[y].y);
		}
	}
	vec2 width = abs(slope_x * step_x.x + slope_y * step_x.y) + abs(slope_x * step_y.x + slope_y * step_y.y);
	vec2 off = abs(sum - 0.5) / max(width, vec2(0.000001));
	return (1.0 - smoothstep(vec2(0.5), vec2(1.5), off)) * step(vec2(0.000001), width);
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
		vec2 step_x = dFdx(map_pos) / zkg_sight_cell;
		vec2 step_y = dFdy(map_pos) / zkg_sight_cell;
		// Je Achse ist die Ableitung hoechstens 1 je Zelle: weiter weg von 0.5 ist die Deckung 0. Hoechstens 0.49,
		// damit ganz weit weg nicht auch die flachen Bereiche (0 oder 1) genau gerechnet werden.
		vec2 reach = abs(step_x) + abs(step_y);
		vec2 line = vec2(0.0);
		if (any(lessThan(abs(s.rg - 0.5), vec2(min(0.49, 0.02 + 1.5 * (reach.x + reach.y)))))) {
			line = fog_lines(map_pos, step_x, step_y);
		}
		float far_line = line.g * mix(0.9, 0.35, seen);
		emission = mix(emission, vec3(0.03, 0.22, 0.85), far_line * 0.8);
		albedo *= 1.0 - far_line * 0.6;
		float near_line = line.r;
		emission = mix(emission, vec3(0.72, 0.82, 0.86), near_line * 0.8);
		albedo *= 1.0 - near_line * 0.6;
	}
}
