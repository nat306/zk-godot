shader_type spatial;
// Materialpipeline fuer konvertierte Zero-K-Modelle (alle Modelle aus tools/zk_assets):
// color RGB Farbe, A Teamfarbmaske; other R Leuchten, G Metall, B Rauheit;
// detail R scharfe Kanten (Geometrie), G Relief (Hochpass). Relief ohne Tangenten (Bildraum-Ableitungen).
uniform sampler2D color_tex : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D other_tex : filter_linear_mipmap;
uniform sampler2D detail_tex : filter_linear_mipmap_anisotropic;
uniform vec3 team : source_color = vec3(0.1, 0.42, 0.95);
uniform float bump = 1.4;
uniform float edge_wear = 0.55;
uniform float rim = 0.35;
uniform float glow = 3.0;

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

void fragment() {
	vec4 c = texture(color_tex, UV);
	vec4 o = texture(other_tex, UV);
	vec4 d = texture(detail_tex, UV);
	float lum = dot(c.rgb, vec3(0.299, 0.587, 0.114));
	// Teamfarbe mit Lackverlauf statt flacher Flaeche.
	vec3 paint = mix(team * (0.5 + 1.1 * lum), vec3(lum), 0.18);
	vec3 albedo = mix(c.rgb, paint, c.a);
	float metal = clamp(o.g * 1.4, 0.0, 1.0);
	float rough = clamp(0.3 + o.b * 0.9 - o.g * 0.25, 0.12, 1.0);
	// Abgenutzte Kanten: heller, metallischer, glatter; leichtes Rauschen gegen gleichmaessige Linien.
	float wear = smoothstep(0.15, 0.85, d.r) * edge_wear * (0.65 + 0.35 * hash(floor(UV * 512.0)));
	albedo = mix(albedo, vec3(0.78, 0.8, 0.84), wear * 0.75);
	metal = mix(metal, 0.95, wear);
	rough = mix(rough, 0.22, wear);
	// Lack in Teamfarbe etwas glatter als blankes Material.
	rough = mix(rough, rough * 0.7, c.a);
	ALBEDO = albedo;
	METALLIC = metal;
	ROUGHNESS = rough;
	// Relief nach Mikkelsen; Kanten bekommen eine kleine Fase.
	float h = (d.g - 0.5) * bump - d.r * 0.25;
	vec3 dpdx = dFdx(VERTEX);
	vec3 dpdy = dFdy(VERTEX);
	vec3 r1 = cross(dpdy, NORMAL);
	vec3 r2 = cross(NORMAL, dpdx);
	float det = dot(dpdx, r1);
	vec3 grad = sign(det) * (dFdx(h) * r1 + dFdy(h) * r2);
	NORMAL = normalize(abs(det) * NORMAL - grad);
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	EMISSION = c.rgb * o.r * glow + team * fres * rim;
	RIM = 0.3;
	RIM_TINT = 0.6;
}
