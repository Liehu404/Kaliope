// 收缩圈 / 命中光环。一张四边形，半径、宽度、缺口、涟漪都由参数决定，所以缩圈时线宽不变。
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix;

uniform vec4 color : source_color = vec4(1.0);
uniform float r = 0.4;            // 半径，UV 单位（0.5 = 贴到四边形边缘）
uniform float w = 0.022;          // 线宽
uniform float gap = 0.0;          // 0..1，缺口占圆周的比例，缺口朝上：偏早
uniform float ripple = 0.0;       // 0..1，向内的两道淡涟漪：偏晚
uniform float alpha = 1.0;
uniform float boost = 1.0;
uniform float dash = 0.0;         // >0 时画成虚线（练习光环）

void fragment() {
	vec2 p = UV - 0.5;
	float d = length(p);
	float a = 0.0;
	float line = 1.0 - smoothstep(w * 0.45, w + fwidth(d), abs(d - r));
	float ang = atan(p.x, -p.y) / 6.2831853 + 0.5;       // 0 在正上方
	float inside_gap = 1.0 - smoothstep(gap * 0.5, gap * 0.5 + 0.01, abs(ang - 0.5));
	line *= 1.0 - inside_gap * step(0.001, gap);
	if (dash > 0.0) {
		line *= step(0.5, fract(ang * dash));
	}
	a = line;
	if (ripple > 0.0) {
		float rp = 0.0;
		for (int i = 1; i <= 2; i++) {
			float rr = r - float(i) * 0.035;
			rp += (1.0 - smoothstep(0.0, w * 0.8, abs(d - rr))) * (0.55 / float(i));
		}
		a = max(a, rp * ripple);
	}
	ALBEDO = color.rgb * boost;
	ALPHA = a * color.a * alpha;
}
