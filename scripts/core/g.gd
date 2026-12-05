extends Node
## 全局单例 G：色板、字体、全局 shader 参数、设置。
## 色板按段落切换，0.5 秒内插值；所有 3D 着色器读取同一组全局色板，所以整个画面一起换色。

const INK := Color("0A071D")
const PAPER := Color("FAF2E8")
const GOLD := Color("FECB7A")
const GOLD_DEEP := Color("F2A65A")
const GRAY := Color("A79FC6")

const PLAYER_COLORS: Array[Color] = [
	Color("FF4B5C"), Color("1ED6FF"), Color("B6F33C"),
	Color("FFB627"), Color("A66BFF"), Color("FF7AD1"),
]
## 形状名：圆、三角、方块、菱形、五角星、六边形。画 HUD 时用，颜色之外再区分一层。
const PLAYER_SHAPES: Array[String] = ["circle", "tri", "square", "diamond", "star", "hex"]
const CLASS_COLORS := {
	"drum": Color("FF6A2B"), "string": Color("2F6BFF"),
	"wind": Color("12C48B"), "key": Color("B25CFF"),
}

## 十条演奏轨的颜色。前四条是四位乐手的主轨，色相拉开：青、粉、紫、琥珀。
## 其余六条填在同一条色相弧上，明度和彩度一致。
const TRACK_COLORS: Array[Color] = [
	Color("54D0EC"), Color("FFB1E9"), Color("B7A8FF"), Color("FAC374"), Color("9BD6FF"),
	Color("D7A8F3"), Color("FB9EB8"), Color("FFBAB2"), Color("9DBDFE"), Color("F9A878"),
]

## c0、c1、c4 和强调色在所有段落里不变，段落只平移 c2、c3 的色相。
## c0 最深，c4 最亮，最后一个是强调色。
const PALETTES := {
	"title":   ["0A071D", "22194F", "6941A1", "D9A1F5", "FAF2E8", "FECB7A"],
	"intro":   ["0A071D", "22194F", "3F50AD", "B4B0FE", "FAF2E8", "FECB7A"],
	"verse":   ["0A071D", "22194F", "01628E", "87BFFE", "FAF2E8", "FECB7A"],
	"pre":     ["0A071D", "22194F", "5A47A8", "CAA6FF", "FAF2E8", "FECB7A"],
	"chorus":  ["0A071D", "22194F", "912E6E", "FE96B9", "FAF2E8", "FECB7A"],
	"bridge":  ["0A071D", "22194F", "016770", "39CEF3", "FAF2E8", "FECB7A"],
	"solo":    ["0A071D", "22194F", "9E2B32", "FE9D83", "FAF2E8", "FECB7A"],
	"final":   ["0A071D", "22194F", "972B5D", "FF98A8", "FAF2E8", "FECB7A"],
	"outro":   ["0A071D", "22194F", "6B409F", "DBA0F3", "FAF2E8", "FECB7A"],
	"results": ["0A071D", "22194F", "854A00", "EAAE50", "FAF2E8", "FECB7A"],
}

var pal: Array[Color] = []
var pal_to: Array[Color] = []
var pal_key := ""
var beat_pulse := 0.0         # 0..1，拍点瞬间为 1，指数衰减
var beat_phase := 0.0         # 0..1，当前拍内的进度
var separate_python := ""     # 用户指定的 Python 解释器（跑 demucs 分离），空则自动探测
var editor_covering := false  # 标谱器盖住舞台时为 true：暂停 3D 舞台与相机更新
var energy := 0.0             # 全队准确度驱动的 0..1
var offset_ms := 0            # 延迟补偿，校准得到
var flash := 0.0              # 全屏闪白，已经限制在光敏安全范围内
var shake := 0.0              # 相机震动，由命中和重音触发
var aberration := 0.0         # 色差强度

var _fonts: Dictionary = {}
var _flash_times: Array[float] = []
var _clock := 0.0
const SETTINGS := "user://settings.cfg"


