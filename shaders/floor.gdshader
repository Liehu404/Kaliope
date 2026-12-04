// 舞台地面：同心节拍环、斜条纹、地图视图的四个站位区。
shader_type spatial;
render_mode unshaded, cull_back, depth_draw_opaque;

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

uniform float T = 0.0;
uniform float map_mix : hint_range(0.0, 1.0) = 0.0;
uniform vec3 zone_a : source_color = vec3(1.0, 0.4, 0.2);
uniform vec3 zone_b : source_color = vec3(0.2, 0.4, 1.0);
uniform vec3 zone_c : source_color = vec3(0.1, 0.8, 0.5);
uniform vec3 zone_d : source_color = vec3(0.7, 0.35, 1.0);
uniform vec4 zone_lit = vec4(1.0);      // 每个区的亮度，没人站的区变暗
uniform vec2 map_half = vec2(7.0, 4.0);
varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = wpos.xz;
	float r = length(p - vec2(0.0, -1.5));
	// 地面底色：palette 里的暗两档，按距离渐变
	vec3 c = mix(pal0 * 1.6, pal1 * 0.75, smoothstep(0.0, 14.0, r));
	// 斜条纹
	float st = step(0.5, fract((p.x + p.y) * 0.45));
	c = mix(c, c * 1.18 + pal2 * 0.05, st * 0.55);
	// 节拍环：每拍从中心发出一圈，宽度随能量增加
	float ring_r = g_beatp * 11.0;
	float rw = 0.22 + g_energy * 0.18;
	float ring = (1.0 - smoothstep(0.0, rw, abs(r - ring_r))) * (1.0 - g_beatp);
	c = mix(c, accent, ring * 0.85);
	// 静态同心线
	float lines = step(0.94, fract(r * 0.5)) * 0.35;
	c = mix(c, pal4, lines * (1.0 - smoothstep(4.0, 16.0, r)));

	// 地图视图：地面分成 2x2 四个区，每区一种颜色
	vec2 m = p / map_half;
	vec3 zc = m.x < 0.0 ? (m.y < 0.0 ? zone_a : zone_c) : (m.y < 0.0 ? zone_b : zone_d);
	float lit = m.x < 0.0 ? (m.y < 0.0 ? zone_lit.x : zone_lit.z) : (m.y < 0.0 ? zone_lit.y : zone_lit.w);
	bool inside = abs(m.x) < 1.0 && abs(m.y) < 1.0;
	vec3 mapc = zc * (0.45 + 0.55 * lit);
	float border = max(step(0.97, abs(m.x)), step(0.97, abs(m.y)));
	float cross_line = max(step(abs(m.x), 0.012), step(abs(m.y), 0.02));
	mapc = mix(mapc, pal4, max(border, cross_line) * float(inside));
	float dm = halftone_dots(FRAGCOORD.xy, 9.0, 0.35 * (1.0 - lit));
	mapc = mix(mapc, pal0, dm * 0.6);
	c = mix(c, mapc, map_mix * float(inside));

	// 远处淡出到背景墨色
	c = mix(c, pal0, smoothstep(14.0, 34.0, length(p)));
	ALBEDO = clamp(c, 0.0, 1.0);
}
