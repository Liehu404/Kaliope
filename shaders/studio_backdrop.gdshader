shader_type canvas_item;
uniform float reveal = 1.0;
void fragment() {
	COLOR = vec4(mix(vec3(0.045, 0.055, 0.061), vec3(0.12, 0.15, 0.15), 1.0 - UV.y), reveal);
}
