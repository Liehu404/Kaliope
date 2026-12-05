// Ink pooled at the edge breaks into dry brush marks where the paper shows through.
float ink_body(float density, float threshold, float dry, float erosion) {
	float body = smoothstep(threshold - 0.015, threshold + 0.12, density);
	float rim = body * (1.0 - body) * 4.0;
	return body * (1.0 - rim * smoothstep(0.32, 0.78, dry) * erosion);
}
