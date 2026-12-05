// 极光丝带：十条演奏轨是十条横穿画面的丝带。频谱托起丝带，起音在丝带上传出涟漪。
// 背景是极光幕和景深虚化的光斑，远处的丝带用更宽的高斯边缘表现失焦。
shader_type canvas_item;

#include "res://shaders/look_common.gdshaderinc"

// 一层虚化光斑。每个格子最多一个圆盘，向上漂移，边缘略亮像镜头里的失焦光斑。
vec3 bokeh_layer(vec2 P, float scale, float seed, float speed, float blur, float amount, float mid) {
	vec2 p = P * scale + vec2(seed * 7.3, -T * speed);
	vec2 id = floor(p);
	vec2 f = fract(p);
	float h1 = hash21(id + seed);
	float h2 = hash21(id * 1.7 + seed + 3.1);
	float h3 = hash21(id * 2.3 + seed + 8.7);
	if (h1 < 0.58) {
		return vec3(0.0);
	}
	vec2 c = vec2(0.25 + 0.5 * h2, 0.25 + 0.5 * h3);
	float r = 0.16 + 0.16 * hash21(id + 19.0);
	float d = length(f - c);
	float disc = smoothstep(r, r * (1.0 - blur), d);
	float rim = exp(-pow((d - r * 0.92) / (r * 0.12), 2.0)) * 0.55;
	vec3 tone = mix(pal3, accent, step(0.9, h2) * 0.8);
	tone = mix(tone, pal2 * 1.6, step(h3, 0.35));
	float twinkle = 0.65 + 0.35 * sin(T * (0.6 + h2) + h1 * 20.0);
	return tone * (disc * 0.28 + rim * 0.5) * twinkle * amount * (0.6 + mid * 1.4);
}

void fragment() {
	vec2 uvp = vec2(UV.x, 1.0 - UV.y);
	vec2 P = view_p(uvp);
	float t = T * 0.07;
	float bass = bass_level();
	float mid = mid_level();
	float high = high_level();

	// 深色底和纵向渐变。
	vec3 col = mix(pal0, pal1, smoothstep(0.0, 1.0, uvp.y * 0.9 + 0.12));
	col = mix(col, pal0, smoothstep(0.55, 1.15, length(uvp - vec2(0.5, 0.45))) * 0.7);

	// 极光幕：纵向光柱，随中频变亮，随低频起伏。
	float sway = fbm4(vec2(P.x * 0.9 + 3.0, t * 1.4));
	float curtain = smoothstep(0.30, 0.78, sway);
	float rays = fbm4(vec2(P.x * 4.5 + sway * 2.0, P.y * 0.35 - t * 2.0));
	float height = smoothstep(0.0, 0.85, uvp.y) * (1.0 - smoothstep(0.85, 1.15, uvp.y));
	float aur = curtain * pow(rays, 1.6) * height * (0.55 + mid * 1.5 + bass * 0.5);
	col += mix(pal2, pal3, rays) * aur * 0.95;

	// 景深光斑，远近三层。
	col += bokeh_layer(P, 3.2, 1.0, 0.020 + bass * 0.04, 0.55, 0.9, mid);
	col += bokeh_layer(P, 5.8, 2.0, 0.035, 0.40, 0.7, mid);
	col += bokeh_layer(P, 9.5, 3.0, 0.055, 0.25, 0.5, mid);

	// 丝带。每条三根并行细丝，扭转处收窄。
	vec3 acc = vec3(0.0);
	for (int i = 0; i < 10; i++) {
		float fi = float(i);
		vec4 tk = trk[i];
		float depth = fract(fi * 0.382 + 0.1);
		float amp = (0.07 + 0.05 * depth) * (1.0 + 1.5 * bass);
		float spd = 0.20 + 0.13 * depth;
		float yc = focus.y + (depth - 0.5) * 0.56 + sin(fi * 1.7) * 0.05;
		float xs = P.x * (1.5 + 0.25 * sin(fi * 2.3));
		float xn = clamp(P.x / aspect.x, 0.0, 1.0);
		float swell = (band_at(xn) - 0.22) * 0.20 * (0.5 + depth);
		float hit = tk.x * exp(-tk.y * 2.0);
		float dx = P.x - tk.z;
		float ripple = hit * exp(-pow((abs(dx) - tk.y * 0.9) / 0.14, 2.0)) * 0.20 * sin(abs(dx) * 30.0 - tk.y * 18.0);
		vec3 c = mix(trk_col[i].rgb, pal3, 0.40);
		float blur = abs(depth - 0.55) * 0.030;
		for (int k = 0; k < 3; k++) {
			float fk = float(k) - 1.0;
			float ph = fi * 0.9 + fk * 0.34;
			float y = yc + amp * sin(xs * 2.0 - T * spd + ph) + amp * 0.55 * sin(xs * 3.9 + T * spd * 0.7 + fi * 2.1 + fk * 0.5);
			y += swell + ripple + fk * 0.012 * (1.0 + sin(xs * 1.3 + fi));
			float tw = 0.5 + 0.5 * sin(xs * 2.7 + T * 0.3 + fi * 1.3 + fk * 0.9);
			float w = 0.0022 + 0.0085 * tw * tw + 0.010 * hit;
			float we = sqrt(w * w + blur * blur);
			float dy = P.y - y;
			float core = exp(-pow(dy / we, 2.0)) * (w / we);
			float side = clamp(dy / we, -1.0, 1.0);
			float shade = 0.70 + 0.30 * side * (tw * 2.0 - 1.0);
			acc += c * core * shade * (0.55 + 2.2 * hit);
			acc += c * exp(-abs(dy) / (0.045 + blur * 2.0)) * 0.014 * (0.6 + hit * 3.0);
		}
	}
	col += acc;

	// 乐手：丝带上的发光光斑，大而柔，像镜头前的失焦光源。
	for (int i = 0; i < 4; i++) {
		vec2 dd = P - perf[i].xy;
		float en = perf[i].z;
		float d = length(dd);
		float r = 0.045 + 0.028 * en + 0.010 * perf[i].w;
		float disc = smoothstep(r, r * 0.55, d);
		float rim = exp(-pow((d - r * 0.95) / (r * 0.16), 2.0));
		float halo = exp(-d / (r * 2.6)) * 0.35;
		vec3 pc = mix(perf_col[i].rgb, pal4, 0.25);
		col += pc * (disc * 0.34 + rim * 0.65 + halo * (0.4 + en)) * (0.7 + en);
	}

	for (int i = 0; i < 4; i++) {
		vec2 sw = strike_wave(strikes[i], P, 0.85);
		col += pal4 * sw.x * 0.26 + pal3 * sw.y * 0.14;
	}

	// 主拍：地平处的强调色细线。
	float baseline = 0.035 + 0.02 * g_beat;
	col += accent * exp(-pow((uvp.y - baseline) / 0.004, 2.0)) * (0.10 + g_beat * 0.35);

	col *= 1.0 + g_beat * 0.05 + g_energy * 0.06;
	col = soft(col);
	vec2 re = reveal_edge(uvp);
	col += pal4 * re.y * 0.9;
	COLOR = vec4(to_srgb(col) + dither(FRAGCOORD.xy), max(re.x, re.y * 0.6));
}
