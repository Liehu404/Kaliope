// 墨与光：暗底上的发光墨团。墨被低频顶开、被中频蚀出飞白，
// 起音时在乐手位置落下一滴，沿放射状纤维晕开。纸面有细密的纤维和颗粒。
shader_type canvas_item;

#include "res://shaders/look_common.gdshaderinc"
#include "res://shaders/ink_wash.gdshaderinc"
#include "res://shaders/ink_wavefront.gdshaderinc"

uniform bool on_stage = false;
uniform vec4 ink_projection = vec4(1.06, 15.0, -9.3, 9.0);

void fragment() {
	vec2 uvp = vec2(UV.x, 1.0 - UV.y);
	vec2 P = view_p(uvp);
	float t = T * 0.045;
	float bass = bass_level();
	float mid = mid_level();
	float high = high_level();

	// 纸面：暗靛色底，中心略亮，带横向纤维。
	float vig = 1.0 - smoothstep(0.25, 0.95, length((uvp - vec2(0.5, 0.52)) * vec2(1.25, 1.0)));
	vec3 col = mix(pal0, pal1, 0.30 + 0.55 * vig);
	float fiber = fbm4(vec2(P.x * 38.0, P.y * 2.6) + 4.0);
	col += (fiber - 0.5) * pal2 * 0.10;

	// 墨：先把坐标沿两张噪声场推开，再取一层 fBm，作为浓度。
	vec2 pp = P + strike_push(P, 0.8, 0.055);
	vec2 q = pp * 1.45;
	vec2 f1 = vec2(fbm4(q * 0.9 + vec2(t, 0.0)), fbm4(q * 0.9 + vec2(5.2, 1.3) - vec2(0.0, t)));
	q += (f1 - 0.5) * (1.5 + bass * 1.4 + impact * 0.5);
	float n = fbm4(q + vec2(0.0, -t));

	// 落墨：乐手位置的墨滴和命中的余波。
	float drops = 0.0;
	vec3 dcol = vec3(0.0);
	for (int i = 0; i < 4; i++) {
		vec2 dd = P - perf[i].xy;
		float en = perf[i].z;
		float r2 = dot(dd, dd);
		// 放射状纤维。用方向向量取样，避免 atan 在 ±π 处的接缝。
		vec2 dir = dd * inversesqrt(r2 + 1e-6);
		float fib = fbm4(dir * 2.2 + vec2(float(i) * 3.0, sqrt(r2) * 5.0 - T * 0.1));
		float spread = 0.010 + 0.040 * en + 0.006 * perf[i].w;
		float v = exp(-r2 / spread) * (0.55 + en) + exp(-r2 / (spread * 7.0)) * fib * (0.12 + 0.55 * en);
		drops += v;
		dcol += perf_col[i].rgb * v;
	}
	float wake = 0.0;
	for (int i = 0; i < 4; i++) {
		vec2 sw = strike_wave(strikes[i], P, 0.8);
		wake += sw.y * 0.5 + sw.x * 0.22;
	}

	float thr = 0.60 - bass * 0.10 - high * 0.03;
	float dens = n + drops * 0.55 + wake;
	float body = smoothstep(thr - 0.015, thr + 0.12, dens);

	// 飞白：边缘被高频噪声蚀出缺口，中频越强越碎。
	float dry = fbm4(q * 5.5 + 11.0);
	float rim = body * (1.0 - body) * 4.0;
	body = ink_body(dens, thr, dry, 0.55 + mid * 0.9);

	// 墨色：浓处偏深的 pal2，薄处偏亮的 pal3，墨滴带上轨道色。
	float thick = smoothstep(thr, thr + 0.30, dens);
	vec3 ink = mix(pal3, mix(pal2, pal1, 0.45), thick);
	ink = mix(ink, dcol / max(drops, 1e-3), clamp(drops * 0.40, 0.0, 0.50) * (0.4 + 0.6 * thick));
	// 背光：薄的地方透光更亮，浓处沉成深色，边缘有一圈亮边。
	float glow = pow(1.0 - thick, 2.0) * body;
	ink += pal4 * glow * 0.30;
	ink += pal3 * rim * 0.65;
	col = mix(col, ink, body);

	// 墨团外的散射，让浓墨周围有一层淡淡的光晕。
	col += pal2 * smoothstep(thr - 0.26, thr, dens) * (1.0 - body) * 0.40;

	// 墨滴的亮核，主奏的滴带一点强调色。
	for (int i = 0; i < 4; i++) {
		vec2 dd = P - perf[i].xy;
		float en = perf[i].z;
		float core = exp(-dot(dd, dd) / (0.0007 + 0.0016 * en));
		col += mix(pal4, accent, perf[i].w * 0.55) * core * (0.5 + en);
	}

	// 纸面颗粒和拍点的暖光。
	col += (hash21(FRAGCOORD.xy + vec2(fract(T) * 61.7)) - 0.5) * 0.030;
	col += accent * exp(-pow((length(P - focus) - g_beatp * 0.9) / 0.012, 2.0)) * (1.0 - g_beatp) * 0.06;
	if (on_stage) {
		// Spread the same wet ink and dry edges through backlit paper across the set.
		float lift = smoothstep(0.12, 0.49, uvp.y);
		float fibres = fbm4(vec2(P.x * 73.0, P.y * 5.0) + 8.0);
		float grain = fbm4(q * vec2(10.0, 38.0));
		float chisel = dens + (dry - 0.5) * 0.069 + (grain - 0.48) * 0.048;
		float dark = smoothstep(thr + 0.011, thr + 0.080, chisel);
		float bristle = smoothstep(0.49, 0.71, grain) * (1.0 - smoothstep(thr + 0.04, thr + 0.13, dens));
		float pool = clamp(dark * (1.0 - bristle * 0.82) + wake * 0.24, 0.0, 1.0);
		float fringe = exp(-pow((dens - thr - 0.031) / 0.052, 2.0));
		float ink_grain = vnoise(q * vec2(24.0, 42.0));
		pool = clamp(pool + fringe * (fibres - 0.41) * 0.41, 0.0, 1.0);
		vec3 paper = mix(vec3(0.115, 0.149, 0.18), vec3(0.76, 0.73, 0.65), lift);
		paper *= 0.71 + 0.31 * vig + (fibres - 0.5) * 0.22;
		vec3 charcoal = mix(vec3(0.011, 0.020, 0.033), vec3(0.077, 0.120, 0.156), 1.0 - thick);
		charcoal *= 0.90 + ink_grain * 0.26;
		col = mix(paper, charcoal, pool) + col * (0.15 + 0.08 * rim);
		col += mix(pal3, pal4, 0.37) * rim * (0.04 + 0.06 * impact);
	}
	col *= 1.0 + g_beat * 0.05 + g_energy * 0.05;
	col = soft(col);
	vec2 re = reveal_edge(uvp);
	if (on_stage && ink_wave.w > 0.0 && reveal < 0.999) {
		float longitude = (UV.x * 2.0 - 1.0) * ink_projection.x;
		vec2 deck = vec2(sin(longitude) * ink_projection.y,
			ink_projection.z + (1.0 - cos(longitude)) * ink_projection.y);
		vec3 wash = ink_front(deck - ink_wave.xy, uvp.y * ink_projection.w - 0.16);
		re = vec2(max(wash.x, wash.z * 0.74), wash.y * 0.31);
		col *= 1.0 - wash.z * 0.84;
	}
	col += pal4 * re.y * 0.9;
	COLOR = vec4(to_srgb(col) + dither(FRAGCOORD.xy), max(re.x, re.y * 0.6));
}
