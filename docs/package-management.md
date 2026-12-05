# Kaliope 包体管理规范

适用于桌面和大屏版本的资源入库、导出、容量对比和发行验收。仓库资源包、玩家下载包、安装体积和运行内存分别记录。Godot 项目当前没有提交 `export_presets.cfg`，以下预设和决策阈值是初始规范，发行预设在确定目标平台后提交。

## 体积口径与基线

统一报告精确字节数及 MiB，1 MiB 为 1,048,576 字节。同平台、同架构、同 Godot 版本、同模板和同预设之间做差。PCK 衡量游戏资源，下载包和安装体积还取决于引擎模板、架构、压缩和签名。启动内存和演奏峰值内存按设备实测。

2026-12-04 在本机 Godot 4.7.2 以当前工作树测量。以下源文件统计按文件内容字节求和，排除了 `.import` 和 `.uid`。

| 项目 | 测量值 |
|---|---:|
| 音频源文件合计 | 14.75 MiB |
| 现场声部 `audio/live/`，含旧版过门 WAV | 5.40 MiB |
| 采样 `audio/samples/` | 3.96 MiB |
| 旧版乐句 `audio/phrases/` | 2.73 MiB |
| 铺底 `audio/bed.ogg` | 2.48 MiB |
| 字体及其资源 | 2.67 MiB |
| 乐队 GLB | 1.35 MiB |

| 临时审计包 | 字节数 | MiB |
|---|---:|---:|
| 桌面 PCK，保留旧版乐句和过门音频 | 15,289,028 | 14.58 |
| 同预设，排除旧版乐句和过门音频 | 11,901,312 | 11.35 |
| 体积差 | 3,387,716 | 3.23 |

两次测量都排除了本地与第三方编辑器插件、测试和离线工具。11.35 MiB 的包从空目录加载，内置伴奏和 104 个现场声部资源均能加载。当时的发行包尚未通过字体验收。

2026-12-06 使用 Godot 4.7.2 重新导出融合版本。原过滤口径为 41,832,264 字节（39.89 MiB），新增运行资源包括奶蛙蒙皮、舞台材质和节拍贴图。进一步排除旧乐队模型及其建模预览后为 20,622,848 字节（19.67 MiB）。

加入《最终音轨》后，以排除旧乐队模型的同一预设导出 29,320,068 字节（27.96 MiB），增加 8,697,220 字节（8.29 MiB）。增量主要为一首完整演出的四条同步 OGG。在空目录加载审计包，四键和单按钮路线均通过 69 个任务。

八轨按 Tag 发声版保留独立铺底与 16 条原声切片流，17 个 OGG 源文件合计 29,799,862 字节（28.42 MiB）。切片保留立体声原录音与每轨独立判定。这部分体积已超过基础包目标。

以 **15 MiB** 作为首个桌面基础 PCK 的容量目标。同口径比上一个已验收 PCK **增加超过 1 MiB 或 10%** 时，在变更记录写明新增资源、玩法用途和体积差。新增内置曲目、语言或平台版本时，先更新预算和基线。

## 哪些资源随游戏分发

| 资源 | 管理方式 |
|---|---|
| `scenes/`、运行脚本、着色器、GLB 和字体 | 随基础包分发。模型连同运行需要的依赖和导入设置一起维护 |
| `data/song.json` | 当前 [Clock](../scripts/core/clock.gd) 通过 `FileAccess` 读取，预设显式包含 `data/*.json`，包内验证原始路径可读 |
| `data/live_score.json`、`data/live_voices.json`、`audio/live/*.ogg` | 随内置曲目分发。声部文件按动态路径加载，确认资源包里有每个声部定义引用的 OGG |
| `audio/final_track/*.ogg` | 《最终音轨》的独立铺底与八对交错的原声切片，与段落表、Tag 表一起分发 |
| `audio/bed.ogg`、`audio/samples/` | 保留铺底和采样。采样缓存按名称动态查找 OGG 和 WAV，缩包前核对现有模式的样本名 |
| `audio/phrases/`、`audio/live/vamp_*.wav` | 保留在仓库供旧版复现。当前发行候选可排除这两组资源，启用旧玩法时重新核对依赖 |
| `docs/`、`tests/`、`tools/`、`third_party/`、本地 `addons/` | 开发和编辑器材料。正式预设按路径排除，插件许可留在仓库 |
| `assets/band/figures/`、`assets/band/gear/`、`assets/band/*.glb` | 旧乐队模型、建模源和预览。保存在仓库，当前候选包排除这三类文件 |
| 导入歌曲和本地设置 | 运行时写入 `user://songs/`、`user://settings.cfg`，与发行资源分开存放 |

