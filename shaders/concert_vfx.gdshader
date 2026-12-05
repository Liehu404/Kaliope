// Small depth-tested pressure packets. Geometry, articulation, and envelope are independent.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, blend_add;

uniform sampler2D strike_atlas : filter_linear_mipmap, repeat_disable;
uniform bool textured = false;
uniform bool rising = false;
instance uniform vec4 tint : source_color = vec4(1.0);
instance uniform vec4 atlas_region = vec4(0.0, 0.0, 0.5, 0.5);
instance uniform vec2 envelope = vec2(1.0, 1.0);
instance uniform vec4 wave = vec4(0.0, 4.0, 0.09, 0.0); // Age, crest count, displacement, open edge.
instance uniform vec4 voice = vec4(4.0, 0.5, 0.5, 0.0); // Form, low band, upper band, streak.
varying float bend;

float head(float t) {
	float shape = voice.x;
	float curve = shape < 0.5 || (shape > 2.5 && shape < 3.5) ? 0.66 : 0.95;
	return 0.035 + 1.10 * pow(t, curve);
}

float crest_mask(float error, float phase) {
	float aa = min(fwidth(phase), 0.17);
	return 1.0 - smoothstep(0.022, 0.070 + aa, error);
}

void vertex() {
	bend = 0.0;
	if (rising) {
		float crest = sin((head(wave.x) - UV.y) * wave.y * TAU + UV.x * 5.2);
		if (voice.x < 0.5 || (voice.x > 1.5 && voice.x < 2.5)) {
			VERTEX.z += crest * 0.031 * UV.y;
		} else {
			VERTEX.xz *= 1.0 + crest * 0.07 * UV.y;
		}
	} else if (!textured) {
		float angle = UV.x * TAU;
		bend = sin(angle * 3.0 - wave.x * 7.0) * UV.y * (0.012 + voice.z * 0.024);
		float behind = head(wave.x) - UV.y - bend;
		float field = smoothstep(-0.03, 0.09, behind) * exp(-abs(behind - 0.055) * 3.6);
		float pressure = sin(behind * wave.y * TAU + sin(angle * 2.0 + wave.x * 3.0) * 0.55);
		VERTEX.y += pressure * field * wave.z;
	}
}

void fragment() {
	vec3 color = tint.rgb;
	float mask = 0.0;
	float form = voice.x;
	float travel = clamp(wave.x, 0.0, 1.0);
	if (textured) {
		vec4 stamp = texture(strike_atlas, atlas_region.xy + UV * atlas_region.zw);
		color = mix(color, vec3(0.85, 0.95, 1.0), stamp.r * 0.28);
		mask = stamp.a * 0.65;
	} else {
		float u = UV.x;
		float v = UV.y;
		float arc = mix(1.0, smoothstep(0.0, 0.13, u) * (1.0 - smoothstep(0.87, 1.0, u)), wave.w);
		float lag = head(travel) - v - bend;
		float falloff = 1.0 - smoothstep(0.74, 1.0, v);
		float gate = smoothstep(-0.027, 0.028, lag);
		float tail = exp(-max(lag, 0.0) * (3.15 - voice.w * 0.71));
		float first = exp(-pow(lag / (0.023 + voice.y * 0.022), 2.0));
		float phase = lag * wave.y + sin(u * TAU * 2.0 - travel * 3.5) * voice.z * 0.15;
		float error = abs(fract(phase + 0.5) - 0.5);
		float crest = crest_mask(error, phase);
		if (form < 0.5) {
			// Bent guitar strings in a narrow packet moving away from the pick.
			float string_index = (u + sin(v * 13.0 - travel * 6.0) * 0.033) * 5.0;
			float string_core = crest_mask(abs(fract(string_index) - 0.5), string_index);
			mask = string_core * (first * 0.77 + gate * tail * (0.18 + crest * (0.45 + voice.z * 0.25)));
			color = mix(color, vec3(0.82, 0.97, 1.0), first * 0.23);
		} else if (form < 1.5) {
			// Bass leaves two soft, low-pressure lobes with a heavier tail.
			float echo = exp(-pow((lag - 0.20 - voice.y * 0.06) / 0.071, 2.0));
			float breath = exp(-pow((lag - 0.12) / 0.23, 2.0));
			mask = first * 0.68 + echo * (0.23 + voice.w * 0.18) + gate * breath * 0.16;
		} else if (form < 2.5) {
			// Staggered bars that lift from the keybed like a chord voicing.
			float key = floor(u * 9.0);
			float on = smoothstep(0.07, 0.20, fract(u * 9.0)) * (1.0 - smoothstep(0.75, 0.91, fract(u * 9.0)));
			float step_time = lag - (0.032 + voice.z * 0.04) * mod(key, 4.0);
			float tip = exp(-pow(step_time / 0.038, 2.0));
			float trail = smoothstep(-0.03, 0.035, step_time) * exp(-max(step_time, 0.0) * 6.6);
			mask = on * (tip * 0.85 + trail * (0.16 + voice.w * 0.17));
			color = mix(color, vec3(1.0, 0.85, 0.94), tip * 0.33);
		} else {
			float spokes = pow(0.5 + 0.5 * cos(u * TAU * (rising ? 14.0 : 19.0)), 7.0);
			float ticks = (0.12 + voice.z * 0.88) * spokes;
			mask = first * (0.60 + ticks * 0.33) + gate * tail * (crest * 0.29 + ticks * 0.35);
			color = mix(color, vec3(1.0, 0.91, 0.74), first * 0.27);
		}
		mask *= arc * falloff * smoothstep(0.015, 0.10, v);
	}
	ALBEDO = color * (0.74 + 0.52 * envelope.y);
	ALPHA = min(mask * envelope.x, 0.73);
}
