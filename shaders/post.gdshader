shader_type canvas_item;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear, repeat_disable;
uniform float flash = 0.0;

void fragment() {
	COLOR = vec4(texture(screen_tex, SCREEN_UV).rgb * (1.0 + 0.12 * flash), 1.0);
}
