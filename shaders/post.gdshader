shader_type canvas_item;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear, repeat_disable;
uniform float vignette : hint_range(0.0, 0.5) = 0.18;

uniform float flash = 0.0;

void fragment() {
	vec2 p = SCREEN_UV * 2.0 - 1.0;
	float falloff = smoothstep(0.3, 1.8, dot(p, p));
	COLOR = vec4(texture(screen_tex, SCREEN_UV).rgb * (1.0 - vignette * falloff + 0.12 * flash), 1.0);
}
