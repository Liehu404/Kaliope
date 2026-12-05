// 流体玻璃：整屏是一块被低频顶起的彩色流体，乐手是浮在表面的玻璃液滴。
// 两层域扭曲噪声做出流动，用有限差分取表面法线，打高光、菲涅尔边和轻微色散。
// 底部是一条随频谱起伏的液态地平线。
shader_type canvas_item;

#include "res://shaders/look_common.gdshaderinc"

uniform float swirl : hint_range(0.0, 2.0) = 1.0;

// 流体表面。返回颜色，h 输出归一化高度。
vec3 fluid(vec2 P, float t, float bass, float mid, out float h) {
	vec2 pp = P + strike_push(P, 0.9, 0.05);
	// 低频让流体沿重心鼓起，像一口呼吸。
	vec2 d = pp - focus;
	pp -= d * 0.07 * bass * exp(-dot(d, d) * 0.9);
	vec2 q = pp * 1.35;
	float qx = fbm4(q + vec2(t, t * 0.8));
	float qy = fbm4(q + vec2(3.1, 7.7) - vec2(t * 0.8, t * 0.6));
	vec2 w = (vec2(qx, qy) - 0.5) * (1.3 + bass * 1.1 + impact * 0.5) * swirl;
	vec2 base = q + w + vec2(0.0, 0.3 * t);
	float e = 0.025;
	float f = fbm4(base);
	float fx = fbm4(base + vec2(e, 0.0));
	float fy = fbm4(base + vec2(0.0, e));
	vec2 g = vec2(fx - f, fy - f) / e;
	vec3 n = normalize(vec3(-g * 0.55, 1.0));

	h = smoothstep(0.2, 0.8, f);
	// 色散：三个通道在色板上取略有错开的位置，高光边缘出现细小色差。
	float disp = 0.035 + 0.05 * length(g) * 0.3;
	vec3 col = vec3(ramp(h * 0.86 + disp).r, ramp(h * 0.86).g, ramp(h * 0.86 - disp).b);

	vec3 L = normalize(vec3(-0.5, 0.6, 0.62));
	float diff = dot(n, L) * 0.5 + 0.5;
	col *= 0.62 + 0.75 * diff;
	float spec = pow(max(dot(reflect(-L, n), vec3(0.0, 0.0, 1.0)), 0.0), 36.0);
	col += pal4 * spec * (0.30 + mid * 1.2);
	float fres = pow(1.0 - n.z, 2.2);
	col += pal3 * fres * (0.35 + bass * 0.5);
	return col;
}

void fragment() {
	vec2 uvp = vec2(UV.x, 1.0 - UV.y);
	vec2 P = view_p(uvp);
	float t = T * 0.05;
	float bass = bass_level();
	float mid = mid_level();
	float h;
	vec3 col = fluid(P, t, bass, mid, h);

	// 玻璃液滴：四个软球按场叠加，F > 1 的区域是球体。
	float F = 0.0;
	vec3 tint = vec3(0.0);
	vec2 grad = vec2(0.0);
	float heat = 0.0;
	for (int i = 0; i < 4; i++) {
		vec2 dd = P - perf[i].xy;
		float en = perf[i].z;
		float ang = atan(dd.y, dd.x);
		float wob = 1.0 + (0.07 + 0.10 * en) * sin(ang * 3.0 + T * 1.7 + float(i) * 2.0) + 0.05 * en * sin(ang * 5.0 - T * 2.6);
		float rad = (0.060 + 0.030 * en + 0.012 * perf[i].w) * wob;
		float r2 = dot(dd, dd) + 1e-5;
		float k = rad * rad / r2;
		F += k;
		tint += perf_col[i].rgb * k;
		grad += -2.0 * k * dd / r2;
		heat += en * k;
	}
	// 球体外的柔光，让球体之间有融合的暖意。
	vec3 tcol = tint / max(F, 1e-4);
	col += tcol * smoothstep(0.12, 0.95, F) * 0.30 * (1.0 - smoothstep(0.95, 1.1, F));

	float mask = smoothstep(0.93, 1.07, F);
	if (mask > 0.0) {
		float s = max(1.0 - 1.0 / F, 1e-3);
		float dz = 0.5 * 0.075 / sqrt(s) / (F * F);
		vec3 n = normalize(vec3(-grad * dz, 1.0));
		// 折射：球内看到的是被推开的流体。
		float h2;
		vec3 refr = fluid(P - n.xy * 0.07, t, bass, mid, h2);
		vec3 L = normalize(vec3(-0.5, 0.6, 0.62));
		float diff = dot(n, L) * 0.5 + 0.5;
		vec3 glass = refr * (0.62 + 0.5 * diff);
		glass = mix(glass, tcol * (0.55 + 0.45 * diff), 0.38);
		float spec = pow(max(dot(reflect(-L, n), vec3(0.0, 0.0, 1.0)), 0.0), 54.0);
		float fres = pow(1.0 - n.z, 2.6);
		glass += pal4 * spec * 1.1;
		glass += mix(pal3, tcol, 0.5) * fres * 0.85;
		// 起音时球心发亮，主奏的球带一点强调色。
		float core = exp(-pow(max(F - 1.0, 0.0) * 0.35, 2.0));
		glass += (tcol * 0.8 + accent * 0.3) * heat * 0.10 * core;
		col = mix(col, glass, mask);
	}

	// 命中产生的涟漪高光。
	for (int i = 0; i < 4; i++) {
		vec2 sw = strike_wave(strikes[i], P, 0.9);
		col += pal4 * sw.x * 0.34 + pal3 * sw.y * 0.20;
	}

	// 底部的液态频谱地平线。
	float lvl = band_at(clamp(uvp.x, 0.0, 1.0));
	float ridge = 0.045 + lvl * 0.20
		+ 0.016 * sin(P.x * 7.0 + T * 1.3) * (0.4 + bass)
		+ 0.010 * (fbm4(vec2(P.x * 3.0, T * 0.25)) - 0.5);
	float below = smoothstep(ridge + 0.010, ridge - 0.010, uvp.y);
	vec3 horizon = mix(pal1, pal3, 0.55) * (0.50 + 0.9 * smoothstep(0.0, ridge, uvp.y));
	col = mix(col, mix(col, horizon, 0.62), below);
	col += pal4 * exp(-pow((uvp.y - ridge) / 0.0055, 2.0)) * (0.4 + lvl * 0.7);

	col *= 1.0 + g_beat * 0.06 + g_energy * 0.05;
	col += accent * g_beat * 0.012;
	col = soft(col);
	vec2 re = reveal_edge(uvp);
	col += pal4 * re.y * 0.9;
	COLOR = vec4(to_srgb(col) + dither(FRAGCOORD.xy), max(re.x, re.y * 0.6));
}
