shader_type spatial;
// Baustelle (Nanoframe): oberhalb der Bauhoehe durchscheinendes Geruest aus Gitterlinien und Umriss, darunter
// die schon aufgebaute Flaeche, an der Grenze ein helles Band. Ohne Texturen und Licht; ein Material je Farbe,
// Bauhoehe und Fortschritt je Teil als instance uniform.
render_mode blend_mix, unshaded, cull_back, depth_draw_always, shadows_disabled;
uniform vec3 tint : source_color = vec3(0.3, 0.85, 0.9);
uniform float cell = 7.0;  // Gitterweite in Elmos
instance uniform float level = 0.0;     // Bauhoehe in Weltkoordinaten
instance uniform float progress = 0.0;  // 0..1
varying vec3 world;
varying vec3 world_normal;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = mat3(MODEL_MATRIX) * NORMAL;
}

void fragment() {
	vec3 n = normalize(world_normal);
	vec3 p = world / cell;
	vec3 per_pixel = max(fwidth(p), vec3(0.0001));
	// Abstand zur naechsten Gitterebene in Bildpunkten; Ebenen parallel zur Flaeche zaehlen nicht.
	vec3 dist = abs(fract(p - 0.5) - 0.5) / per_pixel;
	vec3 lines = clamp(1.6 - dist, 0.0, 1.0) * step(abs(n), vec3(0.8));
	// In der Ferne wuerde das Gitter flimmern: ausblenden, dafuer die Flaeche etwas dichter.
	float near = clamp(1.6 - max(per_pixel.x, max(per_pixel.y, per_pixel.z)) * 4.0, 0.0, 1.0);
	float grid = max(lines.x, max(lines.y, lines.z)) * near;
	float rim = pow(1.0 - clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 2.0);
	float soft = max(fwidth(world.y), 0.05);
	float built = 1.0 - smoothstep(level - soft, level + soft, world.y);
	float front = 1.0 - smoothstep(0.6, 0.9 + soft * 2.0, abs(world.y - level));
	float shade = 0.32 + 0.68 * clamp(dot(n, vec3(0.4, 0.82, 0.41)), 0.0, 1.0);
	vec3 ghost = tint * (0.85 + grid * 0.8 + rim * 0.5);
	float ghost_alpha = 0.1 + (1.0 - near) * 0.14 + grid * 0.6 + rim * 0.4;
	vec3 solid = tint * shade * 0.75 + tint * (grid * 0.25 + rim * 0.35);
	float solid_alpha = mix(0.7, 0.93, progress);
	vec3 colour = mix(ghost, solid, built);
	float alpha = mix(ghost_alpha, solid_alpha, built);
	float pulse = 0.85 + 0.15 * sin(TIME * 5.0);
	ALBEDO = mix(colour, mix(tint, vec3(1.0), 0.55) * 1.5 * pulse, front);
	ALPHA = clamp(max(alpha, front * 0.95), 0.0, 0.95);
}
