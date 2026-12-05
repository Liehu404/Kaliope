shader_type spatial;
render_mode unshaded;
global uniform vec3 pal3;
uniform float bands[16];
uniform float impact = 0.0;
uniform float T = 0.0;
uniform float variation = 0.0;

void fragment() {
	float x = UV.x;
	float frequency = x * 14.99;
	int i = int(frequency);
	float amplitude = mix(bands[i], bands[i + 1], fract(frequency));
	vec3 light = mix(vec3(0.42, 0.51, 0.47), pal3, 0.32);
	vec3 base = vec3(0.010, 0.017, 0.017);
	float aa = max(fwidth(UV.y), 0.001);
	float envelope = pow(sin(PI * x), 1.3);
	for (int line = 0; line < 7; line++) {
		float layer = float(line) / 6.0;
		float phase = x * (9.0 + variation) + T * 0.43 + layer * 2.4;
		float y = 0.46 + envelope * ((0.095 + amplitude * 0.14) * sin(phase)
				+ 0.065 * sin(2.13 * phase + layer) + 0.11 * (layer - 0.5));
		float coverage = 1.0 - smoothstep(0.001, 0.003 + aa, abs(UV.y - y));
		base += light * coverage * (0.16 + 0.18 * layer + impact * 0.14);
	}
	float cell = fract(x * 84.0);
	float tick = smoothstep(0.05, 0.17, cell) * (1.0 - smoothstep(0.55, 0.68, cell));
	float height = 0.025 + amplitude * 0.16;
	float meter = smoothstep(0.0, aa, 0.86 - UV.y) * smoothstep(0.0, aa, UV.y - 0.86 + height);
	ALBEDO = base + light * tick * meter * 0.28;
}