以“导出项目内所有资源”加路径排除作为初始预设，便于覆盖按 ID 拼接路径的音频。使用“导出选定场景及其依赖”时，另行加入动态资源并验证包内清单。JSON 包含过滤器用于原始文件读取，不能替代对已导入资源的路径验证。 [Godot 4.7 导出资源与过滤器](https://docs.godotengine.org/en/4.7/tutorials/export/exporting_projects.html)

### 初始预设过滤器

在 **项目 → 导出 → Resources** 配置。每次删减资源后，从空目录启动 PCK 或发行包验收。

```text
Include: data/*.json
Exclude: docs/*,tests/*,tools/*,third_party/*,addons/*,audio/phrases/*,audio/live/vamp_*.wav,assets/band/figures/*,assets/band/gear/*,assets/band/*.glb
```

**字体。** 标题、谱面和标谱器直接预载 Godot 导入的字体与 `chinese.tres`，发行包按资源路径加载。验收覆盖舞台大字、动态总谱、导入界面及导入歌名。见 [G.font()](../scripts/core/g.gd)。

**导入曲目的音效检查。** 鼓使用 `audio/samples/` 的底鼓、军鼓和踩镲，贝斯及键盘动作使用 `audio/live/` 的对应音高。只补音符片段的路径和采样补声的路径均要验证。见 [三轨演奏](../scripts/game/chart_performance.gd)。

## 新增和优化资源

- **音频**　长伴奏和较长声部优先沿用 Ogg Vorbis。短打击音可保留 WAV 或比较 WAV 导入压缩与 OGG。修改采样率、声道、压缩或文件格式后，实听起音、尾音、循环接缝和十轨同时演奏，记录峰值响度和设备负载。 [Godot 4.7 音频导入](https://docs.godotengine.org/en/4.7/tutorials/assets_pipeline/importing_audio_samples.html)
- **模型和贴图**　沿用 GLB 和共享材质。同一模型优先复用场景实例。新增较大贴图时先核对目标画面中的显示尺寸、压缩格式和 VRAM 用量。修改模型后检查轮廓、关节和材质替换。
- **字体**　当前中文与拉丁数字分别使用项目内字体。做子集前验收曲名、曲目导入、标谱工具以及系统字体回退，保留字体授权和分发所需文件。
- **生成资源**　改伴奏、原谱或采样后同步生成总谱、声部索引和现场 OGG。删减先查场景引用、字符串构造路径和谱面引用，再测包内加载。保留原始可编辑素材和生成方法的来源记录。
- **许可**　引入第三方素材时记录名称、来源、版本和授权，随发行物附带所需许可文本。发行前核对字体、音频、模型和插件的分发范围。

## 版本控制与导出

提交 `export_presets.cfg`、资源源文件、`.import` 设置和 `.uid`。构建产物写到忽略目录 `build/` 或 `export/`。本地导入缓存、`.godot/export_credentials.cfg`、签名证书及密码由本地或构建环境管理。若为 macOS 目标，分别记录架构和实际分发容器类型。 [Godot 4.7 导出配置与凭据](https://docs.godotengine.org/en/4.7/tutorials/export/exporting_projects.html#configuration-files)

项目设置中创建实际目标平台预设后，以本机安装的同版本模板运行以下命令。`Desktop Release` 是示例预设名，发行命令的输出扩展名按目标平台选择。

```sh
mkdir -p build
godot --version
godot --headless --path . --import
godot --headless --path . --export-pack "Desktop Release" build/kaliope.pck

# 示例使用 Windows 桌面目标
godot --headless --path . --export-release "Desktop Release" build/Kaliope.exe

wc -c < build/kaliope.pck
shasum -a 256 build/kaliope.pck
```

在仓库之外的空目录检查 PCK，避免缺失资产被源目录补齐。真实发行物还应在目标系统上直接启动。PCK 用于资源审计、补丁或按需内容，当前基础曲目按离线可用验收。启用增量包时保留实际发行的基准 PCK 和校验值，并测试版本匹配、覆盖和回退。 [Godot 4.7 PCK 与补丁](https://docs.godotengine.org/en/4.7/tutorials/export/exporting_pcks.html)

```sh
audit_dir="$(mktemp -d)"
godot --path "$audit_dir" --main-pack "$(pwd)/build/kaliope.pck"
```

## 发行验收记录

1. 记录 Git 提交、引擎和模板版本、目标系统与架构、预设名、PCK 字节数、下载包字节数、解包后体积和校验值。记录筛选规则以及同口径基线差值。
2. 在目标设备启动候选包。检查舞台、模型、字体和十轨总谱，走一遍开始、演奏、曲终、重开和退出。分别验证键鼠与目标手柄，有声验收铺底、自由补奏和多轨同拍。核对包内所有现场声部都能加载。
3. 用临时导入曲测试 WAV 建议谱面、三轨播放、命中音效、标谱保存以及下次启动读回。检查日志里的缺文件、字体加载、音频解码和脚本错误。
4. 留存通过验收的发行物、PCK 和 SHA-256。保留上一个可用版本，便于发布失败时回退。
