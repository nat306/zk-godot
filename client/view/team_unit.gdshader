shader_type spatial;
// Materialpipeline fuer konvertierte Zero-K-Modelle (alle Modelle aus tools/zk_assets):
// color RGB Farbe, A Teamfarbmaske; other R Leuchten, G Metall, B Rauheit;
// normal: Normalkarte des Originals (Tangentenraum), sonst detail G: Relief (Hochpass), sanft und nur nah.
uniform sampler2D color_tex : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D other_tex : filter_linear_mipmap;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic;
uniform sampler2D detail_tex : filter_linear_mipmap_anisotropic;
uniform bool has_normal = false;
uniform bool has_detail = false;
uniform vec3 team : source_color = vec3(0.1, 0.42, 0.95);
uniform float bump = 0.45;
uniform float rim = 0.3;
uniform float paint_glow = 0.22;
uniform float glow = 5.5;
uniform float lift = 0.025;  // Grundhelligkeit, damit Schattenseiten vor dem Boden lesbar bleiben
uniform sampler2D wear_h : filter_linear_mipmap_anisotropic;    // Abrieb und Staub (ground_detail.gd)
uniform sampler2D plate_h : filter_linear_mipmap_anisotropic;   // Kratzer und Plattenstoesse
varying vec3 local;
varying vec3 local_normal;

void vertex() {
	local = VERTEX;
	local_normal = NORMAL;
}
// Muster im Modellraum aus drei Richtungen: haftet an den Teilen, unabhaengig von der Texturbelegung.
float triplanar(sampler2D map, vec3 p, vec3 w) {
	return texture(map, p.zy).r * w.x + texture(map, p.xz).r * w.y + texture(map, p.xy).r * w.z;
}

void fragment() {
	vec4 c = texture(color_tex, UV);
	vec4 o = texture(other_tex, UV);
	float lum = dot(c.rgb, vec3(0.299, 0.587, 0.114));
	// Teamfarbe wie in Recoil (mix nach Maske), dazu etwas Schattierung des Originals (Fugen, Verlauf).
	vec3 paint = team * (0.74 + 0.5 * lum);
	// Dunkle Originaltexturen anheben (Mitteltoene), Teamfarbe unveraendert kraeftig.
	vec3 albedo = mix(pow(c.rgb, vec3(0.92)), paint, c.a);
	vec3 w = pow(abs(normalize(local_normal)), vec3(4.0));
	w /= w.x + w.y + w.z;
	float wear = triplanar(wear_h, local / 26.0, w) - 0.5;
	float seam = 1.0 - smoothstep(0.02, 0.1, triplanar(plate_h, local / 64.0, w));
	float near = clamp(1.8 - length(fwidth(local)) * 1.6, 0.0, 1.0);
	albedo *= 1.0 + wear * 0.35 * near - seam * 0.16 * near;
	// Dust at the feet and bases.
	float dirt = (1.0 - smoothstep(0.0, 9.0, local.y)) * clamp(0.45 + wear, 0.0, 1.0) * 0.25;
	// Team paint stays clean: dust on it would pull every team towards the colour of the ground.
	albedo = mix(albedo, vec3(0.36, 0.23, 0.17), dirt * (1.0 - c.a));
	// Ohne helle Umgebung wirkt Metall schwarz: gedaempft.
	// Painted plates are no bare metal: metal would show sky and sun instead of the team colour.
	float metal = clamp(o.g * 0.85, 0.0, 1.0) * (1.0 - c.a * 0.75);
	float rough = clamp(0.24 + o.b * 0.76 - o.g * 0.24, 0.16, 0.95);
	rough = clamp(mix(rough, rough * 0.75, c.a) + wear * 0.3 * near, 0.15, 1.0);
	// Fugen und Vertiefungen der Textur dunkeln etwas nach (Hohlraumverdeckung aus der Helligkeit).
	float cavity = mix(smoothstep(0.02, 0.22, lum), 1.0, c.a);
	ALBEDO = albedo;
	METALLIC = metal;
	ROUGHNESS = rough;
	// Lacquered team paint: a second, sharp highlight on the coloured plates.
	CLEARCOAT = c.a * 0.3 * (1.0 - dirt * 3.0);
	CLEARCOAT_ROUGHNESS = 0.22;
	AO = mix(0.55, 1.0, cavity);
	AO_LIGHT_AFFECT = 0.35;
	if (has_normal) {
		NORMAL_MAP = texture(normal_tex, UV).rgb;
		NORMAL_MAP_DEPTH = 1.0;
	} else if (has_detail) {
		// Relief nach Mikkelsen ohne Tangenten; blendet aus, wenn eine Texel kleiner als ein Bildpunkt wird.
		float h = (texture(detail_tex, UV).g - 0.5) * bump;
		vec2 texels = fwidth(UV) * vec2(textureSize(detail_tex, 0));
		h *= clamp(1.5 - max(texels.x, texels.y), 0.0, 1.0);
		vec3 dpdx = dFdx(VERTEX);
		vec3 dpdy = dFdy(VERTEX);
		vec3 r1 = cross(dpdy, NORMAL);
		vec3 r2 = cross(NORMAL, dpdx);
		float det = dot(dpdx, r1);
		vec3 grad = sign(det) * (dFdx(h) * r1 + dFdy(h) * r2);
		NORMAL = normalize(abs(det) * NORMAL - grad);
	}
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);
	vec3 edge = team;
	// Lamps keep their own hue but always read as light; the team mask under them tints it.
	vec3 lamp = mix(c.rgb, team * 1.6, c.a);
	// A little own light on the team paint keeps it readable in shadow and under coloured effect light.
	EMISSION = lamp * o.r * glow + edge * fres * rim + albedo * lift + team * c.a * paint_glow;
}
