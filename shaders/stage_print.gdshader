// The opaque scene is printed before transparent effects and the interface.
shader_type spatial;
render_mode unshaded, fog_disabled, depth_test_disabled, depth_draw_never, cull_disabled, shadows_disabled;

uniform sampler2D opaque_color : hint_screen_texture, filter_nearest, repeat_disable;
uniform sampler2D scene_depth : hint_depth_texture, filter_nearest, repeat_disable;
uniform sampler2D scene_surface : hint_normal_roughness_texture, filter_nearest, repeat_disable;
uniform vec4 ink_color : source_color = vec4(0.116, 0.096, 0.174, 1.0);
uniform float line_pixels = 1.43;
uniform float depth_threshold = 0.030;
uniform float normal_threshold = 0.39;
uniform float saturation = 1.19;
uniform float shadow_level = 0.15;
uniform float solid_ink_level = 0.011;
uniform float dot_pitch = 5.35;
uniform float exposure = 0.90;

float view_depth(float d, vec2 uv, mat4 inv_projection) {
	vec4 v = inv_projection * vec4(uv * 2.0 - 1.0, d, 1.0);
	return -v.z / v.w;
}

vec3 print_grade(vec3 rgb) {
	vec3 color = sqrt(max(rgb, vec3(0.0)));
	float value = dot(color, vec3(0.2126, 0.7152, 0.0722));
	vec3 chroma = color - value;
	float peak = max(chroma.r, max(chroma.g, chroma.b));
	float trough = min(chroma.r, min(chroma.g, chroma.b));
	float warm_highlight = max(value - 0.72, 0.0);
	float compressed = value - warm_highlight + warm_highlight / (1.0 + 1.8 * warm_highlight);
	float midtone = smoothstep(0.06, 0.30, value) * (1.0 - smoothstep(0.80, 1.03, value));
	float gain = 1.0 + (saturation - 1.0) * (0.52 + 0.85 * midtone)
		* (1.0 - 0.55 * smoothstep(0.26, 0.70, peak - trough));
	// Keep whites warm without clipping saturated surfaces one channel at a time.
	gain = min(gain, min((1.0 - min(compressed, 0.999)) / max(0.001, peak),
		compressed / max(0.001, -trough)));
	color = vec3(compressed) + chroma * max(0.0, gain);
	color += vec3(0.009, 0.012, 0.027) * (1.0 - smoothstep(0.15, 0.55, value));
	color *= mix(vec3(1.0), vec3(1.015, 1.002, 0.976), smoothstep(0.45, 0.85, value));
	return color * color;
}

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

void fragment() {
	vec2 uv = SCREEN_UV;
	float foreground = texture(scene_depth, uv).r;
	vec3 base = texture(opaque_color, uv).rgb;
	ALBEDO = base;
	EMISSION = vec3(0.0);
	ALPHA = 1.0;
	if (foreground > 0.000001) {
		vec3 src = base * exposure;
		float near_z = view_depth(foreground, uv, INV_PROJECTION_MATRIX);
		vec3 normal = normalize(texture(scene_surface, uv).xyz * 2.0 - 1.0);
		vec2 pixel = line_pixels / VIEWPORT_SIZE;
		vec2 dirs[4] = {vec2(1.0, 0.0), vec2(-1.0, 0.0), vec2(0.0, 1.0), vec2(0.0, -1.0)};
		float outline = 0.0;
		float support = 0.0;
		for (int i = 0; i < 4; i++) {
			vec2 neighbor = uv + dirs[i] * pixel;
			float neighbor_depth = texture(scene_depth, neighbor).r;
			float silhouette = 1.0;
			float fold = 0.0;
			if (neighbor_depth > 0.000001) {
				float depth_gap = (view_depth(neighbor_depth, neighbor, INV_PROJECTION_MATRIX) - near_z)
					/ max(near_z, 0.001);
				silhouette = smoothstep(depth_threshold, depth_threshold * 1.65, depth_gap);
				vec3 neighbor_normal = normalize(texture(scene_surface, neighbor).xyz * 2.0 - 1.0);
				fold = smoothstep(normal_threshold, normal_threshold * 1.45, 1.0 - dot(normal, neighbor_normal));
				fold *= 1.0 - smoothstep(depth_threshold * 0.5, depth_threshold * 1.5, abs(depth_gap));
			}
			outline = max(outline, max(silhouette, fold * 0.82));
			support += silhouette * 0.26 + fold * 0.12;
		}
		outline = mix(outline, min(0.80, support), 0.54 * smoothstep(7.5, 23.0, near_z));

		vec3 graded = print_grade(src);
		float luma = dot(src, vec3(0.2126, 0.7152, 0.0722));
		float shade = clamp((shadow_level - luma) / (shadow_level - solid_ink_level), 0.0, 1.0);
		vec2 grid = vec2(FRAGCOORD.x - FRAGCOORD.y, FRAGCOORD.x + FRAGCOORD.y) * 0.70710678 / dot_pitch;
		float radius = sqrt(shade) * 0.57;
		float feather = 0.50 / dot_pitch;
		float pattern = 1.0 - smoothstep(radius - feather, radius + feather, length(fract(grid) - 0.5));
		float print_amount = smoothstep(0.035, 0.32, shade) * pattern;
		float print_density = mix(0.58, 0.39, smoothstep(8.0, 23.0, near_z));
		graded = mix(graded, mix(graded * 0.50, ink_color.rgb, 0.19), print_amount * print_density);
		graded = mix(graded, ink_color.rgb, (1.0 - smoothstep(0.0, solid_ink_level, luma)) * 0.53);
		vec3 stroke = mix(ink_color.rgb, graded * 0.34, 0.37);
		ALBEDO = clamp(mix(graded, stroke, outline * 0.96), vec3(0.0), vec3(1.0));
		EMISSION = max(src - vec3(1.0), vec3(0.0)) * 0.42 * (1.0 - outline);
	}
}
