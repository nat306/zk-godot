shader_type canvas_item;
// Randabdunklung ueber dem 3D-Bild (unter dem HUD).
uniform float strength = 0.28;

void fragment() {
	vec2 d = (UV - 0.5) * vec2(1.25, 1.0);
	COLOR = vec4(0.0, 0.0, 0.0, smoothstep(0.32, 0.85, length(d)) * strength);
}
