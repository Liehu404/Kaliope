// 磨砂玻璃面板：对面板后面的画面做高斯式模糊，再叠一层靛蓝色调、顶部高光和一圈细边。
// 色调取全局色板，换段落时面板边缘会跟着变色。
// 面板四周可以留出 pad 像素的透明边，用来画向下偏移的柔和投影，让面板浮在舞台上。
shader_type canvas_item;

global uniform vec3 pal0;
global uniform vec3 pal1;
global uniform vec3 pal3;
global uniform vec3 pal4;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap, repeat_disable;
uniform float radius = 14.0;
// 面板矩形外圈的透明边（屏幕像素）。0 表示不画投影。
uniform float pad = 0.0;
uniform float shadow_strength : hint_range(0.0, 1.0) = 0.55;
uniform float blur_lod : hint_range(0.0, 7.0) = 3.4;
// 色调覆盖量。越大面板越暗，文字越清楚。
uniform float tint_amount : hint_range(0.0, 1.0) = 0.62;
uniform float rim_strength : hint_range(0.0, 2.0) = 1.0;

vec3 to_srgb(vec3 c) {
	c = clamp(c, vec3(0.0), vec3(1.0));
	return mix(1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, c * 12.92, lessThan(c, vec3(0.0031308)));
}

float hash12(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float round_box(vec2 p, vec2 hs, float r) {
	vec2 q = abs(p) - hs + r;
	return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

void fragment() {
	// 面板尺寸（像素）从 UV 的屏幕导数反推，一个材质可以用在不同大小的面板上。
	vec2 px = 1.0 / max(fwidth(UV), vec2(1e-6));
	vec2 hs = px * 0.5 - vec2(pad);
	vec2 p = (UV - 0.5) * px;
	float r = min(radius, min(hs.x, hs.y));
	float sd = round_box(p, hs, r);
	float mask = 1.0 - smoothstep(-1.0, 0.5, sd);

	// 五点取样：中心加四个斜向，配合 mipmap 近似高斯核。
	vec2 o = SCREEN_PIXEL_SIZE * exp2(blur_lod) * 0.6;
	vec3 b = textureLod(screen_tex, SCREEN_UV, blur_lod).rgb * 0.36;
	b += textureLod(screen_tex, SCREEN_UV + vec2(o.x, o.y), blur_lod).rgb * 0.16;
	b += textureLod(screen_tex, SCREEN_UV + vec2(-o.x, o.y), blur_lod).rgb * 0.16;
	b += textureLod(screen_tex, SCREEN_UV + vec2(o.x, -o.y), blur_lod).rgb * 0.16;
	b += textureLod(screen_tex, SCREEN_UV + vec2(-o.x, -o.y), blur_lod).rgb * 0.16;

	vec3 indigo = to_srgb(pal1);
	vec3 glass = mix(b * 0.62, indigo * 0.9, tint_amount);

	// 顶部高光和内侧柔光。
	float top = 1.0 - clamp((p.y + hs.y) / max(2.0 * hs.y, 1.0), 0.0, 1.0);
	glass += to_srgb(pal4) * 0.045 * top * top;
	float depth = -sd;
	glass += to_srgb(pal3) * exp(-depth / 9.0) * 0.07;

	// 细边：上缘更亮，下缘几乎看不见，像光从上方打来。
	float rim = exp(-depth / 1.1) * (0.18 + 0.82 * top) * rim_strength;
	glass += mix(to_srgb(pal4), to_srgb(pal3), 0.35) * rim * 0.55;

	glass += (hash12(FRAGCOORD.xy) - 0.5) * 0.012;

	// 投影：同一个圆角矩形整体下移，向外柔和衰减。
	float shadow = 0.0;
	if (pad > 0.5) {
		float sds = round_box(p - vec2(0.0, pad * 0.30), hs, r);
		float s = 1.0 - smoothstep(0.0, pad, sds);
		shadow = s * s * shadow_strength;
	}
	float a = mask + (1.0 - mask) * shadow;
	vec3 shadow_color = to_srgb(pal0) * 0.55;
	vec3 rgb = (glass * mask + shadow_color * (1.0 - mask) * shadow) / max(a, 1e-4);
	COLOR = vec4(rgb, a);
}
