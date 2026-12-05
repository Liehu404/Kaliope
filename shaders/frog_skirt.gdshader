shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

#include "res://shaders/noise.gdshaderinc"
#include "res://shaders/material_finish.gdshaderinc"

uniform vec4 fabric : source_color = vec4(0.53, 0.22, 0.34, 1.0);
uniform vec4 waistband : source_color = vec4(0.29, 0.12, 0.23, 1.0);
uniform vec4 binding : source_color = vec4(0.97, 0.65, 0.55, 1.0);
instance uniform vec4 role_tint : source_color = vec4(1.0);
instance uniform float flash = 0.0;

float seam(float y, float at, float width) {
	return 1.0 - smoothstep(width, width + fwidth(y), abs(y - at));
}

void fragment() {
	float waist = 1.0 - smoothstep(0.121, 0.135, UV.y);
	float hem = smoothstep(0.95, 0.977, UV.y);
	float pleat = 0.79 + 0.31 * pow(0.5 + 0.5 * cos(UV.x * 50.26548), 1.8);
	float yarn = vnoise(UV * vec2(224.0, 194.0));
	float yarn_strength = 1.0 - clamp(max(fwidth(UV.x) * 224.0, fwidth(UV.y) * 194.0), 0.0, 1.0);
	vec3 c = mix(fabric.rgb * pleat, waistband.rgb, max(waist, hem));
	float binding_mask = max(seam(UV.y, 0.123, 0.006), seam(UV.y, 0.943, 0.005));
	c = mix(c, binding.rgb, binding_mask * 0.88);
	c *= 1.0 + (yarn - 0.5) * yarn_strength * 0.12;
	ALBEDO = c;
	NORMAL = finish_normal(NORMAL, VERTEX, yarn, yarn_strength * 0.00016);
	ROUGHNESS = mix(0.84, 0.49, binding_mask);
	SPECULAR = mix(0.25, 0.39, binding_mask);
	EMISSION = role_tint.rgb * c * flash * 0.025;
}
