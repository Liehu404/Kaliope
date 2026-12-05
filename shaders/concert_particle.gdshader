shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

varying vec4 particle;

void vertex() {
	particle = INSTANCE_CUSTOM;
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float ink = particle.x;
	float age = particle.y;
	float seed = particle.z;
	p.x *= 1.0 + p.y * (0.12 + 0.21 * seed);
	float silhouette = length(p * vec2(1.09, 0.95));
	silhouette += sin(p.y * 17.0 + seed * 31.0) * 0.059;
	float ink_shape = 1.0 - smoothstep(0.70, 0.81 + fwidth(silhouette), silhouette);
	float core = exp(-p.x * p.x * 9.0) * pow(max(0.0, 1.0 - abs(p.y)), 0.56);
	if (particle.w > 0.5 && particle.w < 1.5) {
		core = 1.0 - smoothstep(0.31, 0.79, length(p));
	} else if (particle.w > 1.5 && particle.w < 2.5) {
		core = 1.0 - smoothstep(0.36, 0.72, abs(p.x) * 1.43 + abs(p.y) * 0.63);
	} else if (particle.w > 2.5) {
		core *= 1.0 - smoothstep(0.55, 0.87, abs(p.y));
	}
	float lip = ink_shape * smoothstep(0.49, 0.77, silhouette) * max(0.0, -p.x - p.y * 0.46);
	vec3 lit = mix(COLOR.rgb, vec3(1.0, 0.92, 0.78), core * 0.48);
	vec3 pigment = mix(vec3(0.013, 0.019, 0.028), vec3(0.55, 0.48, 0.36), lip * 0.78);
	ALBEDO = mix(lit, pigment, ink);
	EMISSION = lit * core * (0.70 - age * 0.40) * (1.0 - ink);
	float fade = 1.0 - smoothstep(0.38, 1.0, age);
	ALPHA = mix(core, ink_shape, ink) * fade;
}
