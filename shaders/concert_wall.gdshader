shader_type spatial;
render_mode unshaded, cull_disabled;
#include "res://shaders/noise.gdshaderinc"
#include "res://shaders/ink_wavefront.gdshaderinc"

global uniform vec3 pal3;
uniform vec4 filament_color : source_color = vec4(0.832, 0.896, 0.901, 1.0);
uniform float wave_speed : hint_range(0.0, 2.0) = 1.0;
uniform float bass_response : hint_range(0.0, 2.0) = 1.0;
uniform float T = 0.0;
uniform float impact : hint_range(0.0, 1.0) = 0.0;
uniform float bands[16];
uniform bool panorama = false;
uniform sampler2D backdrop_map : filter_linear, repeat_disable;
uniform float ink_weight = 0.0;
varying vec2 wall_position;
varying vec3 world_point;

void vertex() {
	wall_position = VERTEX.xy;
	world_point = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = panorama ? vec2((UV.x - 0.5) * 29.0, (1.0 - UV.y) * 15.5 - 8.8) : wall_position;
	float x = p.x;
	float time = T * wave_speed;
	float phase = x * 0.39 - time * 0.58;
	float low = (bands[1] + bands[3] * 0.5) * bass_response;
	float presence = bands[8] + impact;
	vec3 silver = mix(filament_color.rgb, pal3, 0.32);
	vec3 color = vec3(0.006, 0.009, 0.012);
	color += vec3(0.012, 0.021, 0.025) * exp(-p.y * p.y * 0.09);
	vec3 wash = vec3(0.0);
	if (panorama && ink_wave.w > 0.0) {
		wash = ink_front(world_point.xz - ink_wave.xy, world_point.y);
	}
	float switched = ink_wave.w > 0.0 ? wash.x : ink_weight;
	if (panorama) {
		vec3 projected = s2l(texture(backdrop_map, UV).rgb);
		float strength = dot(projected, vec3(0.2126, 0.7152, 0.0722));
		vec3 split = mix(vec3(0.08, 0.53, 0.78), vec3(0.47, 0.17, 0.69), smoothstep(0.29, 0.69, UV.x));
		vec3 glass = projected * 0.45 + split * strength * 0.99 + split * 0.034;
		float bottom = smoothstep(0.0, 0.19, 1.0 - UV.y);
		color += mix(glass, projected * 0.91, switched) * mix(0.43, 1.0, bottom);
		silver = mix(silver * split * 1.90, vec3(0.50, 0.64, 0.68), switched);
	}
	// Fine offset harmonics turn over one another like a pleated metal ribbon.
	float fine = max(fwidth(p.y), 0.012);
	for (int i = 0; i < 34; i++) {
		float layer = float(i) / 33.0;
		float strand_phase = phase + 2.7 * layer;
		float y = -2.4 + (1.4 + 0.55 * low) * sin(strand_phase);
		y += (0.66 + presence * 0.45) * sin(x * 0.79 + layer * 4.2 + time * 0.31);
		y += (layer - 0.5) * (1.3 + 0.75 * cos(phase * 0.73));
		float distance_to_strand = abs(p.y - y);
		float line = 1.0 - smoothstep(0.012, 0.019 + fine, distance_to_strand);
		float highlight = pow(0.5 + 0.5 * cos(strand_phase - layer * 1.4), 5.0);
		float facing = 0.32 + 0.68 * sin(layer * 2.8 + 0.1);
		color += silver * line * facing * (0.14 + 1.10 * highlight + impact * 0.42)
			* mix(0.67, 0.075, switched);
	}
	// A second band of segmented meters sits below the filaments.
	float column = fract(x * 1.85);
	float index = clamp((x + 13.0) * 0.56, 0.0, 14.99);
	float level = mix(bands[int(index)], bands[int(index) + 1], fract(index));
	float height = p.y + 5.9;
	float meter = step(0.0, height) * (1.0 - smoothstep(0.05 + level * 2.8, 0.1 + level * 2.8, height));
	meter *= smoothstep(0.1, 0.18, column) * (1.0 - smoothstep(0.70, 0.79, column));
	meter *= smoothstep(0.08, 0.42, fract(height * 7.0));
	color += silver * meter * (0.17 + level * 0.5) * (1.0 - switched * 0.84);
	color = color * (1.0 - wash.z * 0.67) + vec3(0.37, 0.22, 0.12) * wash.y * 0.50;
	ALBEDO = color;
}
