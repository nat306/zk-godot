// Colours the parts of an overview icon (unit_icons.gd). UV.x: part (0 fill, 1 outline, 2 commander dot,
// 3 selection arc); COLOR.a: antialiasing coverage; INSTANCE_CUSTOM: team colour and flags (1 under
// construction: hollow, 2 selected: with arc).
shader_type canvas_item;

uniform float strength = 1.0;
uniform vec4 edge_color;
uniform vec4 selected_color;

void vertex() {
	int part = int(UV.x + 0.5);
	int flags = int(INSTANCE_CUSTOM.a + 0.5);
	bool making = (flags & 1) != 0;
	vec4 team = vec4(INSTANCE_CUSTOM.rgb, 1.0);
	vec4 color = vec4(1.0);
	if (part == 0) {
		color = making ? edge_color : team;
	} else if (part == 1) {
		color = making ? team : edge_color;
	} else if (part == 3) {
		color = selected_color;
		if ((flags & 2) == 0) {
			VERTEX = vec2(0.0);
		}
	}
	COLOR = vec4(color.rgb, color.a * COLOR.a * strength);
}
