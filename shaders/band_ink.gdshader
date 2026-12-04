shader_type spatial;
render_mode unshaded, cull_disabled;
uniform vec4 pigment : source_color;
uniform float figure = 0.0;
global uniform vec3 accent;
global uniform vec3 pal3;
varying vec3 normal_world;
void vertex() { normal_world = MODEL_NORMAL_MATRIX * NORMAL; }
void fragment() {
	vec3 n = normalize(normal_world);
	float l = dot(n, normalize(vec3(-0.52, 0.73, 0.48)));
	float lit = 0.34 + 0.39 * step(-0.18,l) + 0.27 * step(0.46,l);
	float edge = 1.0 - abs(dot(normalize(NORMAL),VIEW));
	float back = smoothstep(0.25,0.8,dot(n,normalize(vec3(0.66,0.55,-0.7))));
	vec3 col = pigment.rgb * lit;
	col += mix(pal3,vec3(0.86,0.91,0.96),0.72) * step(0.66,edge) * (0.06 + 0.16 * back);
	col += mix(pal3,vec3(0.74,0.86,0.87),0.67) * back * (0.09 + figure * 0.07);
	ALBEDO = col;
}
