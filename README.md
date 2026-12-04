# Kaliope

大屏多人音乐节奏游戏。三渲二 3D 舞台，玩家在同一座舞台上分轨合奏一首原创编曲；当前主玩法是**多轨即时演奏**——十条演奏轨同时推进，玩家跟拍或补奏，未演奏的部分由伴奏波形垫底。

- **引擎**：Godot 4.7（Forward+），GDScript
- **音频/谱面工具**：Python 3 + numpy + scipy（`tools/`）
- **主场景**：`scenes/main.tscn`

## 运行

```bash
# 编辑器
godot --editor --path .

# 直接运行主场景
godot --path .
```

首次打开时 Godot 会重建 `.godot/` 导入缓存（不入库）。所有运行时资源（音频、模型、谱面数据）都已包含在仓库中，无需额外生成步骤。

## 在 Godot 编辑画面

在左下角的文件系统双击 `res://scenes/main.tscn`，或直接打开对应子场景：

- `scenes/stage.tscn` 的 `Band` 下可调整四位乐手站位。背景墙、地板、布景、光束和大字也在同一场景。
- `scenes/band/` 下可编辑乐手、乐器模型实例和材质。乐手的演奏动作由脚本驱动。
- `scenes/camera_rig.tscn` 的 `Views` 下可编辑标题、结算等机位。根节点 Inspector 的 **Live Framing** 用于调整演奏跟拍构图。
- `scenes/ui/` 下可编辑标题菜单、现场总谱、导入曲目 HUD 和标谱界面。总谱左侧信息卡和右侧面板可在 2D 视图调整，轨道尺寸在 `Hud` 的 **Score Layout** 下调整。

用 **F5** 查看演奏时的滚动音符、运镜和动画。

## 操作（主玩法：多轨即时演奏）

| 输入 | 作用 |
|---|---|
| 空格 | 跟金色主拍 |
| 鼠标点击轨道 / 数字键 `1`–`0` | 直接弹奏对应轨 |
| 手柄 A | 跟拍 |
| 方向键 | 切换当前轨 |

休止处也可补奏，在当前和声内立即发声；段落按歌曲时钟推进。

## 目录结构

```
scenes/        主场景、舞台、镜头、乐手、游戏 UI 和标谱器
scripts/       core（全局单例/材质/几何）、game（判定/轨道/乐手/相机）、
               inst（乐器）、ui、song（导入与解析）、editor
shaders/       噪声液化背景、三渲二 toon、轮廓线、后期等
assets/        乐队模型（.glb）、字体
audio/         伴奏 bed.ogg、各乐器采样、现场声部、乐句
data/          song.json（原谱）、live_score / live_voices / live_arrangement（现场分轨谱）
docs/          玩法设计、美术方向、现场演奏需求
tools/         谱面与音频生成脚本（Python）
tests/         Godot headless 回归测试
third_party/godot_ai/  Godot AI MCP 插件参考副本（MIT）
```

## 文档

- [开发规范](docs/development-standards.md) — 场景与代码职责、开发流程和验收
- [包体管理规范](docs/package-management.md) — 资源分发边界、体积基线和发布验收
- [`docs/live-performance.md`](docs/live-performance.md) — 当前主玩法需求
- [`docs/gameplay-design.md`](docs/gameplay-design.md) — 完整玩法设计
- [`docs/art-style.md`](docs/art-style.md) — 美术方向、色板、运动规则
- [`SESSION_HANDOFF.md`](SESSION_HANDOFF.md) — 开发会话交接记录（架构、已知问题、下一步）

## 测试

从工程根目录运行 headless 回归：

```bash
godot --headless --fixed-fps 30 --script res://tests/live_performance.gd
godot --headless --fixed-fps 30 --script res://tests/end_to_end.gd
```

`tests/` 下另有 `import_smoke.gd`、`analyze_smoke.gd`、`editor_smoke.gd`。

## 重新生成谱面 / 音频

`tools/` 中的脚本把原谱（`data/song.json`）与编配（`data/live_arrangement.json`）合成为现场分轨谱和声部音频：

```bash
cd tools
python render_live_parts.py    # -> data/live_score.json, data/live_voices.json, audio/live/
python render_phrases.py       # -> data/phrase_score.json, audio/phrases/
```

依赖：`numpy`、`scipy`，以及带 libvorbis 的 `ffmpeg`（PATH 中）。
`model_band.py`、`model_instruments.py` 需要在 Blender 内运行。

## 许可

第三方库保留各自许可（`third_party/godot_ai/LICENSE` 为 MIT）。项目的自有代码与素材未声明开放许可，默认保留所有权利。
