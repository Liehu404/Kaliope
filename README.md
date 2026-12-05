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

首次打开时 Godot 会重建 `.godot/` 导入缓存（不入库）。如果启动后不是全屏，检查编辑器
「编辑器设置 → 运行 → 窗口位置 → 嵌入游戏窗口」是否关闭（本机默认关闭）。所有运行时资源（音频、模型、谱面数据）都已包含在仓库中，无需额外生成步骤。

## 操作（主玩法：多轨即时演奏）

| 输入 | 作用 |
|---|---|
| 空格 | 跟金色主拍 |
| 鼠标点击轨道 / 数字键 `1`–`0` | 直接弹奏对应轨 |
| 手柄 A | 跟拍 |
| 方向键 | 切换当前轨 |

休止处也可补奏，在当前和声内立即发声；段落按歌曲时钟推进。

## 导入歌曲与标谱

标题页 →「导入歌曲」选音频（wav / ogg / mp3）→ 填标题 → 导入；首页下拉框里选中后点「游玩导入的歌」或「标谱」。

- **游玩**：和「开始演奏」同一套现场总谱界面 —— 滚动的轨道时间轴、主拍、能量轨迹、段落换色，
  舞台乐手跟着命中动作演奏。数字键 1–3（或 D / F / J 别名）、空格打最近一拍、点轨道或手柄 A 都能打；
  内置「开始演奏」沿用数字键 1–0，两套模式键位由 `scripts/core/play_keys.gd` 统一管理。
  人声轨全程播放，只有被打中的那一小段打击乐声音才会补回来（每次只补约 0.3 秒，不会重放整首）。
  每个标记可以属于不同的「子轨 = 硬件动作」（1/2/3），不同动作的命中有不同的画面与音色反馈。
  **缺口规则**：有音符（tap / hold）的那一段原声会被挖空，打出 perfect / good 才补回来，
  打偏或漏掉就留缺口——整首歌是玩家和自动演奏一起完成的。
  有分轨时每条轨播自己的乐器，缺口只挖对应乐器；没有分轨时用原曲铺底 + 采样补声。
- **标谱器**：空格播放/暂停。左键拖时间轴空白 = 平滑左右平移（像剪映）；左键单击空白 = 把点中的时间条位置对齐到蓝线；
  左键拖音符 = 左右改时间、上下改子轨（按住 Shift 换乐器轨）；右键点空白 = 新建 tap，右键点音符 = 删除；
  滚轮缩放；1/2/3 选乐器轨；A / S / D 在当前乐器轨的子轨（动作 1/2/3）上打点；Ctrl+Z / Ctrl+Y 撤销重做；Esc 返回。
  左侧标尺同时显示小节号与 mm:ss.ms，工具栏可选 1/4、1/8、1/16、三连吸附。
  BPM 可以手动填，「测速」会读分轨时测出的鼓轨 BPM（自动分析的 BPM 常不准，只有 BPM 对，格子和小节线才对得上）。
- **按轨试听**：导入后会自动在后台调用本机 demucs 把歌曲拆成 鼓 / 贝斯 / 其他，
  拆完后标谱器按轨播放原声，并在每轨上标出自动检音得到的候选点（淡色）。分离期间用合成音色。

### 分离环境（可选）

需要在 ``user://songs/<id>`` 对应的本机目录里有音频，然后在标谱器顶部会显示分离进度。解释器按以下顺序查找：

1. 设置里的 Python 路径（``user://settings.cfg`` 的 ``separate/python``，也可通过 ``SongSeparate.set_python()`` 写入）
2. ``~/.keliPo-venv/venv/Scripts/python.exe``
3. ``PATH`` 上的 ``python3`` / ``python`` / ``py``

该解释器需要装有 ``demucs``（4.x）和 ``soundfile``，例如 ``pip install demucs soundfile``。
首次运行会下载 htdemucs 权重（约 80 MB）。没有环境时标谱器会自动退化为合成音色。

## 目录结构

```
scenes/        主场景 main.tscn、编辑器 editor.tscn
scripts/       core（全局单例/材质/几何）、game（判定/轨道/乐手/相机）、
               inst（乐器）、ui、song（导入与解析）、editor
shaders/       噪声液化背景、三渲二 toon、轮廓线、后期等
assets/        乐队模型（.glb）、字体
audio/         伴奏 bed.ogg、各乐器采样、现场声部、乐句
data/          song.json（原谱）、live_score / live_voices / live_arrangement（现场分轨谱）
docs/          玩法设计、美术方向、现场演奏需求
tools/         谱面与音频生成脚本（Python）、separate_song.py（demucs 分轨）
background/    后台分离任务的 headless 入口（不入游戏运行时）
tests/         Godot headless 回归测试
third_party/godot_ai/  Godot MCP 编辑器插件（MIT，仅参考未启用）
```

## 文档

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

`tests/import_play.gd` 覆盖导入歌曲的播放路径，`tests/editor_smoke.gd` 用真实鼠标/键盘事件驱动标谱器；
`tests/` 下另有 `import_smoke.gd`、`analyze_smoke.gd`。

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

第三方库保留各自许可（`addons/godot_ai/LICENSE` 为 MIT）。项目的自有代码与素材未声明开放许可，默认保留所有权利。
