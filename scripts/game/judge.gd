class_name Judge
extends RefCounted
## 判定（设计文档第 8 节）。参数外置在 data/difficulty.json，缺失时用聚会档默认值。
## 偏差 = 命中时刻 − 目标拍点，已扣校准延迟。早了延后到拍点出声，晚了立刻出声。

static var cfg := {
	"perfect_ms": 40.0, "normal_ms": 100.0, "soft_ms": 180.0, "max_ms": 300.0,
	"soft_cents": 15.0, "max_cents": 40.0, "ghost_vol": 0.3, "approach_beats": 2.0,
	"max_pads": 4,
}
static var _loaded := false


static func load_cfg() -> void:
	if _loaded:
		return
	_loaded = true
	if not FileAccess.file_exists("res://data/difficulty.json"):
		return
	var txt := FileAccess.get_file_as_string("res://data/difficulty.json")
	if txt == "":
		return
	var j: Variant = JSON.parse_string(txt)
	if j is Dictionary and j.has("party"):
		for k in (j["party"] as Dictionary):
			cfg[k] = j["party"][k]


## 返回：tier(perfect|normal|soft|weak|miss)、dev(ms)、early、cents(带符号，早为正)、
## quality(0..1)、delay(秒，早于拍点时才有)、bus(Inst|Thin|Dull)、vol(0..1)
static func evaluate(dev_ms: float, safe: bool = false) -> Dictionary:
	load_cfg()
	var a := absf(dev_ms)
	var early := dev_ms < 0.0
	var r := {"tier": "normal", "dev": dev_ms, "early": early, "cents": 0.0, "quality": 0.8,
			"delay": 0.0, "bus": "Inst", "vol": 1.0}
	if a <= cfg["perfect_ms"]:
		r["tier"] = "perfect"
		r["quality"] = 1.0
	elif a <= cfg["normal_ms"]:
		r["tier"] = "normal"
		r["quality"] = 0.8
	elif a <= cfg["soft_ms"]:
		r["tier"] = "soft"
		var k: float = (a - cfg["normal_ms"]) / (cfg["soft_ms"] - cfg["normal_ms"])
		r["quality"] = lerpf(0.55, 0.38, k)
		r["cents"] = lerpf(0.0, cfg["soft_cents"], k)
	elif a <= cfg["max_ms"]:
		r["tier"] = "weak"
		var k2: float = (a - cfg["soft_ms"]) / (cfg["max_ms"] - cfg["soft_ms"])
		r["quality"] = lerpf(0.3, 0.15, k2)
		r["cents"] = lerpf(cfg["soft_cents"], cfg["max_cents"], k2)
	else:
		r["tier"] = "miss"
		r["quality"] = 0.0
		return r
	if safe:
		# 安全练习：没有惩罚，只加奖励
		r["cents"] = 0.0
		r["quality"] = maxf(r["quality"], 0.8)
	elif a > cfg["normal_ms"]:
		r["bus"] = "Thin" if early else "Dull"
		r["vol"] = 0.88
		r["cents"] = r["cents"] if early else -r["cents"]
	if early:
		r["delay"] = a / 1000.0
	return r


## 力度：加速度峰值的对数映射，0..1 → 音量倍率 0.55..1.15
static func power_gain(power: float) -> float:
	var p := clampf(power, 0.0, 1.0)
	return 0.55 + 0.6 * (log(1.0 + 9.0 * p) / log(10.0))