func _ready() -> void:
	process_priority = -100
	for i in 6:
		pal.append(Color(PALETTES["title"][i]))
		pal_to.append(Color(PALETTES["title"][i]))
	pal_key = "title"
	_load_settings()
	_push_globals()


func set_palette(key: String, instant: bool = false) -> void:
	if not PALETTES.has(key) or key == pal_key:
		return
	pal_key = key
	for i in 6:
		pal_to[i] = Color(PALETTES[key][i])
		if instant:
			pal[i] = pal_to[i]


func _process(dt: float) -> void:
	_clock += dt
	var k := 1.0 - exp(-dt / 0.16)
	for i in 6:
		pal[i] = pal[i].lerp(pal_to[i], k)
	beat_pulse = maxf(0.0, beat_pulse - dt * 5.0)
	flash = maxf(0.0, flash - dt * 4.0)
	shake = maxf(0.0, shake - dt * 3.0)
	aberration = maxf(0.0, aberration - dt * 3.5)
	_push_globals()


func _push_globals() -> void:
	for i in 5:
		var c := pal[i].srgb_to_linear()
		RenderingServer.global_shader_parameter_set("pal%d" % i, Vector3(c.r, c.g, c.b))
	var a := pal[5].srgb_to_linear()
	RenderingServer.global_shader_parameter_set("accent", Vector3(a.r, a.g, a.b))
	RenderingServer.global_shader_parameter_set("g_beat", beat_pulse)
	RenderingServer.global_shader_parameter_set("g_beatp", beat_phase)
	RenderingServer.global_shader_parameter_set("g_energy", energy)


## 拍点：由 Conductor 或标题页的空闲节拍调用。
func punch(strength: float = 1.0) -> void:
	beat_pulse = maxf(beat_pulse, strength)


## 闪白。光敏安全：一秒内最多 3 次，强度不超过 0.35。
func flash_screen(amount: float = 0.3) -> void:
	var now := _clock
	_flash_times = _flash_times.filter(func(t): return now - t < 1.0)
	if _flash_times.size() >= 3:
		return
	_flash_times.append(now)
	flash = maxf(flash, minf(amount, 0.35))


func add_shake(v: float) -> void:
	shake = minf(1.0, maxf(shake, v))


func hex_linear(c: Color) -> Vector3:
	var l := c.srgb_to_linear()
	return Vector3(l.r, l.g, l.b)


## 字体：中文用得意黑，拉丁和数字用 Anton。得意黑没有的字形回退到系统黑体。
func font(kind: String = "cn") -> Font:
	if _fonts.has(kind):
		return _fonts[kind]
	var f: Font
	if kind == "num":
		var ff := FontFile.new()
		ff.load_dynamic_font("res://assets/fonts/Anton-Regular.ttf")
		var fv := FontVariation.new()
		fv.base_font = ff
		f = fv
	else:
		var ff2 := FontFile.new()
		ff2.load_dynamic_font("res://assets/fonts/SmileySans-Oblique.ttf")
		var sys := SystemFont.new()
		# macOS 黑体在前，Windows 的微软雅黑/黑体在后
		sys.font_names = PackedStringArray(["Hiragino Sans GB", "Heiti SC", "Arial Unicode MS",
				"Microsoft YaHei", "SimHei", "Noto Sans CJK SC"])
		ff2.fallbacks = [sys]
		f = ff2
	_fonts[kind] = f
	return f


func _load_settings() -> void:
	var c := ConfigFile.new()
	if c.load(SETTINGS) == OK:
		offset_ms = int(c.get_value("audio", "offset_ms", 0))
		separate_python = str(c.get_value("separate", "python", ""))


func save_settings() -> void:
	var c := ConfigFile.new()
	c.set_value("audio", "offset_ms", offset_ms)
	c.set_value("separate", "python", separate_python)
	c.save(SETTINGS)
