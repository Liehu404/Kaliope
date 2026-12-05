@tool
class_name HudSlots
extends RefCounted
## 十条轨道里同一时刻只展开五条。谁进槽由"此刻最该看见"决定：按住的、刚弹过的、主拍指向的、
## 马上有音符的优先。进槽后至少停留 DWELL 秒，离槽还要被别的轨道明显压过，所以不会来回跳。
## 本类只管状态和动画系数，绘制在 Hud 里。

const COUNT := 5
const DWELL := 2.4
const STAY_BONUS := 22.0
const REPICK := 0.2
## 被操作的行比其他行高出的权重，行高比例约为 1 : 1.95。
const ACTIVE_WEIGHT := 0.95
const LOOK_AHEAD := 8.0

var n := 0
var vis := PackedFloat32Array()        # 每条轨道的展开程度 0..1，行高据此伸缩
var grow := PackedFloat32Array()       # 每条轨道的放大程度 0..1，只有被操作的那条接近 1
var dot_x := PackedFloat32Array()      # 折叠小圆点的横坐标，平滑移动
var wanted := PackedByteArray()        # 目标：是否展开
var dwell := PackedFloat32Array()
var last_hit := PackedFloat32Array()   # 每条轨道上次起音的时刻
var focus := -1
var last_strike_t := -99.0
var last_strike_lane := -1
var _focus_since := 0.0
var _next_pick := 0.0
var _placed := false


func setup(count: int) -> void:
	n = count
	for arr: PackedFloat32Array in [vis, grow, dot_x, dwell, last_hit]:
		arr.resize(n)
	wanted.resize(n)
	last_hit.fill(-99.0)
	_placed = false


func note_strike(lane: int, now: float) -> void:
	last_hit[lane] = now
	last_strike_t = now
	last_strike_lane = lane


## 从 events 的游标位置起，到下一个音符还有几拍。正在发声的长音距离为 0，没有后续音符返回 INF。
static func next_distance(events: Array, cursor: int, beat: float) -> float:
	if cursor > 0 and cursor - 1 < events.size():
		var prev: Dictionary = events[cursor - 1]
		if float(prev.beat) + float(prev.length) > beat:
			return 0.0
	if cursor < events.size():
		return maxf(0.0, float(events[cursor].beat) - beat)
	return INF


func _score(i: int, now: float, tracks: Array, starts: PackedInt32Array, beat: float,
		held: Dictionary, guide_lane: int, guide_beat: float, pads: Dictionary) -> float:
	var s := 0.0
	if held.has(i):
		s += 100.0
	var since := now - last_hit[i]
	if since < 4.0:
		s += 60.0 * (1.0 - since / 4.0)
	if i == guide_lane and guide_beat - beat < 6.0:
		s += 70.0
	if i == focus:
		s += 500.0
	var cursor := starts[i] if i < starts.size() else 0
	var d := next_distance(tracks[i].events, cursor, beat)
	if d < LOOK_AHEAD:
		s += 45.0 * (1.0 - d / LOOK_AHEAD)
	if pads.values().has(i):
		s += 30.0
	return s


func _pick(now: float, tracks: Array, starts: PackedInt32Array, beat: float, held: Dictionary,
		guide_lane: int, guide_beat: float, pads: Dictionary) -> void:
	var order := []
	for i in n:
		var s := _score(i, now, tracks, starts, beat, held, guide_lane, guide_beat, pads)
		if wanted[i] == 1:
			s += STAY_BONUS
			if dwell[i] < DWELL:
				s += 1000.0
		order.append([s, i])
	order.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0] or (a[0] == b[0] and a[1] < b[1]))
	var chosen := PackedByteArray()
	chosen.resize(n)
	for k in mini(COUNT, n):
		chosen[order[k][1]] = 1
	for i in n:
		if chosen[i] == 1 and wanted[i] == 0:
			dwell[i] = 0.0
		wanted[i] = chosen[i]


## 被操作的轨道放大：按住的和刚弹过的接管，同一时刻最多每秒换一次。玩家停手三秒后恢复均匀，
## 主拍的提示由空格提示牌和金色菱形承担，不靠放大。
func _update_focus(now: float, held: Dictionary) -> void:
	var want := -1
	if not held.is_empty():
		want = last_strike_lane if held.has(last_strike_lane) else int(held.keys()[0])
	elif now - last_strike_t < 3.0:
		want = last_strike_lane
	if want < 0:
		if focus >= 0 and now - last_strike_t >= 3.0:
			focus = -1
		return
	if want != focus and (focus < 0 or now - _focus_since >= 1.0):
		focus = want
		_focus_since = now


func update(dt: float, now: float, tracks: Array, starts: PackedInt32Array, beat: float,
		held: Dictionary, guide_lane: int, guide_beat: float, pads: Dictionary) -> void:
	if n == 0:
		return
	_update_focus(now, held)
	for i in n:
		dwell[i] += dt
	if now >= _next_pick or not _placed:
		_next_pick = now + REPICK
		_pick(now, tracks, starts, beat, held, guide_lane, guide_beat, pads)
	var k_vis := 1.0 - exp(-dt * 6.0)
	var k_grow := 1.0 - exp(-dt * 7.0)
	var k_dot := 1.0 - exp(-dt * 12.0)
	var folded := 0
	for i in n:
		var target := float(wanted[i])
		vis[i] = target if not _placed else lerpf(vis[i], target, k_vis)
		grow[i] = lerpf(grow[i], 1.0 if i == focus and wanted[i] == 1 else 0.0, k_grow)
		var slot_x := float(folded)
		if wanted[i] == 0:
			folded += 1
		else:
			slot_x = float(folded)
		dot_x[i] = slot_x if not _placed else lerpf(dot_x[i], slot_x, k_dot)
	_placed = true


## 每条轨道在行高分配里的权重。
func weight(i: int) -> float:
	return vis[i] * (1.0 + ACTIVE_WEIGHT * grow[i])
