// 舞台背景墙：和 bg_liquid 同一套液化做法，但是是 3D 的，挂在远处的大面片上，随相机移动产生视差。
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_opaque;

#include "res://shaders/noise.gdshaderinc"

global uniform vec3 pal0;
global uniform vec3 pal1;
global uniform vec3 pal2;
global uniform vec3 pal3;
global uniform vec3 pal4;
global uniform vec3 accent;
global uniform float g_beat;
global uniform float g_energy;

uniform float performing = 0.0;
uniform float impact = 0.0;
uniform float T = 0.0;
uniform float scale = 2.4;
uniform float warp = 1.2;
uniform float edge = 0.18;
uniform float stripe_amt = 0.16;
uniform float dot_amt = 0.55;
uniform vec2 aspect = vec2(1.7778, 1.0);

void fragment() {
	vec2 uv = UV;
	vec2 p = vec2(uv.x * aspect.x, uv.y) * scale * vec2(1.0, 0.8);
	float t = T * 0.055;
	float qy;
	float f = liquid_field(p, t, warp, qy);
	vec3 c = ramp5(f, pal0, pal1, pal2, pal3, pal4, edge);
	c *= 0.96 + 0.10 * qy;

	float diag = (uv.x * aspect.x + uv.y) * 9.0 - T * 0.4 - g_beat * 0.35;
	float sband = smoothstep(0.35, 0.65, f) * (1.0 - smoothstep(0.65, 0.85, f));
	float st = smoothstep(0.42, 0.58, abs(fract(diag) - 0.5) * 2.0);
	c = mix(c, mix(c, pal4, 0.55), st * sband * stripe_amt * 3.0);

	vec2 frag = FRAGCOORD.xy;
	float edge_k = smoothstep(0.25, 0.85, length(uv - 0.5) * 1.5);
	float cover = clamp(smoothstep(0.55, 0.95, f) * 0.6 + edge_k * 0.55, 0.0, 1.0);
	float dots = halftone_dots(frag, 11.0, cover);
	c = mix(c, pal0, dots * dot_amt);

	c += accent * g_beat * 0.05;
	c = mix(c, c * 1.18, g_energy * 0.5);
	// 等高线沿液化色块的边缘走；命中时一束亮墨从舞台右侧向外扩散。
	float iso = fract(f * 13.0);
	float contour = 1.0 - smoothstep(0.018, 0.018 + fwidth(f) * 18.0, min(iso, 1.0 - iso));
	float arc = length((uv - vec2(0.57, 0.58)) * aspect);
	float wave = 1.0 - smoothstep(0.002, 0.009, abs(arc - (1.0 - impact) * 0.79));
	vec3 live = mix(c, pal0, 0.46);
	live += pal4 * contour * (0.09 + 0.12 * g_energy) + accent * impact * wave * 0.62;
	ALBEDO = clamp(mix(c, live, performing), 0.0, 1.0);
}
