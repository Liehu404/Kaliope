// 共用噪声与调色函数。液化做法来自参考效果：先用两张噪声场扭曲坐标，再采样一次 fBm。
float hash21(vec2 p) {
	float n = sin(p.x * 127.1 + p.y * 311.7) * 43758.5453123;
	return n - floor(n);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = p - i;
	vec2 w = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), w.x),
			mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), w.x), w.y);
}

float fbm4(vec2 p) {
	float v = 0.0;
	float w = 0.5;
	for (int i = 0; i < 4; i++) {
		v += w * vnoise(p);
		p = p * 2.0 + vec2(1.7, 4.1);
		w *= 0.5;
	}
	return v;
}

// 扭曲后的 fBm。qy 另外输出，用来做轻微明暗。
vec2 liquid_coordinates(vec2 p, float t, float warp, out float qy) {
	float qx = fbm4(p + vec2(t, t));
	qy = fbm4(p + vec2(3.1, 7.7) - vec2(0.8 * t, 0.8 * t));
	vec2 w = warp * (vec2(qx, qy) - 0.5);
	return p + w + vec2(0.0, 0.3 * t);
}

float liquid_field(vec2 p, float t, float warp, out float qy) {
	return fbm4(liquid_coordinates(p, t, warp, qy));
}

// 五档色板按阈值逐档混色，过渡半宽 e 越大越模糊。c4 最亮，c0 最暗。
vec3 ramp5(float f, vec3 c0, vec3 c1, vec3 c2, vec3 c3, vec3 c4, float e) {
	vec3 c = c4;
	c = mix(c, c3, smoothstep(0.20 - e, 0.20 + e, f));
	c = mix(c, c2, smoothstep(0.42 - e, 0.42 + e, f));
	c = mix(c, c1, smoothstep(0.63 - e, 0.63 + e, f));
	c = mix(c, c0, smoothstep(0.84 - e, 0.84 + e, f));
	return c;
}

vec3 s2l(vec3 c) {
	return mix(pow((c + 0.055) / 1.055, vec3(2.4)), c / 12.92, lessThan(c, vec3(0.04045)));
}

// 4x4 Bayer 抖动阈值，用于半透明物体的镂空。
float bayer4(vec2 p) {
	ivec2 q = ivec2(mod(p, 4.0));
	int idx = q.x + q.y * 4;
	float m[16] = float[16](0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0, 3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);
	return (m[idx] + 0.5) / 16.0;
}

// 半调网点：返回 0..1 的墨点遮罩。cover 是覆盖率，size 是网点间距（像素）。
float halftone_dots(vec2 frag, float size, float cover) {
	vec2 r = vec2(frag.x + frag.y, frag.x - frag.y) * 0.70710678 / size;
	vec2 f = fract(r) - 0.5;
	float rad = sqrt(clamp(cover, 0.0, 1.0)) * 0.72;
	return 1.0 - smoothstep(rad - 0.12, rad + 0.12, length(f));
}
