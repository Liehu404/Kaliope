shader_type spatial;
render_mode cull_disabled;
#include "res://shaders/noise.gdshaderinc"
#include "res://shaders/ink_wavefront.gdshaderinc"

uniform float bands[16];
uniform float ink_weight = 0.0;
uniform float impact = 0.0;
uniform float T = 0.0;
uniform vec4 note_packets[4]; // Age, force, upper-band brightness, streak.
uniform vec4 note_seats[4];
uniform vec4 note_colors[4];
uniform float combo_flash = 0.0;
instance uniform vec4 fixture = vec4(0.0, 0.0, 0.0, 0.0); // Mode, frequency index, side, phase.
varying vec3 world_point;

void vertex() {
	world_point = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

vec3 accents(vec3 p, float strip_uv) {
	vec3 light = vec3(0.0);
	for (int i = 0; i < 4; i++) {
		vec4 hit = note_packets[i];
		if (hit.y < 0.001) {
			continue;
		}
		vec2 offset = p.xz - note_seats[i].xy;
		float side = abs(offset.x);
		float age = hit.x;
		float pulse;
		if (i == 0) {
			float sweep = offset.x - age * (7.0 + hit.z * 3.0) + 0.30;
			pulse = exp(-abs(sweep) * (2.0 + hit.z * 1.3)) * exp(-abs(p.y - offset.x * 0.26) * 0.17);
			pulse *= 0.56 + 0.44 * cos(strip_uv * 93.0 - age * 35.0);
		} else if (i == 1) {
			pulse = exp(-abs(side - age * 4.7) * 0.71) * (0.55 + 0.45 * cos(age * 18.0 - side * 2.4));
			pulse *= exp(-p.y * 0.56);
		} else if (i == 2) {
			float step_y = floor(p.y * 4.0 + side * 0.77) * 0.027;
			pulse = exp(-abs(age - step_y - side * 0.025) * 9.0) * exp(-side * 0.68);
			pulse *= 0.35 + 0.65 * pow(0.5 + 0.5 * sin(strip_uv * 184.0), 3.0);
		} else {
			float crack = 1.0 - smoothstep(0.035, 0.245 + hit.w * 0.066, age);
			pulse = crack * exp(-side * 0.28) * (0.64 + 0.36 * sin(strip_uv * 122.0 - age * 22.0));
		}
		light += note_colors[i].rgb * pulse * hit.y * exp(-age * (1.85 + hit.z * 2.75))
			* (0.42 + 0.36 * hit.z + 0.27 * hit.w);
	}
	return light;
}

void fragment() {
	float x = UV.x;
	float y = 1.0 - UV.y;
	float left = clamp(fixture.z, 0.0, 1.0);
	vec3 palette = mix(vec3(0.065, 0.54, 0.62), vec3(0.42, 0.18, 0.68), left);
	vec3 steel = vec3(0.028, 0.036, 0.051);
	float shade = 1.0;
	if (fixture.x > 1.5) {
		float cell = fract(x * 46.0);
		float trim = smoothstep(0.08, 0.22, cell) * (1.0 - smoothstep(0.71, 0.87, cell));
		float chase = pow(0.5 + 0.5 * cos(x * 22.0 - T * 6.4 + fixture.w), 4.0);
		shade = trim * (0.25 + (0.37 + impact * 0.53) * chase) * smoothstep(0.0, 0.22, y);
	} else if (fixture.x > 0.5) {
		float response = bands[int(fixture.y)] * 0.58 + impact * 0.25;
		float head = smoothstep(y - 0.17, y + 0.09, 0.30 + response);
		float cell = fract(y * 17.0);
		float gap = fwidth(y) * 17.0;
		float pixel = smoothstep(0.10, 0.10 + gap, cell) * (1.0 - smoothstep(0.81 - gap, 0.81, cell));
		shade = (0.12 + head * (0.50 + response * 0.95)) * pixel;
		shade *= 0.38 + 0.62 * sin(x * PI);
	} else {
		float packet = pow(0.5 + 0.5 * sin(x * 42.0 - T * 2.8 + fixture.w), 6.5);
		float ghost = pow(0.5 + 0.5 * cos(x * 62.0 + T * 1.4 + fixture.w), 8.0);
		palette = mix(vec3(0.055, 0.53, 0.58), vec3(0.51, 0.18, 0.61), smoothstep(0.15, 0.85, x));
		shade = 0.57 + packet * (0.65 + impact * 0.56) + ghost * 0.20;
	}
	vec3 wash = vec3(0.0);
	if (ink_wave.w > 0.0) {
		wash = ink_front(world_point.xz - ink_wave.xy, world_point.y);
	}
	float switched = ink_wave.w > 0.0 ? wash.x : ink_weight;
	vec3 tint = mix(palette, mix(vec3(0.42, 0.52, 0.65), vec3(0.82, 0.55, 0.32), left), switched);
	ALBEDO = steel;
	METALLIC = 0.48;
	ROUGHNESS = 0.33;
	EMISSION = tint * shade * mix(1.0, 0.74, switched) + vec3(0.95, 0.56, 0.27) * wash.y * 0.84;
	EMISSION += accents(world_point, x) * mix(1.0, 0.64, switched);
	if (fixture.x > 1.5) {
		EMISSION += vec3(0.61, 0.40, 0.19) * combo_flash * shade * 0.44;
	}
}
