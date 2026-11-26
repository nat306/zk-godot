shader_type spatial;
// Steine und Brocken (decor.gd): Farbe vom Boden unter dem Stein, dunkler und kantig; im All kaltes Gestein.
uniform sampler2D color_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform vec2 map_size = vec2(6144.0, 4096.0);
uniform bool space = false;
varying vec3 origin;
varying vec3 local;

float hash(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.x + p.y) * p.z);
}
void vertex() {
	origin = MODEL_MATRIX[3].xyz;
	local = VERTEX;
}
void fragment() {
	float tint = hash(floor(origin * 0.37));
	vec3 ground = space ? vec3(0.2, 0.13, 0.11) : texture(color_tex, origin.xz / map_size).rgb;
	vec3 col = ground * mix(0.62, 0.92, tint);
	// Oben vom Staub heller, unten dunkler.
	col *= mix(0.65, 1.2, smoothstep(-0.4, 0.8, local.y));
	ALBEDO = col;
	ROUGHNESS = 0.88;
	SPECULAR = 0.3;
}
