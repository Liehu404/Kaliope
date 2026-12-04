// 后处理：拍点色差、墨色暗角、四角半调网点、纸面颗粒、命中闪白。
shader_type canvas_item;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap, repeat_disable;

global uniform vec3 pal0;
global uniform vec3 accent;
global uniform float g_beat;

uniform float aberration = 0.0;
uniform float flash = 0.0;
uniform float grain_amt = 0.04;
uniform float vignette = 0.55;
uniform float corner_dots = 0.5;
uniform float T = 0.0;
uniform vec2 res = vec2(1920.0, 1080.0);

float h21(vec2 p) {
	float n = sin(dot(p, vec2(127.1, 311.7))) * 43758.5453;
	return n - floor(n);
}

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 d = uv - 0.5;
	float r2 = dot(d, d);
	float ab = (aberration + g_beat * 0.12) * 0.006 * (0.4 + r2 * 3.0);
	vec3 col;
	col.r = texture(screen_tex, uv + d * ab).r;
	col.g = texture(screen_tex, uv).g;
	col.b = texture(screen_tex, uv - d * ab).b;

	// 暗角：压向墨色
	float v = smoothstep(0.18, 0.85, r2 * 1.6);
	col = mix(col, pal0 * 0.6, v * vignette);

	// 四角半调：45 度网点，越靠角越大
	vec2 fp = SCREEN_UV * res;
	vec2 rr = vec2(fp.x + fp.y, fp.x - fp.y) * 0.70710678 / 9.0;
	vec2 fr = fract(rr) - 0.5;
	float k = smoothstep(0.55, 0.85, length(d) * 1.35);
	float rad = sqrt(k) * 0.62;
	float dot_m = 1.0 - smoothstep(rad - 0.1, rad + 0.1, length(fr));
	col = mix(col, pal0, dot_m * corner_dots * k);

	// 颗粒
	float g = (h21(fp + vec2(floor(T * 24.0) * 17.3, 0.0)) - 0.5) * grain_amt;
	col += vec3(g);

	col = mix(col, vec3(1.0), clamp(flash, 0.0, 0.35));
	COLOR = vec4(col, 1.0);
}
