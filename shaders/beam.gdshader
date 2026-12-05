// 舞台追光：从上方落向乐手的锥形光束。加色混合，边缘柔化，沿周向有缓慢流动的光纹，
// 随乐手起音增亮。颜色取乐手的轨道色。
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, fog_disabled;

global uniform vec3 pal4;
global uniform float g_beat;

uniform vec3 tint : source_color = vec3(0.6, 0.8, 1.0);
uniform float intensity = 0.4;
uniform float seed = 0.0;
// 锥体高度，用来把本地 y 换算成 0（顶端）到 1（地面）。
uniform float cone_height = 7.0;

varying float v_t;
varying float v_angle;

void vertex() {
	v_t = clamp(0.5 - VERTEX.y / cone_height, 0.0, 1.0);
	v_angle = atan(VERTEX.x, VERTEX.z);
}

void fragment() {
	float edge = pow(clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0), 1.6);
	float streak = 0.72 + 0.28 * sin(v_angle * 5.0 + TIME * 0.35 + seed) * sin(v_angle * 3.0 - TIME * 0.22 + seed * 1.7);
	float fade = pow(1.0 - v_t, 1.5) * 0.85 + smoothstep(0.82, 1.0, v_t) * 0.25;
	float a = edge * streak * fade * intensity * (1.0 + g_beat * 0.12);
	ALBEDO = mix(tint, pal4, 0.18) * a;
	ALPHA = clamp(a, 0.0, 1.0) * (1.0 - smoothstep(0.80, 0.985, v_t));
}
