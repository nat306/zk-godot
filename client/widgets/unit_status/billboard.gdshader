// Icons above units (widget.gd): a quad facing the camera, drawn over the world. INSTANCE_CUSTOM.x, .y, .z: name
// bits of the icons left of this one, of its own name and of those right of it; .w: 1 pulsing. The row of the names
// not in hidden_mask is centred over the unit. As ZK unit_icons.lua the picture reaches from 5 below the anchor upwards.
shader_type spatial;
render_mode unshaded, depth_test_disabled, depth_draw_never, cull_disabled, blend_mix, fog_disabled, shadows_disabled;

uniform sampler2D picture : source_color, filter_linear_mipmap, repeat_disable;
uniform float size = 30.0;
uniform int hidden_mask = 0;

varying flat float pulsing;

// Bits set in the lower 11 (widget.gd NAME_BITS).
int count_bits(int value) {
	int count = 0;
	for (int i = 0; i < 11; i++) {
		count += (value >> i) & 1;
	}
	return count;
}

void vertex() {
	vec4 centre = VIEW_MATRIX * MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0);
	int shown = ~hidden_mask;
	// left + own half - half of all shown icons
	float offset = 0.5 * float(count_bits(int(INSTANCE_CUSTOM.x + 0.5) & shown)
		- count_bits(int(INSTANCE_CUSTOM.z + 0.5) & shown));
	centre.xy += (VERTEX.xy + vec2(offset, 0.5)) * size - vec2(0.0, 5.0);
	pulsing = INSTANCE_CUSTOM.w;
	POSITION = PROJECTION_MATRIX * centre;
	if ((int(INSTANCE_CUSTOM.y + 0.5) & hidden_mask) != 0) {
		POSITION = vec4(2.0, 2.0, 2.0, 1.0);  // all corners in one point outside the view: nothing drawn
	}
}

void fragment() {
	vec4 color = texture(picture, UV) * COLOR;
	float blink = min(abs(mod(TIME * 30.0, 60.0) - 20.0) / 20.0, 1.0);
	ALBEDO = color.rgb;
	ALPHA = color.a * mix(1.0, blink, step(0.5, pulsing));
}
