shader_type spatial;
render_mode cull_back;
// Ground with photo-scanned layers (ground_layers.gd): dust, gravel, bedrock and cliff rock, tinted by the map
// colour, height-blended, with one parallax step, crevice darkening, a short self-shadow towards the sun and
// large-scale variation against visible tiling. Metal spots, rim cliff, fog of war and range rings as in
// terrain.gdshader, which stays as the cheap variant.
uniform sampler2D color_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D normal_tex : filter_linear, repeat_disable;
uniform sampler2D occlusion_tex : filter_linear, repeat_disable;
uniform bool has_occlusion = false;
uniform vec2 map_size = vec2(6144.0, 4096.0);
uniform vec2 normal_size = vec2(769.0, 513.0);
uniform float detail = 1.0;
uniform bool rim = false;
uniform vec4 spots[128];  // x, z, radius of the metal patches
uniform int spot_count = 0;
uniform sampler2D grain_h : filter_linear_mipmap;
uniform sampler2DArray layer_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray layer_normal : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray layer_height : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 layer_mean[4];  // linear mean colour of each photo layer
uniform vec3 layer_tone[4];  // art tone of each layer on top of the ground colour (ground_layers.gd)
uniform vec2 sun_flat = vec2(0.45, 0.89);  // horizontal direction towards the sun
uniform float gain = 0.92;
uniform float relief = 1.0;
varying vec3 world;
varying vec3 mesh_normal;
#include "res://view/fog.gdshaderinc"
#include "res://view/range_rings.gdshaderinc"

