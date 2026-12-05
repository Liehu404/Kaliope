// 火柴人材质。不依赖场景光源：顶光加侧光的柔和明暗，菲涅尔边缘光，命中时整体闪一下。
// 颜色全部取全局色板，tint 是乐手自己的轨道色。
shader_type spatial;
render_mode unshaded, cull_back;

global uniform vec3 pal0;
global uniform vec3 pal1;
global uniform vec3 pal2;
global uniform vec3 pal3;
global uniform vec3 pal4;
global uniform vec3 accent;
global uniform float g_beat;

uniform vec3 tint : source_color = vec3(0.6, 0.8, 1.0);
// 0 是乳白的身体，1 是完全使用轨道色的乐器。
uniform float tint_mix : hint_range(0.0, 1.0) = 0.12;
uniform float flash : hint_range(0.0, 1.0) = 0.0;
uniform float rim_gain = 1.0;
// 1 时压成深色，用于黑键、鼓架这类暗部件。
uniform float dark : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec3 n = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	float key = clamp(dot(n, normalize(vec3(-0.35, 0.65, 0.68))) * 0.5 + 0.5, 0.0, 1.0);
	float sky = n.y * 0.5 + 0.5;
	vec3 lit = mix(pal4, tint, tint_mix);
	vec3 shade = mix(pal2 * 0.9, tint * 0.55, tint_mix * 0.8 + 0.1);
	vec3 col = mix(shade, lit, smoothstep(0.10, 0.85, key * 0.75 + sky * 0.25));
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.4);
	col += mix(pal3, tint, 0.5) * fres * 0.75 * rim_gain;
	col = mix(col, pal1 * 0.9 + tint * 0.05, dark);
	col += accent * flash * 0.55 + vec3(flash * 0.18);
	col *= 1.0 + g_beat * 0.05;
	ALBEDO = col;
}
