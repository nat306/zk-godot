shader_type spatial;
// Glow over the hovered unit, ZK gfx_highlight_api_gl4.lua with plain alpha 0 and edge exponent 1.2,
// added to the picture like gl.Blending(GL.SRC_ALPHA, GL.ONE).
render_mode unshaded, blend_add, depth_draw_never;

uniform vec3 colour : source_color = vec3(1.0);
uniform float strength = 0.35;
uniform float fade = 0.0;

void fragment() {
	// The original fades by scaling the edge alpha, which the brightening follows.
	float opac = pow(1.0 - clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 1.2) * strength * fade;
	ALBEDO = colour + opac * 1.3;
	ALPHA = opac;
}
