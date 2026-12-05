class_name PlayKeys
extends RefCounted
## 游玩键位（唯一来源）。两个游玩模式都从这里取键，标题页提示也从这里生成，避免键位对不上。
##
##   内置演奏：数字键 1–0 = 十条乐器轨
##   导入歌曲（3 轨）：**每轨每个动作一个独立键**（动作 = 硬件输入，按错键算错击）
##       鼓   动作 1/2/3 → 1 2 3
##       吉他 动作 1/2/3 → 4 5 6
##       钢琴 动作 1/2   → 7 8      （钢琴只有 2 个动作，9 空置）
##   空格：宽松输入 —— 打「当前轨 / 最近一拍」，不区分动作（辅助用）
##   D / F / J：宽松输入 —— 打对应轨最近的音符（不区分动作）

const LANE_KEYS := [KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7, KEY_8, KEY_9, KEY_0]
## 导入歌曲（3 轨）的宽松别名键：打对应轨最近音符，不区分动作
const LANE_ALIASES := [KEY_D, KEY_F, KEY_J]
const STRIKE := KEY_SPACE

## 每条导入乐器轨的动作数量，标谱器与游玩共用。
const LANE_ACTIONS := [3, 3, 2]
## 动作矩阵：KEY_LANE_START[lane] + action → 数字键下标（1 起）
const KEY_LANE_START := [1, 4, 7]


static func chart_action_count(lane: int) -> int:
	return LANE_ACTIONS[lane] if lane >= 0 and lane < LANE_ACTIONS.size() else 0


static func chart_action(lane: int, action: int) -> int:
	return clampi(action, 0, maxi(0, chart_action_count(lane) - 1))


## 内置演奏：数字键 → 轨（0..9）
static func builtin_lane(keycode: int) -> int:
	return LANE_KEYS.find(keycode)


## 该轨第 action 个动作对应的键码（如鼓=KEY_1/2/3，吉他=KEY_4/5/6，钢琴=KEY_7/8）
static func action_key(lane: int, action: int) -> int:
	var digit := action_digit(lane, action)
	return LANE_KEYS[digit - 1] if digit > 0 else 0


## 该轨第 action 个动作的数字键（1 起），用于界面提示
static func action_digit(lane: int, action: int) -> int:
	if action < 0 or action >= chart_action_count(lane):
		return 0
	return KEY_LANE_START[lane] + action


## 数字键 → (lane, action)。无效/空位返回 (-1, -1)。
static func key_action(keycode: int) -> Vector2i:
	for lane in LANE_ACTIONS.size():
		for a in LANE_ACTIONS[lane]:
			if LANE_KEYS[KEY_LANE_START[lane] + a - 1] == keycode:
				return Vector2i(lane, a)
	return Vector2i(-1, -1)


## 导入歌曲：宽松别名键（D/F/J）→ 轨（0..2），不是返回 -1
static func imported_lane(keycode: int) -> int:
	return LANE_ALIASES.find(keycode)


## 该轨动作的按键提示，如 "1 2 3"
static func action_hint(lane: int) -> String:
	var parts: Array[String] = []
	for a in chart_action_count(lane):
		parts.append(str(action_digit(lane, a)))
	return " ".join(parts)


static func hint_builtin() -> String:
	return "数字键 1–0 跟主拍　·　点任意音轨加入演奏"


static func hint_imported() -> String:
	return "动作键：鼓 1/2/3　吉他 4/5/6　钢琴 7/8　·　空格打最近一拍"
