shader_type spatial;
render_mode unshaded, blend_add, cull_back, depth_draw_never;
global uniform vec3 pal3;
global uniform float g_beat;
varying float along;

void vertex() {
	along = clamp((VERTEX.y + 11.0) / 22.0, 0.0, 1.0);
}

void fragment() {
	float edge = clamp(dot(normalize(NORMAL), VIEW), 0.0, 1.0);
	float density = smoothstep(0.0, 0.58, along) * pow(edge, 1.45);
	ALBEDO = mix(vec3(0.70, 0.81, 0.82), pal3, 0.24);
	ALPHA = density * (0.055 + g_beat * 0.018);
}
