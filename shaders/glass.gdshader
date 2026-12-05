// 总谱和提示卡共用的哑光面板。内边留给文字，外边留给阴影。
shader_type canvas_item;
uniform float radius = 10.0;
uniform float pad = 0.0;
uniform float shadow_strength = 0.3;
uniform float tint_amount = 0.68;
uniform float rim_strength = 0.5;

float distance_to_panel(vec2 p, vec2 half_size, float r) {
	vec2 q = abs(p) - half_size + vec2(r);
	return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

void fragment() {
	vec2 px = 1.0 / max(fwidth(UV), vec2(0.00001));
	vec2 hs = max(px * 0.5 - vec2(pad), vec2(1.0));
	float r = min(min(radius, 10.0), min(hs.x, hs.y));
	vec2 p = (UV - 0.5) * px;
	float d = distance_to_panel(p, hs, r);
	float cover = 1.0 - smoothstep(-0.8, 0.6, d);
	float edge = smoothstep(-1.6, -0.3, d);
	float shadow = (1.0 - smoothstep(0.0, max(pad, 1.0), distance_to_panel(p - vec2(0, pad * 0.2), hs, r))) * shadow_strength;
	vec3 surface = mix(vec3(0.088, 0.112, 0.105), vec3(0.30, 0.34, 0.31), edge * min(rim_strength, 1.0));
	float alpha = cover * (0.9 + 0.095 * tint_amount) + (1.0 - cover) * shadow;
	COLOR = vec4(mix(vec3(0.055), surface, cover), alpha);
}
