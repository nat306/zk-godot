// Nebel auf der Minimap (docs/design/fog-of-war.md), Material der Kartenschicht; Einheiten und Kamerarahmen
// liegen darueber. Liest das Sichtraster aus api.map.sight_texture(): R Sicht, G Radar, B eigener Stoersender,
// A erkundet. Farben und Staerken wie im Entwurf (auf dem Bildschirm: erkundet etwa 45 %, unbekannt etwa
// 65 % dunkler). zkg_sight_on ist der Hauptschalter des Nebels: aus heisst unveraendert. Die Einstellungen
// fog.helligkeit und fog.erkundet (zkg_fog_gain, zkg_fog_explored) gelten wie auf dem Gelaende.
shader_type canvas_item;

global uniform bool zkg_sight_on;
global uniform float zkg_fog_gain;
global uniform bool zkg_fog_explored;

uniform sampler2D sight : filter_nearest, repeat_disable;
uniform vec2 map_px = vec2(1.0);    // Groesse der Kartenschicht
uniform vec2 covered = vec2(1.0);   // Kartengroesse / vom Raster bedeckte Flaeche

const float LUM_UNKNOWN = 0.35;
const float LUM_EXPLORED = 0.55;
const vec3 TINT_UNKNOWN = vec3(0.904, 0.982, 1.087);  // leicht blaugrau
const vec3 RADAR_TINT = vec3(0.955, 1.06, 0.973);
const vec3 RADAR_GLOW = vec3(0.0, 0.065, 0.028);
const vec3 JAM_TINT = vec3(1.087, 0.944, 0.944);
const vec3 JAM_GLOW = vec3(0.075, 0.006, 0.006);
const vec3 SIGHT_LINE = vec3(0.86, 0.91, 0.93);
const vec3 RADAR_LINE = vec3(0.19, 0.51, 0.93);

varying vec2 at;

void vertex() {
	at = VERTEX;
}

// Quadratischer B-Spline ueber 3 x 3 Zellen: runde Kanten statt Rasterstufen.
vec4 coverage(vec2 uv) {
	ivec2 size = textureSize(sight, 0);
	vec2 cell = uv * vec2(size);
	vec2 base = floor(cell);
	vec2 f = cell - base - 0.5;
	vec2 w[3];
	w[0] = 0.5 * (0.5 - f) * (0.5 - f);
	w[1] = 0.75 - f * f;
	w[2] = 0.5 * (0.5 + f) * (0.5 + f);
	vec4 sum = vec4(0.0);
	for (int y = 0; y < 3; y++) {
		for (int x = 0; x < 3; x++) {
			ivec2 p = clamp(ivec2(base) + ivec2(x - 1, y - 1), ivec2(0), size - 1);
			sum += texelFetch(sight, p, 0) * w[x].x * w[y].y;
		}
	}
	return sum;
}

// Linie dort, wo der gefilterte Wert 0,5 kreuzt; width: halbe Breite in Bildschirmpunkten.
float edge(float value, float width) {
	float distance_px = abs(value - 0.5) / max(fwidth(value), 0.00001);
	return 1.0 - smoothstep(width - 0.5, width + 0.5, distance_px);
}

void fragment() {
	vec4 s = coverage(at / map_px * covered);
	// Linienbreite waechst mit der Skalierung der Oberflaeche, mindestens gut ein Bildschirmpunkt.
	float scale = 1.0 / max(length(dFdx(at)), 0.0001);
	float width = max(0.75, 0.65 * scale);
	float sight_line = edge(s.r, width);
	float radar_line = edge(s.g, width);
	if (zkg_sight_on) {
		float seen = smoothstep(0.2, 0.8, s.r);
		float radar = smoothstep(0.2, 0.8, s.g) * (1.0 - seen);
		float jam = smoothstep(0.2, 0.8, s.b) * mix(1.0, 0.45, seen);
		float explored = zkg_fog_explored ? smoothstep(0.2, 0.8, s.a) : 0.0;
		vec3 open = COLOR.rgb;
		float lum = dot(open, vec3(0.299, 0.587, 0.114));
		float light = min(1.0, mix(LUM_UNKNOWN, LUM_EXPLORED, explored) * zkg_fog_gain);
		vec3 hidden = mix(open, vec3(lum), mix(0.72, 0.6, explored))
				* mix(TINT_UNKNOWN, vec3(1.0), explored) * light;
		vec3 rgb = mix(hidden, open, seen);
		rgb = mix(rgb, rgb * RADAR_TINT + RADAR_GLOW, radar);
		rgb = mix(rgb, rgb * JAM_TINT + JAM_GLOW, jam);
		rgb = mix(rgb, RADAR_LINE, radar_line * mix(0.9, 0.35, seen) * 0.8);
		rgb = mix(rgb, SIGHT_LINE, sight_line * 0.8);
		COLOR.rgb = rgb;
	}
}
