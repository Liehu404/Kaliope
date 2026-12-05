// 舞台物体的主材质：乐手身体、乐器。光照在 stage_light.gdshaderinc。
shader_type spatial;
render_mode unshaded, cull_back;

#include "res://shaders/stage_light.gdshaderinc"

instance uniform float strap_fit = 0.0;
instance uniform vec3 strap_offset = vec3(0.0);
varying float strap;
varying vec3 v_world;

void vertex() {
	// Only the two strapped instruments have a tall band inside this local region.
	float strap_column = strap_fit * (1.0 - smoothstep(0.20, 0.31, VERTEX.x));
	strap = strap_column * smoothstep(0.95, 1.16, VERTEX.y);
	// Keep the middle clear of the chest as the pin and shoulder stay attached.
	float chest_clearance = smoothstep(0.97, 1.07, VERTEX.y) * (1.0 - smoothstep(1.13, 1.26, VERTEX.y));
	VERTEX += strap * (vec3(0.133, -0.054, -0.196) + strap_offset);
	VERTEX.z += strap_column * chest_clearance * 0.061;
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 N = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec3 V = normalize(INV_VIEW_MATRIX[3].xyz - v_world);
	vec3 lit = shade(v_world, N, V);
	ALBEDO = mix(lit, vec3(0.064, 0.042, 0.026) * (0.65 + 0.4 * N.y), strap * 0.92);
}
