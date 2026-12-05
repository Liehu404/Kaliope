// XY is the impact on the deck, Z is traveled distance in metres and W is the active ink.
uniform vec4 ink_wave = vec4(0.0);

float ink_distance(vec2 offset, float climb) {
	return length(offset) + max(climb, 0.0) * 0.78;
}

// Interior, broken ridge, dry satellite droplets. The pigment front stays in world space.
vec3 ink_front(vec2 offset, float climb) {
	float d = ink_distance(offset, climb);
	vec2 dir = offset / max(length(offset), 0.001);
	float tuft = vnoise(dir * 12.2 + vec2(climb * 0.43, 6.71));
	float feather = vnoise(vec2(d * 11.6, dot(dir, vec2(5.1, 6.2)) * 12.0 + climb * 3.6));
	float advance = ink_wave.z - d + (tuft - 0.46) * min(d, 3.0) * 0.51;
	advance += (feather - 0.5) * min(d, 1.0) * 0.26;
	float inner = smoothstep(-0.17, 0.22, advance);
	float ridge = (1.0 - smoothstep(0.045, 0.25 + fwidth(d), abs(advance + 0.06))) * (0.40 + tuft * 0.60);
	float spray = smoothstep(0.52, 0.77, feather) * smoothstep(-0.95, -0.10, advance)
		* (1.0 - smoothstep(-0.23, 0.12, advance));
	float weight = smoothstep(0.005, 0.11, ink_wave.z) * ink_wave.w;
	return vec3(inner, ridge, spray) * weight;
}
