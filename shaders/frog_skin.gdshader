shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://shaders/noise.gdshaderinc"
#include "res://shaders/ink_wash.gdshaderinc"
#include "res://shaders/material_finish.gdshaderinc"
#include "res://shaders/print_lighting.gdshaderinc"

uniform sampler2D painted : source_color, filter_linear_mipmap, repeat_disable;
uniform int appearance = 1;
uniform bool face_surface = false;
global uniform float g_beat;

varying vec3 body_position;

void vertex() {
	body_position = VERTEX;
}

vec3 swatch(vec3 srgb) {
	return OUTPUT_IS_SRGB ? srgb : s2l(srgb);
}

float palette_weight(vec3 color, vec3 gold, vec3 endpoint) {
	vec3 direction = endpoint - gold;
	return clamp(dot(color - gold, direction) / dot(direction, direction), 0.0, 1.0);
}

float gaussian_field(vec2 p) {
	// Cross-shaped Gaussian kernel. Sample the already warped coordinates.
	vec2 e = vec2(0.145, 0.0);
	return fbm4(p) * 0.50
		+ (fbm4(p + e) + fbm4(p - e) + fbm4(p + e.yx) + fbm4(p - e.yx)) * 0.125;
}

vec3 liquid_color(vec3 p, float bib, float tips) {
	vec2 plane = vec2(p.x * 1.9 + p.z * 1.4, p.y * 1.7 - p.z * 0.75);
	float qy;
	vec2 uv = liquid_coordinates(plane, TIME * 0.135, 2.50, qy);
	float level = gaussian_field(uv);
	float pigment = clamp((level - 0.455) * 2.36 + 0.51, 0.0, 1.0);
	vec3 c = ramp5(pigment,
		swatch(vec3(0.12, 0.16, 0.38)), swatch(vec3(0.36, 0.31, 0.63)),
		swatch(vec3(0.22, 0.58, 0.68)), swatch(vec3(0.43, 0.73, 0.74)),
		swatch(vec3(0.69, 0.84, 0.81)), 0.095);
	float dust = vnoise(plane * 108.0 + vec2(p.z * 78.0, 0.0)) - 0.5;
	c *= 0.96 + qy * 0.12 + dust * 0.11;
	c = mix(c, swatch(vec3(0.65, 0.82, 0.86)), bib * 0.25);
	return mix(c, swatch(vec3(0.24, 0.30, 0.49)), tips * 0.55);
}

vec3 ink_color(vec3 p, float bib, float tips) {
	vec2 plane = vec2(p.x * 2.0 + p.z * 1.6, p.y * 2.25 - p.z * 0.8);
	float scatter;
	float flow = liquid_field(plane * 1.35 + vec2(6.2, 2.7), 0.0, 1.45, scatter);
	float dry = fbm4(plane * 9.5 + vec2(11.0, scatter * 2.1));
	float fiber = vnoise(vec2(plane.x * 8.0, plane.y * 114.0) + flow * 3.0);
	float density = flow * 0.90 + (0.62 - p.y) * 0.18 + (fiber - 0.5) * 0.048;
	float body = ink_body(density, 0.40 + bib * 0.092, dry, 0.74);
	vec3 paper = swatch(vec3(0.92, 0.89, 0.80)) * (0.93 + 0.12 * fiber);
	vec3 wash = mix(swatch(vec3(0.37, 0.43, 0.43)), swatch(vec3(0.14, 0.20, 0.23)),
		smoothstep(0.47, 0.68, density));
	vec3 c = mix(paper, wash, body);
	return mix(c, swatch(vec3(0.16, 0.22, 0.22)), tips * 0.84);
}

void fragment() {
	vec3 paint = texture(painted, UV).rgb;
	vec3 gold = swatch(vec3(237.0, 169.0, 56.0) / 255.0);
	float bib = face_surface ? 0.0 : palette_weight(paint, gold, swatch(vec3(234.0, 191.0, 126.0) / 255.0));
	float tips = face_surface ? 0.0 : palette_weight(paint, gold, swatch(vec3(92.0, 67.0, 32.0) / 255.0));
	vec3 color = paint;
	float roughness = 0.76;
	if (appearance == 1) {
		color = mix(swatch(vec3(0.89, 0.44, 0.60)), swatch(vec3(1.0, 0.77, 0.81)), bib);
		color = mix(color, swatch(vec3(0.48, 0.23, 0.33)), tips);
	} else if (appearance == 2) {
		color = liquid_color(body_position, bib, tips);
		roughness = 0.69;
		EMISSION = color * (0.032 + 0.024 * g_beat);
	} else if (appearance == 3) {
		color = ink_color(body_position, bib, tips);
		roughness = 0.88;
	}
	float detail = 0.0;
	if (face_surface && appearance != 0) {
		detail = smoothstep(0.027, 0.18, length(paint - gold));
		float value = dot(paint, vec3(0.2126, 0.7152, 0.0722));
		vec3 dark = swatch(appearance == 1 ? vec3(0.32, 0.11, 0.23) : vec3(0.10, 0.13, 0.20));
		vec3 pale = swatch(appearance == 1 ? vec3(1.0, 0.85, 0.82) : vec3(0.89, 0.93, 0.86));
		vec3 line = mix(dark, pale, smoothstep(0.07, 0.66, value));
		if (appearance != 3) {
			float iris = smoothstep(0.055, 0.18, paint.g - paint.r) * (1.0 - smoothstep(0.46, 0.62, value));
			line = mix(line, swatch(vec3(0.40, 0.65, 0.43)), iris * 0.82);
		}
		color = mix(color, line, detail);
	} else if (face_surface) {
		detail = smoothstep(0.03, 0.2, length(paint - gold));
	}

	vec3 p = body_position;
	vec2 surface = vec2(p.x + p.z * 0.74, p.y - p.z * 0.38);
	float pores = vnoise(surface * 167.0 + vec2(vnoise(p.xz * 70.0), p.z * 70.0));
	float mottle = fbm4(surface * 23.0 + vec2(0.0, p.z * 7.0));
	float micro = finish_filter(p, 167.0) * (1.0 - detail * 0.87);
	NORMAL = finish_normal(NORMAL, VERTEX, pores, micro * 0.00040);
	ALBEDO = color * (1.0 + (mottle - 0.49) * (1.0 - detail) * 0.15);
	METALLIC = 0.0;
	ROUGHNESS = clamp(roughness + (mottle - 0.48) * 0.15 + bib * 0.035 - detail * 0.13, 0.54, 0.96);
	SPECULAR = mix(0.22, 0.36, detail);
	SSS_STRENGTH = (appearance == 3 ? 0.0 : 0.09) * (1.0 - 0.88 * detail);
}


void light() {
	float cosine = dot(NORMAL, LIGHT);
	float incidence = max(cosine, 0.0);
	float wrap = appearance == 3 ? 0.40 : 0.61;
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * figure_diffuse(cosine, wrap) / PI;
	float half_dot = max(dot(NORMAL, normalize(LIGHT + VIEW)), 0.0);
	float wide_specular = pow(half_dot, mix(48.0, 14.0, ROUGHNESS));
	SPECULAR_LIGHT += LIGHT_COLOR * ATTENUATION * incidence * wide_specular * 0.17 / PI;
}