vec2 hash2(vec2 p) {
	p = vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)));
	return fract(sin(p) * 43758.5453);
}
// Gradient noise with derivative (xy) and value (z).
vec3 gnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
	vec2 du = 30.0 * f * f * (f * (f - 2.0) + 1.0);
	vec2 ga = hash2(i) * 2.0 - 1.0;
	vec2 gb = hash2(i + vec2(1, 0)) * 2.0 - 1.0;
	vec2 gc = hash2(i + vec2(0, 1)) * 2.0 - 1.0;
	vec2 gd = hash2(i + vec2(1, 1)) * 2.0 - 1.0;
	float va = dot(ga, f);
	float vb = dot(gb, f - vec2(1, 0));
	float vc = dot(gc, f - vec2(0, 1));
	float vd = dot(gd, f - vec2(1, 1));
	float v = va + u.x * (vb - va) + u.y * (vc - va) + u.x * u.y * (va - vb - vc + vd);
	vec2 g = ga + u.x * (gb - ga) + u.y * (gc - ga) + u.x * u.y * (ga - gb - gc + gd)
		+ du * (u.yx * (va - vb - vc + vd) + vec2(vb, vc) - va);
	return vec3(g, v);
}
// Cells for the ore chunks: xy offset to the nearest core, z its random value, w distance to the cell border.
vec4 cells(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	float first = 8.0;
	float second = 8.0;
	vec3 best = vec3(0.0);
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 o = vec2(float(x), float(y));
			vec2 h = hash2(i + o);
			vec2 r = o + 0.15 + 0.7 * h - f;
			float d = dot(r, r);
			if (d < first) {
				second = first;
				first = d;
				best = vec3(r, fract(h.x * 7.31 + h.y * 3.17));
			} else if (d < second) {
				second = d;
			}
		}
	}
	return vec4(best, sqrt(second) - sqrt(first));
}
// One ground layer seen from above. "turn" blends in a rotated, shifted copy against repetition; "shift" is the
// parallax direction (elmos per unit of height). Returns colour relative to the layer mean, tilt and height.
void ground(int i, vec2 p, vec2 dx, vec2 dy, float tile, float turn, vec2 shift, float depth,
		out vec3 ratio, out vec2 lean, out float height, out float lit) {
	mat2 spin = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8));
	bool turned = turn > 0.5;
	vec2 q = turned ? spin * p / (tile * 1.13) + vec2(0.37, 0.61) : p / tile;
	vec2 qx = turned ? spin * dx / (tile * 1.13) : dx / tile;
	vec2 qy = turned ? spin * dy / (tile * 1.13) : dy / tile;
	vec2 move = (turned ? spin * shift / 1.13 : shift) / tile;
	float h0 = textureGrad(layer_height, vec3(q, float(i)), qx, qy).r;
	q += move * (h0 - 0.5) * depth;
	height = textureGrad(layer_height, vec3(q, float(i)), qx, qy).r;
	ratio = textureGrad(layer_albedo, vec3(q, float(i)), qx, qy).rgb / max(layer_mean[i], vec3(0.01));
	vec2 t = textureGrad(layer_normal, vec3(q, float(i)), qx, qy).xy * 2.0 - 1.0;
	t.y = -t.y;  // image v runs along +z, the normal map's green axis against it
	lean = turned ? transpose(spin) * t : t;
	// A second height sample towards the sun: higher ground there shades this point.
	vec2 step_sun = (turned ? spin * sun_flat / 1.13 : sun_flat) * depth * 0.9 / tile;
	float ahead = textureGrad(layer_height, vec3(q + step_sun, float(i)), qx, qy).r;
	lit = 1.0 - clamp((ahead - height - 0.02) * 3.2, 0.0, 1.0);
}
void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	mesh_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}
void fragment() {
	vec2 p = world.xz;
	vec2 uv = clamp(p / map_size, vec2(0.0), vec2(1.0));
	vec2 uv_x = dFdx(uv);
	vec2 uv_y = dFdy(uv);
	vec3 wx = dFdx(world);
	vec3 wy = dFdy(world);
	float beyond = rim ? smoothstep(0.0, 0.1, UV.x) : 0.0;
	vec3 base = textureGrad(color_tex, uv, uv_x, uv_y).rgb;
	// Paint over the metal patches of the map with the surrounding ground (mirrored at the border, no seam).
	float ore = 0.0;
	float halo = 0.0;
	if (!rim) {
		for (int i = 0; i < spot_count; i++) {
			vec2 d = p - spots[i].xy;
			float reach = max(spots[i].z * 1.6, 34.0);
			if (abs(d.x) < reach && abs(d.y) < reach) {
				float r = length(d);
				if (r < reach) {
					vec2 q = spots[i].xy + d / max(r, 0.01) * (2.0 * reach - r);
					float w = 1.0 - smoothstep(reach * 0.82, reach, r);
					base = mix(base, textureGrad(color_tex, clamp(q / map_size, vec2(0.0), vec2(1.0)), uv_x, uv_y).rgb, w);
					float core = clamp(spots[i].z, 24.0, 40.0);
					float edge = r / core + gnoise(p / 11.0).z * 0.45 + gnoise(p / 4.0 + 9.0).z * 0.2;
					ore = max(ore, 1.0 - smoothstep(0.72, 0.92, edge));
					halo = max(halo, 1.0 - smoothstep(0.8, 1.45, edge));
				}
			}
		}
	}
	vec3 n = normalize(texture(normal_tex, (clamp(p, vec2(0.0), map_size) / 8.0 + 0.5) / normal_size).rgb * 2.0 - 1.0);
	if (rim) {
		n = normalize(mix(n, mesh_normal, beyond));
	}
	float occ = has_occlusion ? texture(occlusion_tex, (clamp(p, vec2(0.0), map_size) / 8.0 + 0.5) / normal_size).r : 1.0;
	occ = mix(occ, 1.0, beyond);
	float px = max(fwidth(p.x), fwidth(p.y));  // elmos per pixel
	float steep = clamp(1.0 - n.y, 0.0, 1.0);
	float lum = dot(base, vec3(0.299, 0.587, 0.114));

	// Where which material lies: large patches with frayed edges; rock on slopes.
	float fray = texture(grain_h, p / 330.0).r - 0.5;
	float fine = texture(grain_h, p / 118.0 + 0.31).r - 0.5;
	float macro = gnoise(p / 900.0).z * 0.6 + gnoise(p / 260.0).z * 0.4;
	float dust = smoothstep(-0.08, 0.36, gnoise(p / 620.0 + 3.0).z + fray * 0.55 + fine * 0.2);
	float plate = smoothstep(-0.12, 0.26, gnoise(p / 430.0 + 41.0).z + fray * 0.6 + fine * 0.25);
	float cliff = smoothstep(0.05, 0.24, steep + fine * 0.08);
	vec4 want = vec4(0.12 + dust, (1.0 - plate) * (1.0 - dust * 0.8) * 0.95, plate * (1.0 - dust * 0.85), 0.0)
		* (1.0 - cliff);
	float turn = smoothstep(-0.03, 0.03, texture(grain_h, p / 760.0 + 0.71).r - 0.5);

	vec3 view = normalize(CAMERA_POSITION_WORLD - world);
	vec2 shift = view.xz / max(view.y, 0.4);
	float close_up = clamp(2.4 - px / 1.2, 0.0, 1.0) * detail;
	vec3 ratio[4];
	vec2 lean[4];
	float height[4];
	float lit[4];
	float score[4];
	float tile[4] = {104.0, 138.0, 300.0, 280.0};
	float depth[4] = {1.6, 4.0, 5.5, 8.0};
	float top = 0.0;
	for (int i = 0; i < 3; i++) {
		score[i] = 0.0;
		if (want[i] > 0.02 && beyond < 0.99) {
			ground(i, p, wx.xz, wy.xz, tile[i], turn, shift * close_up, depth[i], ratio[i], lean[i], height[i], lit[i]);
			score[i] = want[i] + height[i] * 0.55;
			top = max(top, score[i]);
		}
	}
	// Dust fills the low parts, stones and ledges stand out of it.
	vec3 col = vec3(0.0);
	vec2 slope = vec2(0.0);
	float h = 0.0;
	float sun_lit = 0.0;
	float rough = 0.0;
	float sum = 0.0;
	vec3 tint[4];
	tint[0] = mix(base, vec3(lum) * vec3(1.45, 1.02, 0.8), 0.5) * 0.96;  // rust dust
	tint[1] = mix(base, vec3(lum) * vec3(1.24, 0.95, 0.82), 0.5) * 0.80;  // gravel
	tint[2] = mix(base, vec3(lum) * vec3(1.06, 0.92, 0.86), 0.6) * 0.66;  // bedrock plates
	float soft[4] = {0.62, 0.95, 1.1, 1.0};
	float strength[4] = {0.55, 1.05, 1.0, 1.25};
	float gloss[4] = {0.95, 0.84, 0.72, 0.8};
	for (int i = 0; i < 3; i++) {
		float w = max(score[i] - top + 0.16, 0.0) * step(0.001, score[i]);
		if (w > 0.0) {
			vec3 r = clamp(ratio[i], vec3(0.2), vec3(2.6));
			col += tint[i] * mix(vec3(1.0), layer_tone[i], soft[i]) * mix(vec3(1.0), r, soft[i]) * w;
			slope -= lean[i] * strength[i] * w;
			h += height[i] * w;
			sun_lit += lit[i] * w;
			rough += clamp(gloss[i] + (0.5 - height[i]) * 0.12, 0.5, 1.0) * w;
			sum += w;
		}
	}
	if (sum > 0.0) {
		col /= sum;
		slope /= sum;
		h /= sum;
		sun_lit /= sum;
		rough /= sum;
	} else {
		col = base;
		h = 0.5;
		sun_lit = 1.0;
		rough = 0.9;
	}

	// Slopes: layered rock projected from the side, so it does not stretch.
	if (cliff > 0.01) {
		vec2 side_w = abs(n.xz) + vec2(0.001);
		side_w /= side_w.x + side_w.y;
		vec2 u1 = vec2(p.y, -world.y * 1.5) / tile[3];
		vec2 u2 = vec2(p.x, -world.y * 1.5) / tile[3];
		vec2 d1x = vec2(wx.z, -wx.y * 1.5) / tile[3];
		vec2 d1y = vec2(wy.z, -wy.y * 1.5) / tile[3];
		vec2 d2x = vec2(wx.x, -wx.y * 1.5) / tile[3];
		vec2 d2y = vec2(wy.x, -wy.y * 1.5) / tile[3];
		vec3 a = textureGrad(layer_albedo, vec3(u1, 3.0), d1x, d1y).rgb * side_w.x
			+ textureGrad(layer_albedo, vec3(u2, 3.0), d2x, d2y).rgb * side_w.y;
		vec2 t1 = textureGrad(layer_normal, vec3(u1, 3.0), d1x, d1y).xy * 2.0 - 1.0;
		vec2 t2 = textureGrad(layer_normal, vec3(u2, 3.0), d2x, d2y).xy * 2.0 - 1.0;
		float ch = textureGrad(layer_height, vec3(u1, 3.0), d1x, d1y).r * side_w.x
			+ textureGrad(layer_height, vec3(u2, 3.0), d2x, d2y).r * side_w.y;
		vec3 rock = mix(base, vec3(lum) * vec3(1.22, 0.98, 0.86), 0.7) * 2.0 + vec3(0.034, 0.026, 0.022);
		rock *= layer_tone[3] * clamp(a / max(layer_mean[3], vec3(0.01)), vec3(0.2), vec3(2.2));
		rock *= 1.0 + 0.45 * gnoise(vec2(dot(p, vec2(0.7, 0.7)) / 90.0, world.y / 9.0)).z;
		col = mix(col, rock, cliff);
		n = normalize(n + (vec3(0.0, t1.y * side_w.x + t2.y * side_w.y, 0.0)
			+ vec3(t2.x * side_w.y, 0.0, t1.x * side_w.x)) * cliff * 0.9 * relief * (1.0 - beyond));
		h = mix(h, ch, cliff);
		rough = mix(rough, gloss[3], cliff);
		sun_lit = mix(sun_lit, 1.0, cliff);
		slope *= 1.0 - cliff;
	}

	// Loose pebbles scattered over dust and gravel, close up only.
	float near_stones = close_up * (1.0 - cliff) * (1.0 - beyond);
	if (near_stones > 0.01) {
		float pebble = textureGrad(layer_height, vec3(p / 46.0 + 0.19, 1.0), wx.xz / 46.0, wy.xz / 46.0).r;
		float patchy = smoothstep(-0.28, 0.2, gnoise(p / 75.0 + 17.0).z + fine * 0.35);
		float stone = smoothstep(0.5, 0.68, pebble) * patchy * near_stones;
		vec3 grain = textureGrad(layer_albedo, vec3(p / 46.0 + 0.19, 1.0), wx.xz / 46.0, wy.xz / 46.0).rgb
			/ max(layer_mean[1], vec3(0.01));
		vec2 tilt = textureGrad(layer_normal, vec3(p / 46.0 + 0.19, 1.0), wx.xz / 46.0, wy.xz / 46.0).xy * 2.0 - 1.0;
		col = mix(col, tint[1] * layer_tone[1] * clamp(grain, vec3(0.2), vec3(2.4)) * 1.1, stone);
		slope -= vec2(tilt.x, -tilt.y) * 0.9 * stone;
		h = mix(h, pebble, stone * 0.6);
		rough = mix(rough, 0.7, stone);
	}

	// Crevices darker, crests lighter; short self-shadow.
	col *= mix(1.0, mix(0.55, 1.16, smoothstep(0.12, 0.82, h)), 0.75);
	col *= mix(1.0, 0.62 + 0.38 * sun_lit, close_up);
	// Large scale: two very wide samples of rock structure keep the overview from looking flat or tiled.
	vec2 m1 = vec2(p.x * 0.96 - p.y * 0.28, p.x * 0.28 + p.y * 0.96) / 1180.0;
	float far_a = textureGrad(layer_height, vec3(m1, 2.0), wx.xz / 1180.0, wy.xz / 1180.0).r;
	float far_b = textureGrad(layer_height, vec3(p.yx / 410.0 + 0.43, 3.0), wx.zx / 410.0, wy.zx / 410.0).r;
	vec2 far_n = textureGrad(layer_normal, vec3(m1, 2.0), wx.xz / 1180.0, wy.xz / 1180.0).xy * 2.0 - 1.0;
	float overview = smoothstep(0.35, 2.5, px);
	col = mix(col, tint[0], overview * 0.35 * (1.0 - cliff) * (1.0 - beyond));  // calmer patches far away
	col *= 1.0 + macro * 0.24 + (far_a - 0.5) * mix(0.28, 0.5, overview) + (far_b - 0.5) * 0.30 * overview;
	col *= gain;
	slope -= vec2(far_n.x, -far_n.y) * 0.22 * (1.0 - cliff);

	// Soft dunes in the dust, with wind ripples up close.
	vec3 dune = gnoise(p / 420.0 + 7.0) * 0.6 + gnoise(p / 170.0 + 2.0) * 0.4;
	slope += dune.xy / 300.0 * 1.2;
	vec2 wind = normalize(vec2(0.8, 0.6));
	float phase = dot(p, wind) / 2.6 + gnoise(p / 30.0).z * 3.0;
	float ripple = clamp(2.6 / (px * 4.0) - 1.0, 0.0, 1.0) * detail * dust * (1.0 - cliff);
	slope += wind * cos(phase) * 0.2 * ripple;

	float metal = 0.0;
	vec3 glint = vec3(0.0);
	if (halo > 0.0) {
		// Deposit: dark host rock with angular ore chunks, some glowing coolly.
		col *= 1.0 - 0.5 * halo * (1.0 - ore);
		vec4 c = cells(p / 6.0 + gnoise(p / 5.0).xy * 0.12);
		float chunk = smoothstep(0.14, 0.42, c.w) * step(0.48, c.z) * ore;
		float sharp = clamp(2.0 - px / 2.6, 0.0, 1.0);
		float cover = mix(0.2 * ore, chunk, sharp);
		float vein = step(0.78, c.z);
		col = mix(col, vec3(0.028, 0.034, 0.048), ore * 0.93);
		float facet = 0.65 + 0.7 * smoothstep(-0.35, 0.35, dot(c.xy, vec2(0.6, 0.8)));
		col = mix(col, mix(vec3(0.10, 0.14, 0.20), vec3(0.30, 0.40, 0.50), c.z) * mix(1.0, facet, sharp), cover);
		slope = mix(slope, c.xy * 1.1 + (vec2(c.z, fract(c.z * 9.0)) - 0.5) * 1.2, chunk * sharp);
		metal = cover * 0.85;
		rough = mix(rough, 0.2, cover);
		// Glowing seams between the chunks and a few lit crystals.
		float seam = (1.0 - smoothstep(0.02, 0.13, c.w)) * ore;
		glint = vec3(0.03, 0.62, 0.85) * mix(0.75 * ore, chunk * vein * 1.5 + seam * 0.55 + 0.05 * ore, sharp);
	}
	n = normalize(n + vec3(-slope.x, 0.0, -slope.y) * 0.95 * relief * (1.0 - beyond));

	if (rim) {
		// Rim cliff: rock bands and joints, darkening downwards; at the top the map ground runs out.
		float along = abs(mesh_normal.x) > abs(mesh_normal.z) ? p.y : p.x;
		float dalong_x = abs(mesh_normal.x) > abs(mesh_normal.z) ? wx.z : wx.x;
		float dalong_y = abs(mesh_normal.x) > abs(mesh_normal.z) ? wy.z : wy.x;
		float wob = gnoise(vec2(along / 260.0, world.y / 120.0)).z * 40.0;
		float band = gnoise(vec2(along / 700.0, (world.y + wob) / 34.0)).z * 0.7
			+ gnoise(vec2(along / 190.0, (world.y + wob) / 9.0)).z * 0.3;
		vec3 stone_col = mix(vec3(0.16, 0.085, 0.065), vec3(0.46, 0.27, 0.17), smoothstep(-0.35, 0.4, band));
		stone_col = mix(stone_col, vec3(0.24, 0.20, 0.20), smoothstep(0.1, 0.4, gnoise(vec2(along / 420.0, world.y / 55.0) + 31.0).z));
		vec2 face = vec2(along, -world.y * 1.4) / 430.0;
		vec2 fx = vec2(dalong_x, -wx.y * 1.4) / 430.0;
		vec2 fy = vec2(dalong_y, -wy.y * 1.4) / 430.0;
		vec3 a = textureGrad(layer_albedo, vec3(face, 3.0), fx, fy).rgb / max(layer_mean[3], vec3(0.01));
		stone_col *= layer_tone[3] * clamp(a, vec3(0.25), vec3(2.0));
		stone_col *= mix(1.0, 0.28, smoothstep(40.0, 820.0, -world.y));
		// A light ridge right below the upper edge draws the map border.
		stone_col = mix(stone_col * 0.78, vec3(0.38, 0.2, 0.11), (1.0 - smoothstep(0.06, 0.16, UV.x)) * 0.5);
		col = mix(col, stone_col, beyond);
		rough = mix(rough, 0.85, beyond);
		vec2 ct = (textureGrad(layer_normal, vec3(face, 3.0), fx, fy).xy * 2.0 - 1.0) * beyond;
		vec3 tangent = normalize(cross(vec3(0.0, 1.0, 0.0), mesh_normal) + vec3(0.0001));
		float sense = abs(mesh_normal.x) > abs(mesh_normal.z) ? sign(tangent.z) : sign(tangent.x);
		n = normalize(n + tangent * sense * ct.x + vec3(0.0, ct.y, 0.0));
	}
	ALBEDO = col * mix(0.6, 1.0, occ);
	AO = occ * mix(0.7, 1.0, smoothstep(0.1, 0.6, h));
	AO_LIGHT_AFFECT = 0.3;
	ROUGHNESS = rough;
	METALLIC = metal;
	vec3 albedo = ALBEDO;
	vec3 shine = glint + col * (0.09 * cliff * (1.0 - beyond));  // slopes in shadow stay readable
	float spec = 0.35;
	// The rim cliff takes the fog of the map border, without lines of its own.
	fog_apply(clamp(p, vec2(0.0), map_size), !rim, albedo, shine, spec);
	if (!rim) {
		rings_apply(p, albedo, shine, spec);  // rim is fixed per material, no per-pixel branch
	}
	ALBEDO = albedo;
	SPECULAR = spec;
	EMISSION = shine;
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
}
