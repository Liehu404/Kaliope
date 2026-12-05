// 三种画风共用的输入与函数。画面由全屏 canvas_item 着色器绘制，
// 色板取全局 pal0..pal4 和 accent，三种画风之间切换时色彩始终一致。
//
// 坐标约定：P 空间。原点在屏幕左下，y 向上，屏幕高度为 1，宽度为 aspect.x。
// 命中点、乐手位置都用 P 空间，不需要在各个着色器里再换算宽高比。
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
// 转场进度。0 不可见，1 完全显示，中间用噪声边界液化推进。
uniform float reveal : hint_range(0.0, 1.0) = 1.0;
uniform vec2 aspect = vec2(1.7778, 1.0);
// 视觉重心（P 空间）。演奏时移到左侧，右侧留给总谱。
uniform vec2 focus = vec2(0.89, 0.5);
uniform vec2 cam = vec2(0.0);
uniform float zoom = 1.0;
uniform float impact = 0.0;
uniform float bass_gain : hint_range(0.0, 2.0) = 1.0;
// 16 个对数频段，来自 Bed 总线的频谱分析。
uniform float bands[16];
// xy 为命中点，z 为命中后经过的秒数，w 为力度。
uniform vec4 strikes[4];
// 四位乐手的光点。xy 为位置，z 为起音能量，w 为是否领奏。
uniform vec4 perf[4];
// 乐手颜色（线性空间）。
uniform vec4 perf_col[4];
// 十条演奏轨的状态：x 为起音力度，y 为距上次起音的秒数，z 为起音处的横坐标。颜色为线性空间。
uniform vec4 trk[10];
uniform vec4 trk_col[10];

// 全局色板以线性空间保存，2D 画布直接显示 sRGB，所以输出前转换。
vec3 to_srgb(vec3 c) {
	c = clamp(c, vec3(0.0), vec3(1.0));
	return mix(1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, c * 12.92, lessThan(c, vec3(0.0031308)));
}

// 高光柔和收口：0.8 以下原样输出，之后平滑逼近 1.0，不会硬切成纯白。
vec3 soft(vec3 c) {
	vec3 over = max(c - 0.8, vec3(0.0));
	return min(c, vec3(0.8)) + 0.2 * (vec3(1.0) - exp(-over / 0.2));
}

// 轻微抖动，避免大面积渐变出现色带。
vec3 dither(vec2 frag) {
	return vec3(hash21(frag + vec2(fract(T) * 91.7, fract(T * 1.7) * 53.1)) - 0.5) / 255.0 * 1.5;
}

// 镜头：缩放、漂移和震动都作用在同一个 P 上。
vec2 view_p(vec2 uv) {
	vec2 v = (uv - 0.5) / zoom + 0.5 + cam;
	return v * aspect;
}

// 十六段频谱沿 x 方向平滑插值，x 取 0..1。
float band_at(float x) {
	float i = clamp(x, 0.0, 0.9999) * 15.0;
	int a = int(i);
	float f = fract(i);
	return mix(bands[a], bands[min(a + 1, 15)], f * f * (3.0 - 2.0 * f));
}

float bass_level() {
	return clamp((bands[0] + bands[1] + bands[2] * 0.7 + bands[3] * 0.4) / 3.1 * bass_gain, 0.0, 1.5);
}

float mid_level() {
	return (bands[5] + bands[6] + bands[7] + bands[8]) * 0.25;
}

float high_level() {
	return (bands[11] + bands[12] + bands[13] + bands[14]) * 0.25;
}

// 色板从暗到亮连续混色。h 取 0..1。
vec3 ramp(float h) {
	h = clamp(h, 0.0, 1.0);
	vec3 c = mix(pal0, pal1, smoothstep(0.0, 0.38, h));
	c = mix(c, pal2, smoothstep(0.26, 0.64, h));
	c = mix(c, pal3, smoothstep(0.54, 0.90, h));
	c = mix(c, pal4, smoothstep(0.86, 1.10, h));
	return c;
}

// 液化转场。x 为透明度，y 为边界上的亮边。
vec2 reveal_edge(vec2 uv) {
	float n = fbm4(uv * aspect * 2.4 + vec2(4.3, 1.7)) * 0.94;
	float x = reveal * 1.26 - 0.13;
	float a = smoothstep(n - 0.09, n + 0.09, x);
	float rim = exp(-pow((x - n) / 0.05, 2.0)) * smoothstep(0.0, 0.08, reveal) * (1.0 - smoothstep(0.92, 1.0, reveal));
	return vec2(a, rim);
}

// 一次命中产生的扩散波前。x 为环形强度，y 为内部余波。
vec2 strike_wave(vec4 s, vec2 P, float speed) {
	if (s.w <= 0.0) {
		return vec2(0.0);
	}
	float d = length(P - s.xy);
	float front = s.z * speed;
	float ring = exp(-pow((d - front) / (0.03 + s.z * 0.045), 2.0)) * exp(-s.z * 1.9) * s.w;
	float wake = exp(-pow((d - front * 0.55) / 0.10, 2.0)) * exp(-s.z * 2.6) * s.w;
	return vec2(ring, wake);
}

// 所有命中叠加成的位移场，用来把画面坐标推开，产生液化。
vec2 strike_push(vec2 P, float speed, float amount) {
	vec2 push = vec2(0.0);
	for (int i = 0; i < 4; i++) {
		vec4 s = strikes[i];
		if (s.w <= 0.0) {
			continue;
		}
		vec2 d = P - s.xy;
		float r = length(d) + 1e-4;
		float front = s.z * speed;
		float w = exp(-pow((r - front) / 0.09, 2.0)) * exp(-s.z * 2.0) * s.w;
		push += d / r * w * sin((r - front) * 38.0) * amount;
	}
	return push;
}
