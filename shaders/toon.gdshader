// 三渲二主着色器：4 档硬边明暗，阴影偏色并带半调网点，一条细边缘光。
// 光向来自全局参数 g_light，所以整个舞台只有一个光源方向，画面才像一张海报。
shader_type spatial;
render_mode unshaded, cull_back, depth_draw_opaque;

#include "res://shaders/noise.gdshaderinc"

global uniform vec3 g_light;
global uniform float g_beat;
global uniform vec3 pal0;
global uniform vec3 pal1;
global uniform vec3 pal2;
global uniform vec3 pal3;
global uniform vec3 pal4;
global uniform vec3 accent;

uniform int pal_idx = -1;                             // 0..4 取全局色板，5 取强调色，-1 用 base
uniform float boost = 1.0;

uniform vec4 base : source_color = vec4(1.0, 0.45, 0.2, 1.0);
uniform vec4 shade_tint : source_color = vec4(0.25, 0.08, 0.40, 1.0);
uniform vec4 flash_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float flash : hint_range(0.0, 1.0) = 0.0;
uniform float ghost : hint_range(0.0, 1.0) = 0.0;   // AI 乐手：用 Bayer 镂空成半透明剪影
uniform float pulse = 0.0;                            // 随拍点鼓起的幅度
uniform float dots_size = 7.0;
uniform float rim_amount : hint_range(0.0, 1.0) = 0.55;
uniform float stripes = 0.0;                          // >0 时在亮面叠斜条纹

varying vec3 wn;
varying vec3 lpos;

void vertex() {
	wn = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	lpos = VERTEX;
	VERTEX *= 1.0 + pulse * g_beat;
}

void fragment() {
	if (ghost > 0.0 && bayer4(FRAGCOORD.xy) < ghost) {
		discard;
	}
	vec3 n = normalize(wn);
	float d = dot(n, normalize(g_light));
	vec3 b = base.rgb;
	vec3 shade = shade_tint.rgb;
	if (pal_idx >= 0) {
		b = pal_idx == 0 ? pal0 : (pal_idx == 1 ? pal1 : (pal_idx == 2 ? pal2 : (pal_idx == 3 ? pal3 : (pal_idx == 4 ? pal4 : accent))));
		shade = mix(pal0, vec3(0.1, 0.0, 0.25), 0.35);
	}
	vec3 hi = mix(b, vec3(1.0), 0.30);
	vec3 mid = mix(b, shade, 0.30) * 0.88;
	vec3 sh = mix(b, shade, 0.65) * 0.52;

	vec3 col = b;
	col = mix(col, hi, step(0.58, d));
	col = mix(col, mid, 1.0 - step(0.08, d));
	col = mix(col, sh, 1.0 - step(-0.38, d));

	// 中间档里的半调网点：越靠近暗面，网点越大
	float cover = 1.0 - smoothstep(-0.38, 0.08, d);
	float dots = halftone_dots(FRAGCOORD.xy, dots_size, cover);
	float in_mid = step(-0.38, d) * (1.0 - step(0.08, d));
	col = mix(col, sh, dots * in_mid);

	if (stripes > 0.0) {
		float s = step(0.5, fract((lpos.x + lpos.y) * stripes));
		col = mix(col, hi, s * step(0.58, d) * 0.6);
	}

	float rim = 1.0 - clamp(dot(normalize(NORMAL), VIEW), 0.0, 1.0);
	col = mix(col, vec3(1.0), step(0.82, rim) * rim_amount);
	col = mix(col, flash_color.rgb, flash);
	ALBEDO = col * boost;
}
