class_name PlayKeys
extends RefCounted
## 游玩键位（唯一来源）。两个游玩模式都从这里取键，标题页提示也从这里生成，避免键位对不上。
##
##   乐器轨：数字键 1–0（与内置「开始演奏」的十条轨一致）
##   导入歌曲是三轨，额外接受 D / F / J 作为 1 / 2 / 3 的别名（老玩家习惯）
##   空格：两个模式都是「跟主拍 / 打最近的一拍」
##   标谱器里另有一套动作键（A / S / D），见 editor/song_editor.gd 的 SUB_TRACKS

const LANE_KEYS := [KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7, KEY_8, KEY_9, KEY_0]
## 导入歌曲（3 轨）的别名键
const LANE_ALIASES := [KEY_D, KEY_F, KEY_J]
const STRIKE := KEY_SPACE


## 内置演奏：数字键 → 轨（0..9）
static func builtin_lane(keycode: int) -> int:
	return LANE_KEYS.find(keycode)


## 导入歌曲：数字键或别名 → 轨（0..2），不是轨键返回 -1
static func imported_lane(keycode: int) -> int:
	var l := LANE_KEYS.find(keycode)
	if l >= 0 and l < 3:
		return l
	return LANE_ALIASES.find(keycode)


static func hint_builtin() -> String:
	return "数字键 1–0 跟主拍　·　点任意音轨加入演奏"


static func hint_imported() -> String:
	return "数字键 1–3 或 D / F / J 打拍　·　空格打最近的一拍"
