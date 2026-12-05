# Kaliope 开发规范

适用于 Kaliope 的场景、美术、代码、音频和谱面开发。当前产品入口是 [main.tscn](../scenes/main.tscn) 的单人及双人乐团合奏，导入歌曲和三轨标谱也是现有功能。主玩法规则以[乐团制作规格](ensemble-performance-spec.md)和[全曲演奏手册](ensemble-play.md)为准，旧版自由演奏沿用[现场演奏需求](live-performance.md)，美术以 [美术方向](art-style.md) 为准。旧版玩法和交接记录用于追溯设计。资源如何入库、导出和验收见 [包体管理规范](package-management.md)。

## 开发环境

- 使用 Godot 4.7 Forward+。本机验证版本为 Godot 4.7.2。构建记录写明完整引擎版本、操作系统、架构和渲染器。升级 Godot 时单独检查导入产物、画面、音频和导出模板。
- 日常运行使用仓库内已经生成的运行时资源。修改生成链时才需要 Python 3、NumPy、SciPy 和带 libvorbis 的 FFmpeg。模型生成脚本使用 Blender 的 Python 环境。涉及生成产物时记录相关工具版本。
- 从 [project.godot](../project.godot) 打开项目。F5 运行主场景，F6 运行当前场景。Godot MCP 供本机编辑辅助使用，项目的导入、运行和回归走 Godot 原生入口。

```sh
godot --headless --path . --import
godot --editor --path . res://scenes/main.tscn
```

## 场景与脚本的职责

| 位置 | 负责内容 |
|---|---|
| [主场景](../scenes/main.tscn) 与 [main.gd](../scripts/main.gd) | 组合舞台、镜头、后处理和菜单。协调标题、演奏、退出和结算 |
| [舞台](../scenes/stage.tscn) 与 [乐手场景](../scenes/band) | 舞台物件、乐手站位、模型、乐器和材质 |
| [镜头场景](../scenes/camera_rig.tscn) | 相机节点配置和场景锚点。镜头与转场编排见 [camera_cues.json](../data/camera_cues.json) |
| [UI 场景](../scenes/ui) | 控件层级、布局、文本和主题。总谱滚动、实时判定反馈和波形由脚本更新 |
| [游戏脚本](../scripts/game) | 输入、判定、演奏声部、乐手动画和镜头控制 |
| [核心脚本](../scripts/core) | 全局歌曲时钟、音频总线、共享材质和画面反馈 |
| [歌曲与标谱](../scripts/song) | 导入、分析、谱面读写和用户歌曲库。编辑交互在 [scripts/editor](../scripts/editor) |
| [生成工具](../tools) | 离线生成伴奏、谱面、采样和模型。随生成产物一起审查 |

- 固定层级、位置、尺寸、样式和模型实例写进 `.tscn`，可复用的主题、材质或配置写进 `.tres`。跟拍、音块滚动、手柄状态和临时声部等随局状态由脚本维护。已有 Inspector 参数作为对应值的来源。
- 编辑舞台实例时保留脚本依赖的节点名和节点路径。移动或重命名节点、资源时一起更新场景引用、脚本路径、测试和文档。调整 `.glb` 导入内容时检查乐手关节名、材质覆盖、乐器位置和动画。
- 场景文件用小写下划线命名，Godot 节点用清楚的 PascalCase 名称。乐手角色、音轨 ID、音源 ID 和存档键沿用现有值。内部函数和变量使用 GDScript 的 snake_case，常量使用 UPPER_SNAKE_CASE。信号用于传递命中、段落切换和曲终等事件。
- 共享资源的每局参数保存在该局实例中。会逐帧修改的材质使用本地场景资源或明确复制，避免多个实例互相改色。能够复用的声音播放器、材质和资源句柄沿用现有池和缓存。

## 玩法与用户数据

- `Clock` 是歌曲时间、拍、小节和段落的来源。输入、判定、音符滚动、伴奏和乐手反馈使用同一时间轴。判定或延迟改动同时复查早晚窗、校准偏移和临界帧。
- 内置曲目的现场声部由键盘、鼠标或手柄触发。错过音符之后伴奏和段落继续推进。同拍各轨独立起音、收音和计中，主拍完成度按拍点去重。重开、退出、焦点丢失和设备断开时验证按住状态及声部清理。
- 导入歌曲保存在 `user://songs/<id>/`，应用设置保存在 `user://settings.cfg`。`res://` 用于随项目分发的资源。修改用户数据结构时保留旧歌曲可读性，并验收导入、编辑、保存、重新打开和取消操作。测试用独立测试数据目录或可识别的临时歌曲，按准确 ID 清理。
- 编辑原谱和编配时从 [song.json](../data/song.json) 和 [live_arrangement.json](../data/live_arrangement.json) 入手。用 [render_live_parts.py](../tools/render_live_parts.py) 同步生成 `live_score.json`、`live_voices.json` 与 `audio/live/*.ogg`。提交时检查谱面事件及休止补奏引用的每个 `part` 均有声部定义和对应音频。

```sh
python3 tools/render_live_parts.py
godot --headless --path . --import
```

修改全曲路线、技巧句、交接和音色时，同步检查 [ensemble_score.json](../data/ensemble_score.json) 的原事件替换、两人占手与句尾。编辑音符后重新渲染乐句并运行 [ensemble_performance.gd](../tests/ensemble_performance.gd)。

## 变更与验收

| 变更类型 | 最少验收 |
|---|---|
| 场景、UI、模型、字体、着色器 | Godot 打开对应场景并按 F5。对照标题、演奏、结算，检查基准 1920×1080、默认 1280×720 窗口和目标大屏比例。检查总谱点击区域随布局同步 |
| 时钟、演奏、输入、计分 | 跑内置曲目全曲回归。实机听铺底、按键起音、和弦收音与重开。涉及手柄时用实际手柄检查方向键、A 和断开清理 |
| 导入、标谱、用户数据 | 用测试曲尝试导入 WAV、OGG、MP3，核查 WAV 建议谱面、压缩音频的手动标谱、保存后读回、三轨试玩和返回。检查日志及生成文件 |
| 资源路径、导入设置、打包 | 重建导入缓存，在独立目录验证资源包加载，并在目标系统启动候选发行包。记录缺失资源、日志、包体和输入设备 |

```sh
godot --headless --path . --fixed-fps 30 --script res://tests/live_performance.gd
godot --headless --path . --fixed-fps 30 --script res://tests/end_to_end.gd
```

全曲回归当前覆盖静默、单键主拍、全轨合奏和重开。首曲基线为 9 段、202 个主拍拍点和 1,640 个分轨标记。修改编配时随新谱更新基线。固定帧长用例会停止铺底音频来验证时间轴，真实音频同步以目标设备实测为准。现有导入和标谱 smoke 含打印检查，读日志并核对结果。

## 提交与交接

1. 将资源、引用和对应生成产物放在同一变更内。提交源资源、Godot 的 `.import` 导入设置、`.uid` 和手写配置。缓存、本地插件连接配置、临时中间文件和发行产物按 [包体管理规范](package-management.md) 处理。
2. 用独立提交区分引擎升级、玩法变化和资源批量重导入。提交前读 `git diff`，检查导入路径、节点名、无关资源变化和调试代码。
3. 交接记录包含受影响入口、测试命令和结果、人工验收情况。改画面附可对照的截图，改谱面记录段落和标记数，改包体记录同口径的前后字节数。
