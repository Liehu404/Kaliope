#[compute]
#version 450

layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
layout(set = 0, binding = 0, rgba16f) uniform image2D scene_hdr;

void main() {
	ivec2 pixel = ivec2(gl_GlobalInvocationID.xy);
	ivec2 size = imageSize(scene_hdr);
	if (any(greaterThanEqual(pixel, size))) {
		return;
	}

	vec4 sample_color = imageLoad(scene_hdr, pixel);
	vec3 rgb = max(sample_color.rgb, vec3(0.0));
	float luminance = dot(rgb, vec3(0.2126, 0.7152, 0.0722));
	// Roll highlights into the paper white while leaving energy for Bloom.
	float hot = max(0.0, luminance - 0.72);
	float shoulder = luminance - hot + hot / (1.0 + 0.63 * hot);
	rgb *= shoulder / max(0.00001, luminance);
	vec2 uv = (vec2(pixel) + 0.5) / vec2(size) * 2.0 - 1.0;
	float edge = smoothstep(0.37, 1.7, dot(uv, uv));
	imageStore(scene_hdr, pixel, vec4(rgb * mix(1.0, 0.948, edge), sample_color.a));
}
