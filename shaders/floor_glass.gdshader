// 舞台地面：一块会发光的深色玻璃圆台。边缘按到舞台中心的距离渐隐，不存在地平线，
// 背景画风直接从圆台外透出来，所以地面和背景是同一块画布。
// 台面有四层：色板渐变的底，随拍扩散的同心环，每位乐手脚下的一圈光池，以及起音时从乐手位置散开的涟漪。
// 倒影由乐手和乐器材质的 next_pass（stage_mirror.gdshader）画在这层玻璃之下。
shader_type spatial;
render_mode unshaded, blend_mix, cull_back, depth_draw_never;

#include "res://shaders/noise.gdshaderinc"

global uniform vec3 pal0;
global uniform vec3 pal1;
global uniform vec3 pal2;
global uniform vec3 pal3;
global uniform vec3 pal4;
global uniform vec3 accent;
global uniform float g_beat;
global uniform float g_beatp;
global uniform float g_energy;

uniform vec2 center = vec2(-0.2, -0.3);
uniform float radius = 9.0;
uniform float ring_gap = 1.6;
// 每位乐手：xz 位置，z 分量用 w 传能量。xyz = (x, z, 能量)，w = 是否领奏。
uniform vec4 spots[4];
uniform vec4 spot_col[4];
// 涟漪：xy = 世界 xz，z = 经过秒数，w = 力度。
uniform vec4 ripples[6];
uniform vec4 ripple_col[6];

varying vec3 v_world;

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 q = v_world.xz - center;
	float r = length(q);
	float edge = 1.0 - smoothstep(radius * 0.52, radius, r);
	edge *= edge;

	// 底：玻璃的深色渐变，中心略亮，带缓慢流动的噪声。
	float n = fbm4(v_world.xz * 0.22 + vec2(g_beatp * 0.02, 0.0));
	vec3 col = mix(pal0, pal1, 0.55 + 0.35 * (1.0 - smoothstep(0.0, radius * 0.9, r)));
	col += pal2 * (0.10 + 0.14 * n) * (1.0 - smoothstep(0.0, radius, r));

	// 同心环，随拍从中心向外扩散，越远越淡。
	float wave = abs(fract((r - g_beatp * ring_gap) / ring_gap) - 0.5) * 2.0;
	float line = smoothstep(0.90, 1.0, wave) * (0.20 + 0.20 * g_beat) * smoothstep(radius * 0.9, 1.5, r);
	col += pal3 * line;

	// 细网格，只在台中间可见。
	vec2 cell = abs(fract(v_world.xz * 0.5) - 0.5) * 2.0;
	col += pal2 * smoothstep(0.972, 1.0, max(cell.x, cell.y)) * 0.12 * (1.0 - smoothstep(2.0, radius * 0.8, r));

	// 乐手光池。
	float pool = 0.0;
	for (int i = 0; i < 4; i++) {
		vec4 s = spots[i];
		float d = length(v_world.xz - s.xy);
		float k = exp(-d * d / (0.9 + 0.5 * s.w));
		float ring = exp(-pow((d - (0.95 + 0.25 * s.z)) / 0.07, 2.0)) * (0.35 + 0.65 * s.z);
		vec3 c = spot_col[i].rgb;
		col += c * (k * (0.20 + 0.55 * s.z + 0.35 * s.w) + ring * 0.55);
		pool += k;
	}

	// 起音涟漪。
	float glow = 0.0;
	for (int i = 0; i < 6; i++) {
		vec4 rp = ripples[i];
		if (rp.w <= 0.0) {
			continue;
		}
		float d = length(v_world.xz - rp.xy);
		float front = rp.z * 3.4;
		float ring = exp(-pow((d - front) / (0.10 + rp.z * 0.12), 2.0)) * exp(-rp.z * 1.5) * rp.w;
		col += ripple_col[i].rgb * ring * 1.15;
		glow += ring;
	}

	// 玻璃的掠射反光：视线越贴地越亮，把背景的暖光映进来。
	vec3 view = normalize(INV_VIEW_MATRIX[3].xyz - v_world);
	float fres = pow(1.0 - clamp(view.y, 0.0, 1.0), 3.0);
	col += mix(pal2, pal3, 0.5) * fres * 0.34 * edge;

	ALBEDO = col;
	// 中心最实，边缘淡出，倒影和背景都能透出来。
	ALPHA = clamp(edge * (0.58 + 0.30 * (1.0 - smoothstep(0.0, radius * 0.7, r))) + glow * 0.2 + pool * 0.05 * edge, 0.0, 1.0);
}
