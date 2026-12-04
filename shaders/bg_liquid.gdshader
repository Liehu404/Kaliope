// 液化背景：参考效果的噪声液化做法，色板换成 5 档任意颜色（全局参数 pal0..pal4）。
// 在液化底色上叠斜条纹、半调网点、随拍点的亮度脉冲，让背景像一张会动的印刷海报。
shader_type canvas_item;

#include "res://shaders/noise.gdshaderinc"

global uniform vec3 pal0;
global uniform vec3 pal1;
global uniform vec3 pal2;
global uniform vec3 pal3;
global uniform vec3 pal4;
global uniform vec3 accent;
global uniform float g_beat;
global uniform float g_energy;

uniform float T = 0.0;
uniform float scale = 2.6;
uniform float warp = 1.15;
uniform float edge = 0.20;
uniform float speed = 1.0;
uniform float stripe_amt = 0.16;
uniform float dot_amt = 0.55;
uniform vec2 aspect = vec2(1.7778, 1.0);

void fragment() {
	vec2 uv = vec2(UV.x, 1.0 - UV.y);
	vec2 p = vec2(uv.x * aspect.x, uv.y) * scale * vec2(1.0, 0.8);
	float t = T * 0.055 * speed;
	float qy;
	float f = liquid_field(p, t, warp, qy);

	vec3 c = ramp5(f, pal0, pal1, pal2, pal3, pal4, edge);
	c *= 0.96 + 0.10 * qy;

	// 斜条纹：只压在中间亮度带上，随拍点推进
	float diag = (uv.x * aspect.x + uv.y) * 9.0 - T * 0.4 - g_beat * 0.35;
	float sband = smoothstep(0.35, 0.65, f) * (1.0 - smoothstep(0.65, 0.85, f));
	float st = smoothstep(0.42, 0.58, abs(fract(diag) - 0.5) * 2.0);
	c = mix(c, mix(c, pal4, 0.55), st * sband * stripe_amt * 3.0);

	// 半调网点：暗部上的墨点，靠近屏幕边缘更密
	vec2 frag = FRAGCOORD.xy;
	float edge_k = smoothstep(0.25, 0.85, length(uv - 0.5) * 1.5);
	float cover = clamp(smoothstep(0.55, 0.95, f) * 0.6 + edge_k * 0.55, 0.0, 1.0);
	float dots = halftone_dots(frag, 11.0, cover);
	c = mix(c, pal0, dots * dot_amt);

	// 细颗粒，和后处理的颗粒叠加后更像印刷纸
	float g = (hash21(frag + vec2(fract(T) * 61.7)) - 0.5) * 0.035;
	c += vec3(g);

	// 拍点脉冲与队伍能量
	c += accent * g_beat * 0.05;
	c = mix(c, c * 1.18, g_energy * 0.5);
	COLOR = vec4(clamp(c, 0.0, 1.0), 1.0);
}
