shader_type spatial;
#include "res://shaders/noise.gdshaderinc"
#include "res://shaders/ink_wavefront.gdshaderinc"

uniform sampler2D backdrop_map : filter_linear, repeat_disable;
uniform vec4 spots[4];
uniform vec4 ripples[6];
uniform vec4 ripple_col[6];
uniform vec4 ripple_voice[6];
uniform float T = 0.0;
uniform float ink_weight = 0.0;
global uniform float g_beatp;
varying vec2 floor_position;

void vertex() {
	floor_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

float track(float radius, float center, float width, float aa) {
	return 1.0 - smoothstep(width, width + aa, abs(radius - center));
}

void fragment() {
	vec2 p = floor_position;
	vec2 stage = (p + vec2(0.26, 0.74)) * vec2(0.75, 1.17);
	float radius = length(stage);
	float aa = max(fwidth(radius), 0.007);
	float angle = atan(stage.y, stage.x);
	float slat = floor(p.x / 0.72);
	float grain = sin(p.x * 111.0 + sin(p.y * 0.83 + slat) * 4.0);
	float joint = 1.0 - smoothstep(0.006, 0.015 + fwidth(p.x), abs(fract(p.x / 0.72) - 0.5) * 0.72);
	vec3 slate = vec3(0.031, 0.039, 0.056) * (0.94 + grain * 0.055 - joint * 0.18 + 0.047 * sin(slat * 19.0));
	float stage_zone = 1.0 - smoothstep(4.1, 5.4, radius);
	float room = smoothstep(-0.64, 4.0, p.y);
	vec2 reflected_uv = vec2(clamp(0.5 + p.x / 25.0, 0.0, 1.0), 0.48 - room * 0.21);
	vec3 reflected = s2l(texture(backdrop_map, reflected_uv).rgb);
	vec3 dusk = mix(vec3(0.039, 0.21, 0.27), vec3(0.18, 0.070, 0.36), smoothstep(-4.3, 4.2, p.x));
	vec3 wash = vec3(0.0);
	if (ink_wave.w > 0.0) {
		wash = ink_front(p - ink_wave.xy, 0.0);
	}
	float switched = ink_wave.w > 0.0 ? wash.x : ink_weight;
	dusk = mix(dusk, vec3(0.33, 0.25, 0.19), switched);
	ALBEDO = slate + dusk * stage_zone * (0.066 + 0.025 * room);
	vec3 reflection = reflected * (0.04 + room * 0.06) * stage_zone * (0.92 + grain * 0.08);
	if (switched > 0.001) {
		vec2 center = p - ink_wave.xy;
		float paper_grain = vnoise(p * vec2(59.0, 11.0));
		float bristle = vnoise(vec2(length(center) * 7.0, dot(normalize(center + vec2(0.0001)), vec2(17.0, -23.0))));
		float stain = smoothstep(0.35, 0.64, vnoise(p * 1.85) * 0.52 + bristle * 0.48);
		float paper = switched * (0.31 + stage_zone * 0.46);
		vec3 pigment = mix(vec3(0.16, 0.15, 0.124), vec3(0.016, 0.022, 0.029), stain);
		ALBEDO = mix(ALBEDO, pigment * (0.77 + paper_grain * 0.39), paper);
		reflection *= 1.0 - stain * paper * 0.68;
	}
	ALBEDO *= 1.0 - wash.z * 0.65;
	for (int i = 0; i < 4; i++) {
		vec2 d = (p - spots[i].xy) * vec2(1.35, 2.6);
		ALBEDO *= 1.0 - 0.15 * exp(-dot(d, d) * 5.0);
	}

	float rim = track(radius, 4.31, 0.010, aa) * 0.49 + track(radius, 4.43, 0.024, aa) * 0.64;
	float moving = pow(0.5 + 0.5 * sin(angle * 8.0 - T * 1.8), 4.0);
	float dash = smoothstep(0.18, 0.31, fract(angle / TAU * 88.0));
	float steps = track(radius, 3.98, 0.018, aa) * dash * (0.17 + 0.55 * moving);
	float veins = track(radius, 3.62, 0.007, aa) * (0.065 + 0.22 * moving);
	const vec3 THRESHOLD = vec3(0.58, 0.82, 1.0);
	EMISSION = reflection + (dusk * 0.72 + THRESHOLD * 0.055) * (rim + steps + veins)
		* (0.88 + 0.12 * cos(g_beatp * TAU));
	EMISSION += vec3(0.78, 0.39, 0.17) * wash.y * (0.18 + stage_zone * 0.40);
	for (int i = 0; i < 6; i++) {
		if (ripples[i].w <= 0.0) {
			continue;
		}
		float t = ripples[i].z;
		vec4 voice = ripple_voice[i];
		vec2 offset = p - ripples[i].xy;
		float c = cos(voice.w);
		float s = sin(voice.w);
		vec2 local = vec2(c * offset.x - s * offset.y, s * offset.x + c * offset.y);
		float wave;
		if (voice.x < 0.5) {
			wave = exp(-abs(local.x - t * (3.1 + voice.z)) * 23.0) * exp(-abs(local.y - local.x * 0.14) * 13.0);
		} else if (voice.x < 1.5) {
			float lead = length(local * vec2(0.78, 1.4)) - t * (1.55 + voice.y * 0.63);
			wave = exp(-abs(lead) * 13.0) + 0.36 * exp(-abs(lead + 0.23) * 16.0);
		} else if (voice.x < 2.5) {
			float bars = 0.5 + 0.5 * cos(local.x * 57.0);
			wave = exp(-abs(local.y - t * 1.35) * 15.0) * exp(-abs(local.x) * 5.5) * bars;
		} else {
			float lead = length(local) - t * (3.6 + voice.z * 1.62);
			wave = exp(-abs(lead) * 34.0) * exp(-t * 7.0);
		}
		EMISSION += ripple_col[i].rgb * ripples[i].w * wave * exp(-t * 4.2) * 0.14;
	}
	ROUGHNESS = 0.46 + 0.10 * joint + grain * 0.045;
	SPECULAR = 0.46;
}
