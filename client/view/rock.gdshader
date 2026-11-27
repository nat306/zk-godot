shader_type spatial;
// Steine und Brocken (decor.gd): Farbe vom Boden unter dem Stein, dunkler und kantig; im All kaltes Gestein.
uniform sampler2D color_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform vec2 map_size = vec2(6144.0, 4096.0);
uniform bool space = false;
varying vec3 origin;
varying vec3 local;
varying vec3 world;
#include "res://view/fog.gdshaderinc"

float hash(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.x + p.y) * p.z);
}
void vertex() {
	origin = MODEL_MATRIX[3].xyz;
	local = VERTEX;
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
void fragment() {
	float tint = hash(floor(origin * 0.37));
	vec3 ground = space ? vec3(0.2, 0.13, 0.11) : texture(color_tex, origin.xz / map_size).rgb;
	// Entsaettigt und dunkler als der Boden: Steine lesen sich als Gestein, nicht als orange Klumpen.
	vec3 col = mix(ground, vec3(dot(ground, vec3(0.299, 0.587, 0.114))) * vec3(1.15, 1.0, 0.95), 0.35) * mix(0.45, 0.72, tint);
	// Oben vom Staub heller, unten dunkler.
	col *= mix(0.65, 1.2, smoothstep(-0.4, 0.8, local.y));
	vec3 shine = vec3(0.0);
	float spec = 0.3;
	if (!space) {  // Brocken im All liegen ausserhalb der Karte
		fog_apply(world.xz, false, col, shine, spec);
	}
	ALBEDO = col;
	ROUGHNESS = 0.88;
	SPECULAR = spec;
	EMISSION = shine;
}
