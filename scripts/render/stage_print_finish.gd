@tool
extends CompositorEffect
## Finish the linear HDR scene after transparencies and before engine Bloom.

const FINISH := preload("res://shaders/stage_print_finish.glsl")

var _device: RenderingDevice
var _shader: RID
var _pipeline: RID


func _init() -> void:
	effect_callback_type = EFFECT_CALLBACK_TYPE_POST_TRANSPARENT
	access_resolved_color = true


func _render_callback(stage: int, data: RenderData) -> void:
	if stage != EFFECT_CALLBACK_TYPE_POST_TRANSPARENT:
		return
	if _device == null:
		_device = RenderingServer.get_rendering_device()
		if _device == null:
			return
		var spirv: RDShaderSPIRV = FINISH.get_spirv()
		if spirv == null or not spirv.compile_error_compute.is_empty():
			push_error("Stage print compute shader could not be loaded")
			return
		_shader = _device.shader_create_from_spirv(spirv)
		if _shader.is_valid():
			_pipeline = _device.compute_pipeline_create(_shader)
	var buffers := data.get_render_scene_buffers() as RenderSceneBuffersRD
	if buffers == null or not _pipeline.is_valid():
		return
	var size := buffers.get_internal_size()
	if size.x <= 0 or size.y <= 0:
		return
	for view in buffers.get_view_count():
		var color := buffers.get_color_layer(view)
		if not color.is_valid():
			continue
		var image := RDUniform.new()
		image.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
		image.binding = 0
		image.add_id(color)
		var bindings := UniformSetCacheRD.get_cache(_shader, 0, [image])
		if not bindings.is_valid():
			continue
		var commands := _device.compute_list_begin()
		_device.compute_list_bind_compute_pipeline(commands, _pipeline)
		_device.compute_list_bind_uniform_set(commands, bindings, 0)
		_device.compute_list_dispatch(commands, ceili(size.x / 8.0), ceili(size.y / 8.0), 1)
		_device.compute_list_end()


func _notification(what: int) -> void:
	if what != NOTIFICATION_PREDELETE or _device == null or not _shader.is_valid():
		return
	# The pipeline and cached uniform sets are released with their shader.
	var device := _device
	var shader := _shader
	RenderingServer.call_on_render_thread(func(): device.free_rid(shader))
