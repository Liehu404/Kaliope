extends Node
## 全局单例 G：色板、字体、全局 shader 参数、设置。
## 色板按段落切换，0.5 秒内插值；所有 3D 着色器读取同一组全局色板，所以整个画面一起换色。

const INK := Color("14102B")
const PAPER := Color("FFF6E5")
const GOLD := Color("FFD84A")
const GOLD_DEEP := Color("FF9F1C")
const GRAY := Color("8F8AA8")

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

## c0 最深 … c4 最亮，最后一个是强调色。
const PALETTES := {
	"title":  ["0D1317", "28383D", "537174", "9BD7CE", "E9F1ED", "EDCC8C"],
	"intro":  ["0D1317", "28383D", "537174", "9FCBD4", "E9F1ED", "EDCC8C"],
	"verse":  ["0D1317", "28383D", "537174", "99B4B8", "E9F1ED", "EDCC8C"],
	"pre":    ["0D1317", "28383D", "537174", "BAD0AC", "E9F1ED", "EDCC8C"],
	"chorus": ["0D1317", "28383D", "537174", "C1DCD3", "E9F1ED", "EDCC8C"],
	"bridge": ["0D1317", "28383D", "537174", "8299AA", "E9F1ED", "EDCC8C"],
	"solo":   ["0D1317", "28383D", "537174", "CABBA0", "E9F1ED", "EDCC8C"],
	"final":  ["0D1317", "28383D", "537174", "AEDAD7", "E9F1ED", "EDCC8C"],
	"outro":  ["0D1317", "28383D", "537174", "97ABAB", "E9F1ED", "EDCC8C"],
	"results": ["0D1317", "28383D", "537174", "D5CBAD", "E9F1ED", "EDCC8C"],
}

var pal: Array[Color] = []
var pal_to: Array[Color] = []
var pal_key := ""
var beat_pulse := 0.0         # 0..1，拍点瞬间为 1，指数衰减
var beat_phase := 0.0         # 0..1，当前拍内的进度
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
		sys.font_names = PackedStringArray(["Hiragino Sans GB", "Heiti SC", "Arial Unicode MS"])
		ff2.fallbacks = [sys]
		f = ff2
	_fonts[kind] = f
	return f


func _load_settings() -> void:
	var c := ConfigFile.new()
	if c.load(SETTINGS) == OK:
		offset_ms = int(c.get_value("audio", "offset_ms", 0))


func save_settings() -> void:
	var c := ConfigFile.new()
	c.set_value("audio", "offset_ms", offset_ms)
	c.save(SETTINGS)
