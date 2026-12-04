// 墨线描边：反向外壳，沿屏幕方向外推固定像素宽度，远近粗细一致。
// radial 为真时用「顶点到中心的方向」代替法线，盒子这类硬边几何体的描边才不会在棱角处断开。
shader_type spatial;
render_mode unshaded, cull_front, depth_draw_opaque;

uniform vec4 line_color : source_color = vec4(0.078, 0.063, 0.169, 1.0);
uniform float width = 4.0;
uniform bool radial = false;
uniform float ghost : hint_range(0.0, 1.0) = 0.0;

void vertex() {
	vec4 clip = PROJECTION_MATRIX * (MODELVIEW_MATRIX * vec4(VERTEX, 1.0));
	vec3 view_dir = radial ? mat3(MODELVIEW_MATRIX) * VERTEX : MODELVIEW_NORMAL_MATRIX * NORMAL;
	vec4 delta = PROJECTION_MATRIX * vec4(view_dir, 0.0);
	// 先投影到像素空间再求方向，纵横边的墨线在宽屏上同样粗。
	vec2 pixel_dir = (delta.xy * clip.w - clip.xy * delta.w) * VIEWPORT_SIZE;
	pixel_dir /= max(length(pixel_dir), 0.00001);
	clip.xy += pixel_dir * width * 2.0 / VIEWPORT_SIZE * clip.w;
	POSITION = clip;
}

void fragment() {
	if (ghost > 0.0 && mod(floor(FRAGCOORD.x) + floor(FRAGCOORD.y), 2.0) < 1.0) {
		discard;
	}
	ALBEDO = line_color.rgb;
}
