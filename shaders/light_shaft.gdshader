shader_type spatial;
render_mode unshaded, blend_add, cull_back, depth_draw_never;
global uniform vec3 pal3;
global uniform float g_beat;
uniform vec4 shaft_tint : source_color = vec4(0.70, 0.81, 0.82, 1.0);
uniform float volume = 1.0;
varying float along;

void vertex() {
	along = clamp((VERTEX.y + 11.0) / 22.0, 0.0, 1.0);
}

void fragment() {
	float edge = clamp(dot(normalize(NORMAL), VIEW), 0.0, 1.0);
	float density = smoothstep(0.0, 0.58, along) * pow(edge, 1.45);
	ALBEDO = mix(shaft_tint.rgb, pal3, 0.24);
	ALPHA = density * (0.076 + g_beat * 0.024) * volume;
}
