shader_type sky;

void sky() {
	vec3 d = EYEDIR;
	vec3 horizon = mix(vec3(0.034, 0.042, 0.053), vec3(0.18, 0.20, 0.23), smoothstep(-0.54, 0.82, d.y));
	float key = pow(max(dot(d, normalize(vec3(-0.56, 0.78, 0.50))), 0.0), 13.0);
	float fill = pow(max(dot(d, normalize(vec3(0.70, 0.22, 0.61))), 0.0), 10.0);
	float rim = pow(max(dot(d, normalize(vec3(0.38, 0.68, -0.70))), 0.0), 21.0);
	float broad_front = pow(max(dot(d, normalize(vec3(0.16, 0.16, 1.0))), 0.0), 8.0);
	COLOR = horizon + vec3(0.44, 0.53, 0.57) * broad_front + vec3(1.58, 1.39, 1.15) * key
		+ vec3(0.31, 0.41, 0.56) * fill + vec3(0.81, 0.83, 0.87) * rim;
}
