// 舞台物体共用的光照。乐手、乐器和地面都走这一套，所以颜色、反光和边缘光彼此一致。
// 没有场景灯光：三盏虚拟灯（主光、轮廓光、补光）和半球环境都取全局色板，段落换色时一起变。
// 反射环境是色板渐变加两块柔光箱，不需要采样贴图，边缘光与背景的紫粉色互相呼应。
global uniform vec3 pal0;
global uniform vec3 pal1;
global uniform vec3 pal2;
global uniform vec3 pal3;
global uniform vec3 pal4;
global uniform vec3 accent;
global uniform float g_beat;
global uniform float g_beatp;
global uniform float g_energy;

uniform vec3 tint : source_color = vec3(0.8);
// 1 表示用乐手的轨道色（instance 参数，由 Performer 写入）代替 tint，乐手服饰点缀和乐器烤漆靠它区分四人。
uniform float use_role : hint_range(0.0, 1.0) = 0.0;
instance uniform vec3 role_tint : source_color = vec3(0.6, 0.8, 1.0);
// 0 到 4 表示向对应的色板颜色靠拢 pal_amount，负数表示不用。
uniform float pal_slot = -1.0;
uniform float pal_amount = 0.0;
// 0 哑光到 1 近似镜面。
uniform float gloss : hint_range(0.0, 1.0) = 0.45;
uniform float spec_gain = 1.0;
uniform float metal : hint_range(0.0, 1.0) = 0.0;
uniform float rim_gain = 1.0;
// 皮肤的暖色透光，明暗交界线处泛一点主色。
uniform float sss : hint_range(0.0, 1.0) = 0.0;
uniform float emit = 0.0;
// 布料的绒感：掠射角提亮。
uniform float sheen = 0.0;
// 起音时整体闪亮，由 Performer 每帧写入。
instance uniform float flash : hint_range(0.0, 1.0) = 0.0;
uniform float wrap : hint_range(0.0, 1.0) = 0.35;

vec3 pal_pick(float s) {
	if (s < 0.5) return pal0;
	if (s < 1.5) return pal1;
	if (s < 2.5) return pal2;
	if (s < 3.5) return pal3;
	return pal4;
}

vec3 shade(vec3 P, vec3 N, vec3 V) {
	vec3 base = mix(tint, role_tint, use_role);
	if (pal_slot >= 0.0) {
		base = mix(base, pal_pick(pal_slot), pal_amount);
	}
	float ndv = clamp(dot(N, V), 0.0, 1.0);
	vec3 Lk = normalize(vec3(-0.50, 0.74, 0.62));
	vec3 Lr = normalize(vec3(0.66, 0.38, -0.66));
	vec3 Lf = normalize(vec3(0.72, 0.10, 0.60));
	vec3 key_col = mix(pal4, accent, 0.28) * 1.10;
	vec3 rim_col = mix(pal3, pal4, 0.40) * 1.30;
	vec3 fill_col = mix(pal2, pal3, 0.5) * 0.60;

	float dk = clamp((dot(N, Lk) + wrap) / (1.0 + wrap), 0.0, 1.0);
	dk = dk * dk * (3.0 - 2.0 * dk);
	float dr = clamp((dot(N, Lr) + 0.30) / 1.30, 0.0, 1.0);
	float df = clamp((dot(N, Lf) + 0.55) / 1.55, 0.0, 1.0);
	vec3 sky_up = mix(pal2, pal4, 0.40) * 0.62;
	vec3 ground = pal1 * 0.80 + pal3 * 0.14;
	vec3 amb = mix(ground, sky_up, N.y * 0.5 + 0.5);
	vec3 diff = base * (amb + key_col * dk * 0.82 + fill_col * df * 0.62 + rim_col * dr * 0.30 * rim_gain);
	diff += sss * mix(accent, pal3, 0.4) * base * pow(1.0 - abs(dot(N, Lk)), 2.2) * 0.55;
	diff += base * sheen * pow(1.0 - ndv, 2.0) * pal4 * 0.5;

	vec3 R = reflect(-V, N);
	vec3 env = mix(pal1 * 0.55, mix(pal2, pal3, 0.55), smoothstep(-0.35, 0.55, R.y));
	env += pal4 * 1.35 * pow(max(dot(R, Lk), 0.0), 26.0);
	env += rim_col * 0.9 * pow(max(dot(R, Lr), 0.0), 12.0) * rim_gain;
	env += pal4 * 0.40 * smoothstep(0.72, 1.0, R.y);
	float fres = pow(1.0 - ndv, 4.0);
	vec3 spec_tint = mix(vec3(1.0), base * 1.4, metal);
	float refl = clamp(metal * 0.88 + (0.06 + 0.60 * gloss) * (0.30 + fres) * spec_gain, 0.0, 1.0);
	vec3 col = mix(diff, env * spec_tint, refl);

	vec3 H = normalize(Lk + V);
	float sp = pow(max(dot(N, H), 0.0), mix(26.0, 260.0, gloss));
	col += key_col * spec_tint * sp * (0.12 + 0.70 * gloss) * spec_gain;
	col += mix(pal3, base, 0.25) * pow(1.0 - ndv, 2.6) * 0.50 * rim_gain;

	// 贴地的部分被地面挡掉一点光，同时吃到地面的反光。
	float low = smoothstep(0.0, 0.38, P.y);
	col *= mix(0.58, 1.0, low);
	col += pal3 * 0.12 * (1.0 - low) * clamp(0.5 - N.y * 0.5, 0.0, 1.0);

	col += base * emit;
	col += accent * flash * 0.50 + vec3(flash * 0.10);
	col *= 1.0 + g_beat * 0.05;
	return col;
}
