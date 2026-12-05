shader_type spatial;
render_mode unshaded;

uniform float T = 0.0;
uniform vec4 strikes[4];
uniform vec2 feet[4];
uniform float ripple_speed : hint_range(0.5, 12.0) = 4.4;
uniform float ripple_decay : hint_range(0.5, 8.0) = 2.3;
global uniform vec3 pal3;
varying vec2 stage_position;

void vertex() {
	stage_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

void fragment() {
	vec2 p = stage_position;
	vec3 tint = mix(vec3(0.59, 0.70, 0.70), pal3, 0.25);
	float reflection = exp(-abs(p.x - 2.3 - p.y * 0.2) * 1.15)
			+ 0.8 * exp(-abs(p.x + 3.6 + p.y * 0.14) * 1.8);
	float brushed = 0.90 + 0.10 * sin(p.y * 37.0 + sin(p.x * 1.9));
	vec3 floor_color = vec3(0.017, 0.022, 0.026) + tint * 0.085 * reflection * brushed;
	for (int i = 0; i < 4; i++) {
		vec2 offset = (p - feet[i]) * vec2(1.1, 2.6);
		floor_color *= 1.0 - 0.72 * exp(-dot(offset, offset) * 1.4);
		vec4 strike = strikes[i];
		float age = T - strike.z;
		float d = length(p - strike.xy);
		float radius = age * ripple_speed;
		float echo = exp(-abs(d - radius) * 15.0) + 0.36 * exp(-abs(d - radius + 0.26) * 20.0);
		floor_color += tint * echo * strike.w * exp(-max(age, 0.0) * ripple_decay);
	}
	ALBEDO = floor_color;
}
