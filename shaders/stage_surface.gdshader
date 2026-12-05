// 舞台物体的主材质：乐手身体、乐器。光照在 stage_light.gdshaderinc。
shader_type spatial;
render_mode unshaded, cull_back;

#include "res://shaders/stage_light.gdshaderinc"

varying vec3 v_world;

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 N = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec3 V = normalize(INV_VIEW_MATRIX[3].xyz - v_world);
	ALBEDO = shade(v_world, N, V);
}
