// Distance along the view axis of what the depth buffer holds at this pixel (both renderers).
float scene_distance(float depth, vec2 screen_uv, mat4 inverse_projection) {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec3 ndc = vec3(screen_uv, depth) * 2.0 - 1.0;
#else
	vec3 ndc = vec3(screen_uv * 2.0 - 1.0, depth);
#endif
	vec4 at = inverse_projection * vec4(ndc, 1.0);
	return -at.z / at.w;
}
