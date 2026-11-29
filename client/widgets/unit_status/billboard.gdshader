// Icons above units (widget.gd): a quad facing the camera, drawn over the world. INSTANCE_CUSTOM.x: place in
// the row in icon widths, .y: 1 pulsing. As ZK unit_icons.lua the picture reaches from 5 below the anchor upwards.
shader_type spatial;
render_mode unshaded, depth_test_disabled, depth_draw_never, cull_disabled, blend_mix, fog_disabled, shadows_disabled;

uniform sampler2D picture : source_color, filter_linear_mipmap, repeat_disable;
uniform float size = 30.0;

varying flat float pulsing;

void vertex() {
	vec4 centre = VIEW_MATRIX * MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0);
	centre.xy += (VERTEX.xy + vec2(INSTANCE_CUSTOM.x, 0.5)) * size - vec2(0.0, 5.0);
	pulsing = INSTANCE_CUSTOM.y;
	POSITION = PROJECTION_MATRIX * centre;
}

void fragment() {
	vec4 color = texture(picture, UV) * COLOR;
	float blink = min(abs(mod(TIME * 30.0, 60.0) - 20.0) / 20.0, 1.0);
	ALBEDO = color.rgb;
	ALPHA = color.a * mix(1.0, blink, step(0.5, pulsing));
}
