shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix, shadows_disabled;

#include "res://shaders/noise.gdshaderinc"

uniform float age = 0.0;

void fragment() {
	vec2 p = (UV - vec2(0.50, 0.63)) * vec2(2.0, 2.0);
	float r = length(p);
	vec2 dir = p / max(0.0001, r);
	float spine = vnoise(dir * 11.2 + 3.74);
	float fingers = pow(0.5 + 0.5 * sin(atan(p.y, p.x) * 15.0 + spine * 4.0), 5.0);
	float extent = (0.29 + spine * 0.37 + fingers * 0.29) * (1.0 - 0.14 * max(p.y, 0.0));
	float signed_edge = extent - r + (vnoise(p * 69.0) - 0.5) * 0.030;
	float body = smoothstep(0.0, 0.012 + fwidth(r), signed_edge);
	float split = smoothstep(0.44, 0.79, vnoise(p * 59.0)) * (1.0 - smoothstep(0.02, 0.09, signed_edge));
	float fleck = smoothstep(0.70, 0.85, vnoise(p * 45.0)) * exp(-abs(signed_edge + 0.07) * 19.0);
	float lip = smoothstep(0.012, 0.026, signed_edge) * (1.0 - smoothstep(0.027, 0.049, signed_edge));
	float grain = vnoise(p * 117.0);
	ALBEDO = mix(vec3(0.012, 0.017, 0.024) * (0.74 + grain * 0.56), vec3(0.30, 0.30, 0.29),
		lip * (0.24 + spine * 0.46));
	EMISSION = vec3(0.15, 0.10, 0.06) * lip * exp(-age * 7.0);
	ALPHA = max(body * (1.0 - split * 0.86), fleck * 0.59) * (1.0 - smoothstep(0.20, 0.77, age));
}
