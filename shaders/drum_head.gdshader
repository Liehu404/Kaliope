shader_type spatial;
render_mode unshaded, cull_back;
global uniform vec3 accent;
global uniform float g_beat;
uniform vec4 lacquer : source_color = vec4(1.0,0.38,0.1,1.0);
uniform float hit = 0.0;
uniform float radius = 0.6;
varying vec2 head;
void vertex() {
	head = VERTEX.xy / radius;
}
void fragment() {
	float r = length(head);
	float a = atan(head.y, head.x);
	float aa = max(fwidth(r), 0.002);
	vec3 pigment = mix(lacquer.rgb * 0.38, lacquer.rgb, smoothstep(-0.8,0.7, head.y - head.x * 0.4));
	float grooves = 1.0 - smoothstep(0.025, 0.025 + aa * 12.0, abs(fract(r * 12.0) - 0.5));
	pigment *= 1.0 - 0.19 * grooves * smoothstep(0.25,0.68,r);
	float rim = smoothstep(0.83,0.83 + aa,r) * (1.0 - smoothstep(0.91,0.91 + aa,r));
	float ticks = smoothstep(0.45,0.6,cos(24.0 * a)) * rim;
	pigment = mix(pigment, vec3(1.0,0.89,0.70), 0.85 * ticks);
	float membrane = 1.0 - smoothstep(0.03,0.075,abs(r - (1.0 - hit) * 1.18));
	ALBEDO = pigment * (1.0 + 0.08 * g_beat) + accent * hit * membrane + vec3(hit * 0.22);
}
