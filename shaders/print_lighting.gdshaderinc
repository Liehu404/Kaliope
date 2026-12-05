// Diffuse bands with a soft daylight wrap, from the printed figure treatment.
vec3 figure_diffuse(float cosine, float wrap_amount) {
	float ndl = clamp(cosine, 0.0, 1.0);
	float band = (smoothstep(0.28, 0.40, ndl) + smoothstep(0.60, 0.73, ndl)) * 0.5;
	float cel = mix(0.22 + 0.78 * band, ndl, 0.28);
	float wrap = smoothstep(-0.46, 0.98, cosine);
	vec3 reflected = mix(vec3(0.79, 0.89, 1.02), vec3(1.02, 0.99, 0.95), wrap);
	return mix(vec3(cel), reflected * (0.14 + 0.86 * wrap), wrap_amount);
}
