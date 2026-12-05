// Perturb the lighting normal with a filtered height field in surface space.
// Screen derivatives avoid UV seams and still follow a deforming mesh.
vec3 finish_normal(vec3 normal, vec3 position, float height, float amplitude) {
	vec3 dx = dFdx(position);
	vec3 dy = dFdy(position);
	vec3 sx = cross(dy, normal);
	vec3 sy = cross(normal, dx);
	float determinant = dot(dx, sx);
	float area = max(abs(determinant), 0.000001);
	vec3 slope = (sx * dFdx(height) + sy * dFdy(height)) * sign(determinant) / area;
	return normalize(normal - slope * amplitude);
}

float finish_filter(vec3 position, float frequency) {
	float pixel = max(length(dFdx(position)), length(dFdy(position)));
	return 1.0 - smoothstep(0.38, 0.96, pixel * frequency);
}
