// 地面倒影。作为主材质的 next_pass 再画一遍同一个网格，只是在地面以下镜像，
// 越深越淡，叠在地面的玻璃上，就是乐手在光滑地板上的倒影。
shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never;

#include "res://shaders/stage_light.gdshaderinc"

uniform float strength = 0.30;
uniform float fade_rate = 1.6;
uniform vec2 center = vec2(-0.2, -0.3);
uniform float radius = 9.0;

varying vec3 v_world;
varying vec3 v_normal;

void vertex() {
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world = w;
	vec3 n = normalize(mat3(MODEL_MATRIX) * NORMAL);
	v_normal = vec3(n.x, -n.y, n.z);
	vec3 m = vec3(w.x, -w.y, w.z);
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(m, 1.0);
}

void fragment() {
	vec3 m = vec3(v_world.x, -v_world.y, v_world.z);
	vec3 V = normalize(INV_VIEW_MATRIX[3].xyz - m);
	vec3 col = shade(m, normalize(v_normal), V);
	ALBEDO = col;
	float disc = 1.0 - smoothstep(radius * 0.45, radius * 0.9, length(v_world.xz - center));
	float up = clamp(normalize(INV_VIEW_MATRIX[3].xyz - v_world).y, 0.0, 1.0);
	// 俯拍时视线接近垂直，镜像会和地上的光池叠成脏斑，所以随机位抬高而淡出。
	float view_fade = 1.0 - smoothstep(0.35, 0.85, up);
	ALPHA = strength * exp(-max(v_world.y, 0.0) * fade_rate) * disc * view_fade;
}
