// Reichweitenringe (view/range_rings.gd) auf dem Gelaende, analytisch ohne eigene Geometrie: je Art die Aussenkontur
// der Vereinigung aller Kreise als feine Linie mit dunklem Saum und weichem Schein nach innen. Sicht weiss, Radar
// gruen, Stoersender rot und gestrichelt (auch ohne Farbsehen unterscheidbar); die Vorschau am Bauplatz ist eine
// eigene, kraeftigere Kontur. Eingebunden in terrain.gdshader und ground.gdshader.
const int RING_MAX = 32;  // wie range_rings.gd
const float RING_DASH = 72.0;  // Elmos je Strich samt Luecke
const float RING_GLOW = 22.0;  // Breite des Scheins in Bildpunkten

uniform int ring_count = 0;
uniform vec4 ring_data[32];  // x, z, Radius, Art (0 Sicht, 1 Radar, 2 Stoersender; + 3 Vorschau)
uniform vec4 ring_box;       // kleinstes x, z und groesstes x, z aller Kreise

// map_pos: x, z in Elmos. In keinem bildpunktabhaengigen Zweig aufrufen (Ableitungen).
void rings_apply(vec2 map_pos, inout vec3 albedo, inout vec3 emission, inout float specular) {
	if (ring_count <= 0) {
		return;
	}
	vec2 dx = dFdx(map_pos);  // ein Bildpunkt weiter, in Elmos
	vec2 dy = dFdy(map_pos);
	vec2 reach = (abs(dx) + abs(dy)) * 4.0;
	if (any(lessThan(map_pos, ring_box.xy - reach)) || any(greaterThan(map_pos, ring_box.zw + reach))) {
		return;
	}
	// Je Art der vorzeichenbehaftete Abstand zur Vereinigung und der Kreis, der ihn bestimmt.
	float near[6] = { 1e9, 1e9, 1e9, 1e9, 1e9, 1e9 };
	vec3 by[6];  // Versatz vom Mittelpunkt, Radius
	for (int i = 0; i < min(ring_count, RING_MAX); i++) {
		vec4 ring = ring_data[i];
		vec2 off = map_pos - ring.xy;
		float d = length(off) - ring.z;
		int kind = int(ring.w);
		if (d < near[kind]) {
			near[kind] = d;
			by[kind] = vec3(off, ring.z);
		}
	}
	const vec3 TONES[3] = { vec3(0.92, 0.95, 1.0), vec3(0.04, 0.95, 0.22), vec3(1.0, 0.07, 0.035) };
	for (int kind = 0; kind < 6; kind++) {
		if (near[kind] > 1e8) {
			continue;
		}
		vec3 ring = by[kind];
		vec2 out_dir = ring.xy / max(length(ring.xy), 0.001);
		// Elmos je Bildpunkt quer zur Linie: die Linie bleibt auch schraeg gesehen gleich breit.
		float across = max(abs(dot(out_dir, dx)) + abs(dot(out_dir, dy)), 0.0001);
		float off_px = near[kind] / across;
		if (off_px > 4.0 || off_px < -RING_GLOW) {
			continue;
		}
		bool preview = kind >= 3;
		int tone = kind % 3;
		float half_width = preview ? 1.4 : 0.9;
		float line = 1.0 - smoothstep(half_width - 0.5, half_width + 0.5, abs(off_px));
		float rim_dark = 1.0 - smoothstep(half_width + 0.8, half_width + 2.4, abs(off_px));
		float glow = clamp(1.0 + off_px / RING_GLOW, 0.0, 1.0) * step(off_px, 0.0);
		glow *= glow * (preview ? 0.4 : 0.22);
		if (tone == 2) {
			float count = max(1.0, floor(6.2831853 * ring.z / RING_DASH + 0.5));
			float turn = atan(ring.y, ring.x) / 6.2831853;
			// Bildpunkte je Strich samt Luecke, laengs der Linie; wird er zu klein, laeuft die Linie durch.
			vec2 along = vec2(-out_dir.y, out_dir.x);
			float period = 6.2831853 * ring.z / count / max(abs(dot(along, dx)) + abs(dot(along, dy)), 0.0001);
			float dash = clamp((0.32 - abs(fract(turn * count) - 0.5)) * period + 0.5, 0.0, 1.0);
			dash = mix(1.0, dash, smoothstep(4.0, 7.5, period));
			line *= dash;
			rim_dark *= mix(0.35, 1.0, dash);
		}
		vec3 color = TONES[tone];
		float cover = max(line, rim_dark * 0.55);
		albedo *= 1.0 - cover;
		emission = mix(emission * (1.0 - cover), color * (preview ? 1.0 : 0.85), line);
		specular *= 1.0 - cover;
		float soft = glow * (1.0 - line);
		albedo *= 1.0 - soft;
		emission = mix(emission, color * 0.7, soft);
	}
}
