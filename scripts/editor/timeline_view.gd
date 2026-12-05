class_name TimelineView
extends RefCounted
## 标谱器的时间窗：把「歌曲秒」和「屏幕 x」互相换算，并负责平移/缩放/跟随。
##
## 设计要点（解决标记点漂移）：
##   - 所有绘制和命中测试都用同一个 anchor 与同一个 scroll 值，所以蓝线画在哪里、点哪里就是哪里；
##   - paused 时，时间窗由 scroll 单独决定，鼠标拖动只改 scroll，画面不会因为音频位置跳动而跳；
##   - playing 时，时间窗跟随播放头（clock 时间），但 drag_offset 抵消「按下平移时」的位移，
##     松手后继续跟随，不会因为手一松就跳回。
##
## 坐标约定：
##   x(time)      = head_w + (time - anchor()) / span * (width - head_w)
##   anchor()      = scroll + span * lead           （scroll = 视窗左端对应的时间）
##   time_at(x)   = scroll + (x - head_w) / (width - head_w) * span

var duration := 0.0
var bpm := 120.0
var span := 6.0
var scroll := 0.0            # 视窗左端时间（秒）
var playing := false
var play_time := 0.0         # 跟随播放时播放头的时间
var lead := 0.50             # 播放头在视窗中的位置比例（0..1）
var drag_offset := 0.0       # 平移时抵消到播放头跟随上的位移
var _last_width := 1000.0

const HEAD_W := 230.0
const MIN_SPAN := 1.0
const MAX_SPAN := 120.0


func follow(time: float) -> void:
	playing = true
	play_time = time
	drag_offset = 0.0
	_anchor_play()


func unfollow(time: float) -> void:
	playing = false
	play_time = time
	drag_offset = 0.0
	_anchor_at(time, span * 0.5)


func anchor() -> float:
	return scroll + span * (lead if playing else 0.5) + drag_offset


## 视窗左端时间
func view_start() -> float:
	return scroll


func view_end() -> float:
	return scroll + span


## 平移：让视窗左端 = start；并在播放时同步抵消跟随
func pan_to(start: float) -> void:
	var s := clampf(start, 0.0, maxf(0.0, duration - span * 0.02))
	scroll = s
	if playing:
		# 保持播放头在视窗里的位置不变：anchor 应为 play_time
		drag_offset = play_time - s - span * lead


func pan_by(dt: float) -> void:
	pan_to(scroll + dt)


## 把某个时间放到视窗的固定位置（暂停时用来「修正可见时间条的位置」）
func center_on(time: float, rel: float = 0.5) -> void:
	var s := clampf(time - span * rel, 0.0, maxf(0.0, duration - span * 0.02))
	scroll = s
	if playing:
		drag_offset = play_time - s - span * lead


## 以鼠标所在的时间为锚缩放：缩完后鼠标下仍是同一个时间
func zoom_at(time_under_mouse: float, mouse_rel: float, factor: float) -> void:
	var new_span := clampf(span * factor, MIN_SPAN, MAX_SPAN)
	span = new_span
	# 直接设定 scroll，不再走 pan_to（播放中 pan_to 会再抵消一次 drag_offset）
	scroll = clampf(time_under_mouse - new_span * mouse_rel, 0.0, maxf(0.0, duration - new_span * 0.02))
	if playing:
		drag_offset = play_time - scroll - new_span * lead


func set_width(w: float) -> void:
	_last_width = w


func x_of(time: float, width: float) -> float:
	return HEAD_W + (time - anchor()) / span * maxf(1.0, width - HEAD_W)


func time_at(x: float, width: float) -> float:
	return anchor() + (x - HEAD_W) / maxf(1.0, width - HEAD_W) * span


func px_per_sec(width: float) -> float:
	return maxf(1.0, width - HEAD_W) / span


func _anchor_play() -> void:
	# 播放中：play_time 在视窗的 lead 位置
	var center := play_time + drag_offset
	scroll = clampf(center - span * lead, 0.0, maxf(0.0, duration - span * 0.02))


func _anchor_at(time: float, lead_s: float) -> void:
	scroll = clampf(time - lead_s, 0.0, maxf(0.0, duration - span * 0.02))


## 每帧调用：播放中跟随 play_time（若离上次很远会重新定位，避免抖动）
func tick(p: float) -> void:
	if playing:
		play_time = p
		var desired := p + drag_offset - span * lead
		# 平滑跟踪：目标位置与当前偏差超过 2 像素才快速追，否则微调
		var diff := desired - scroll
		scroll += diff if absf(diff) * px_per_sec(_last_width) > 2.0 else diff * 0.25
		scroll = clampf(scroll, 0.0, maxf(0.0, duration - span * 0.02))
