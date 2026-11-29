shader_type spatial;
// Glow over the hovered unit, ZK gfx_highlight_api_gl4.lua with plain alpha 0 and edge exponent 1.2.
render_mode unshaded, blend_mix, depth_draw_never;

uniform vec3 colour : source_color = vec3(1.0);
uniform float strength = 0.35;
uniform float fade = 0.0;

void fragment() {
	float opac = pow(1.0 - clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 1.2) * strength;
	ALBEDO = colour + opac * 1.3;
	ALPHA = opac * fade;
}
