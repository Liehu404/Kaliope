shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

#include "res://shaders/noise.gdshaderinc"
#include "res://shaders/material_finish.gdshaderinc"

uniform vec3 tint : source_color = vec3(0.75);
uniform float use_role : hint_range(0.0, 1.0) = 0.0;
uniform float roughness : hint_range(0.0, 1.0) = 0.48;
uniform float metallic : hint_range(0.0, 1.0) = 0.0;
uniform float coat : hint_range(0.0, 1.0) = 0.0;
uniform float emit = 0.0;
uniform int finish : hint_enum("Lacquer", "Wood", "Brushed metal", "Keys and binding", "Rubber", "Drumhead", "Cymbal") = 0;
uniform vec3 grain_axis = vec3(0.94, 0.34, 0.0);
instance uniform vec3 role_tint : source_color = vec3(0.6, 0.8, 1.0);
instance uniform float flash = 0.0;
instance uniform float strap_fit = 0.0;
instance uniform vec3 strap_offset = vec3(0.0);

varying vec3 material_position;
varying float strap;

void vertex() {
	material_position = VERTEX;
	float strap_column = strap_fit * (1.0 - smoothstep(0.20, 0.31, VERTEX.x));
	strap = strap_column * smoothstep(0.95, 1.16, VERTEX.y);
	float clearance = smoothstep(0.97, 1.07, VERTEX.y) * (1.0 - smoothstep(1.13, 1.26, VERTEX.y));
	VERTEX += strap * (vec3(0.133, -0.054, -0.196) + strap_offset);
	VERTEX.z += strap_column * clearance * 0.061;
}

void fragment() {
	vec3 p = material_position;
	vec2 plane = vec2(p.x + p.z * 0.73, p.y + p.z * 0.41);
	vec3 c = mix(tint, role_tint, use_role);
	float brushed = vnoise(plane * vec2(6.5, 235.0));
	float grain = vnoise(plane * 68.0);
	float strength = 0.00019;
	float r = roughness + (grain - 0.5) * 0.07;
	float m = metallic;

	if (finish == 1) {
		float along = dot(p, normalize(grain_axis));
		float across = dot(p, vec3(-grain_axis.y, grain_axis.x, 0.62));
		float warp = vnoise(vec2(along * 7.0, across * 14.0)) * 1.5;
		grain = vnoise(vec2(along * 8.0, across * 147.0 + warp));
		float figure = vnoise(vec2(along * 4.0, across * 34.0));
		c *= 0.72 + grain * 0.40 + figure * 0.24;
		r += (grain - 0.5) * 0.14;
		strength = 0.00042;
	} else if (finish == 2) {
		grain = brushed;
		c *= 0.88 + 0.17 * brushed;
		r += (brushed - 0.5) * 0.10;
		strength = 0.00017;
	} else if (finish == 4) {
		c *= 0.87 + grain * 0.22;
		strength = 0.00036;
	} else if (finish == 5) {
		float strike_area = 1.0 - smoothstep(0.026, 0.092, length(p.xz));
		float wear = strike_area * fbm4(plane * 48.0);
		c *= 1.0 - wear * 0.19 + (grain - 0.5) * 0.10;
		r += wear * 0.08;
		strength = 0.00029;
	} else if (finish == 6) {
		float radius = length(p.xz);
		float lathing = sin(radius * 1725.0) * finish_filter(p, 270.0);
		grain = brushed + lathing * 0.30;
		float patina = fbm4(p.xz * 31.0);
		c *= 0.74 + patina * 0.42 + lathing * 0.045;
		r += (patina - 0.5) * 0.16;
		strength = 0.00025;
	} else if (finish == 0) {
		c *= 0.95 + 0.10 * vnoise(plane * 31.0);
	}
	float leather = strap * 0.95;
	c = mix(c, vec3(0.047, 0.032, 0.024), leather);
	r = mix(r, 0.78, leather);
	m *= 1.0 - leather;
	NORMAL = finish_normal(NORMAL, VERTEX, grain, strength * finish_filter(p, 118.0));
	ALBEDO = c;
	ROUGHNESS = clamp(r, 0.16, 0.97);
	METALLIC = m;
	SPECULAR = 0.42;
	CLEARCOAT = coat * (1.0 - leather);
	CLEARCOAT_ROUGHNESS = max(ROUGHNESS * 0.74, 0.25);
	EMISSION = c * emit + role_tint * flash * (0.042 + 0.027 * emit);
}
