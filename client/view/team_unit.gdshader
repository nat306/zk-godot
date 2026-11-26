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
uniform float rim = 0.12;
uniform float glow = 3.0;

void fragment() {
	vec4 c = texture(color_tex, UV);
	vec4 o = texture(other_tex, UV);
	float lum = dot(c.rgb, vec3(0.299, 0.587, 0.114));
	// Teamfarbe wie in Recoil (mix nach Maske), dazu etwas Schattierung des Originals (Fugen, Verlauf).
	vec3 paint = team * (0.72 + 0.6 * lum);
	vec3 albedo = mix(c.rgb, paint, c.a);
	float metal = clamp(o.g * 1.2, 0.0, 1.0);
	float rough = clamp(0.28 + o.b * 0.8 - o.g * 0.2, 0.18, 0.95);
	rough = mix(rough, rough * 0.75, c.a);
	// Fugen und Vertiefungen der Textur dunkeln etwas nach (Hohlraumverdeckung aus der Helligkeit).
	float cavity = mix(smoothstep(0.02, 0.22, lum), 1.0, c.a);
	ALBEDO = albedo;
	METALLIC = metal;
	ROUGHNESS = rough;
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
	EMISSION = c.rgb * o.r * glow + team * fres * rim;
}
