shader_type spatial;
// Wrecks and debris (view/wrecks.gd): Zero-K textures without team colour, burnt and dusty.
// color RGB; other G metal, B roughness. A fresh wreck glows in its dark gaps and cools down:
// INSTANCE_CUSTOM.r is the moment of destruction in seconds, "now" the same clock; gba is the colour of the
// metal highlight (black: none), shown while "highlight" is set. Overlay as ZK gfx_highlight_api_gl4 with
// alpha 0.45, edge alpha 0.3, edge exponent 0.5 and 0.35 of the running height stripes, only adding light to
// the lit wreck like gl.Blending(GL.SRC_ALPHA, GL.ONE).
uniform sampler2D color_tex : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D other_tex : hint_default_black, filter_linear_mipmap;
uniform float now = 0.0;
uniform float cooling = 9.0;
uniform vec3 tint : source_color = vec3(1.0);
uniform bool highlight = false;
varying float heat;
varying vec3 local;
varying flat vec3 mark;
varying float height;

void vertex() {
	local = VERTEX;
	mark = INSTANCE_CUSTOM.gba;
	height = (MODEL_MATRIX * vec4(VERTEX, 1.0)).y;
	heat = clamp(1.0 - (now - INSTANCE_CUSTOM.r) / cooling, 0.0, 1.0);
}

void fragment() {
	vec3 c = texture(color_tex, UV).rgb * tint;
	vec4 o = texture(other_tex, UV);
	float lum = dot(c, vec3(0.299, 0.587, 0.114));
	float dust = 1.0 - smoothstep(0.0, 8.0, local.y);
	// Less saturated than a living unit, so wrecks never read as targets, but light enough to stand out on a
	// scorch mark at play distance.
	vec3 albedo = mix(vec3(lum), c, 0.5) * 1.15 + 0.025;
	ALBEDO = mix(albedo, vec3(0.2, 0.13, 0.1), dust * 0.4);
	METALLIC = o.g * 0.55;
	ROUGHNESS = clamp(0.42 + o.b * 0.55, 0.35, 0.95);
	float soot = 1.0 - smoothstep(0.05, 0.3, lum);
	float patches = smoothstep(0.25, 0.85, sin(local.x * 0.23) * sin(local.z * 0.19 + local.y * 0.31) * 0.5 + 0.5);
	EMISSION = vec3(1.0, 0.3, 0.05) * (soot * 2.5 + 0.25) * patches * heat * heat + ALBEDO * 0.12; // small lift: readable in shadow too
	// Faint cool edge so the silhouette stays readable on dark ground.
	RIM = 0.4;
	RIM_TINT = 0.4;
	if (highlight && dot(mark, vec3(1.0)) > 0.0) {
		float opac = pow(1.0 - clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 0.5) * 0.3;
		float a = (0.45 + opac) * mix(1.0, fract(height / 30.0 + TIME * 2.0), 0.35);
		EMISSION += (mark + opac * 1.3) * a;
	}
}
