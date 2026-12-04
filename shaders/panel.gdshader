shader_type spatial;
render_mode unshaded, cull_back;
global uniform vec3 pal0;
global uniform vec3 pal1;
global uniform vec3 accent;
global uniform float g_beat;
uniform vec2 origin;
uniform float hit_age = 2.0;
uniform float strength = 0.0;
varying vec2 sheet;
void vertex() {
	sheet = VERTEX.xy;
}
void fragment() {
	float sweep = sheet.y + sheet.x * 0.24;
	vec3 ink = mix(vec3(0.007, 0.009, 0.026), pal0, 0.38);
	vec3 col = mix(ink, pal1 * 0.12 + ink, smoothstep(-1.8, 2.4, sweep));
	float rules = abs(fract(sweep * 8.0) - 0.5);
	col += pal1 * 0.075 * (1.0 - smoothstep(0.0, 0.08, rules)) * smoothstep(0.2, 1.9, abs(sheet.x));
	float r = length(sheet - origin);
	float front = r - hit_age * 5.8;
	float line = 1.0 - smoothstep(0.015, 0.045, abs(front));
	float tail = exp(-max(-front, 0.0) * 8.0) * step(front, 0.0);
	col += accent * strength * (line * 0.55 + tail * 0.14) * exp(-hit_age * 3.0);
	float rail = 1.0 - smoothstep(0.01, 0.023, abs(sweep + 1.86));
	col += accent * rail * (0.18 + g_beat * 0.42);
	ALBEDO = col;
}
