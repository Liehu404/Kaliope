shader_type spatial;
render_mode unshaded, cull_disabled;

uniform vec4 pigment : source_color;
uniform float figure = 0.0;
global uniform vec3 pal3;
varying vec3 normal_world;
varying vec3 object_position;

void vertex() {
	normal_world = MODEL_NORMAL_MATRIX * NORMAL;
	object_position = VERTEX;
}

void fragment() {
	vec3 n = normalize(normal_world);
	float key = smoothstep(-0.32, 0.8, dot(n, normalize(vec3(-0.46, 0.68, 0.76))));
	float rim = pow(1.0 - abs(dot(normalize(NORMAL), VIEW)), 3.1);
	float edge_light = smoothstep(-0.4, 0.75, n.x + n.y * 0.4);
	float sheen = pow(max(0.0, dot(n, normalize(vec3(-0.22, 0.82, 0.50)))), 14.0);
	float reflected = smoothstep(0.36, 0.72, n.y) * (1.0 - smoothstep(0.77, 0.92, n.y));
	vec3 color = pigment.rgb * (0.18 + 0.86 * key);
	color += vec3(0.27, 0.32, 0.32) * reflected * (1.0 - figure);
	float filament = 1.0 - smoothstep(0.04, 0.16 + fwidth(object_position.y) * 30.0, abs(fract(object_position.y * 31.0 + n.x * 0.2) - 0.5));
	color += vec3(0.05, 0.075, 0.075) * filament * rim * figure;
	color += mix(vec3(0.54, 0.66, 0.69), pal3, 0.18) * rim * (0.11 + 0.55 * edge_light);
	color += vec3(0.87, 0.86, 0.78) * sheen * mix(0.50, 0.12, figure);
	ALBEDO = color;
}
