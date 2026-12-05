# 奶蛙角色与演奏骨架

四个演奏席位实例化同一份 [奶蛙骨架](../scenes/band/milk_frog_rig.tscn) 和 [蒙皮模型](../assets/concert/milk_frog/milk_frog.glb)。每个实例有独立的姿态和动画时钟。鼓手沿用金黄色皮肤，吉他使用液化流体材质，键盘使用纸纹与飞白水墨，贝斯使用粉色皮肤并穿玫瑰色裙装。游戏内标题页的「制作名单」展示署名、原作链接、许可与改编说明。

## 来源

原作《奶蛙》，作者 Bu-Ji-Bo-Pu-Bu-Xiao，授权 CC BY 4.0。交付的原始 GLB 在 asset.extras 中带有作者、许可和来源地址。[原作](https://sketchfab.com/3d-models/0cd6cf7ce3894c08a24201af25f3be7f) · [作者](https://sketchfab.com/Bu-Ji-Bo-Pu-Bu-Xiao) · [许可](https://creativecommons.org/licenses/by/4.0/)

[保存的原始 GLB](../tools/concert/source/milk_frog.glb) 留在离线工具目录，其中的 .gdignore 使 Godot 跳过原稿的导入。改编包括去除展示底座、分开腹侧与手臂的连接、平滑法线、绘制材质、绑定权重和制作演奏动作。参考图片用于观察配色，运行资源里仅包含项目绘制的贴图。

## 在 Godot 中编辑

- **四个席位**。打开 [舞台](../scenes/stage.tscn)，在 Band 下调整站位。双击 Guitar、Bass、Keys 或 Drummer 实例进入对应的独立场景。
- **角色形体**。打开共享骨架场景，选中 Skeleton3D 查看骨骼。55 根骨骼包括现有的身体与四肢骨架，以及左右肘、腕、膝各一根保形辅助骨骼。辅助骨骼接收对应关节一半的旋转，让弯曲处保留厚度。蒙皮每顶点最多四个权重。眼睛和嘴绘在头部表面，随头整体转动。GLB 中另有十个姿势修形，处理左右肩、肘、腕、髋、膝的大角度运动。修改骨骼静止姿态后要重建绑定矩阵。
- **演奏动作**。在席位场景选 Play 并打开动画面板。HandR/Hit、HandL/Hit 控制碰弦、落键或敲鼓的位置，WristR 和 WristL 的 grip_degrees 是各乐器的基础握姿，旋转轨道叠加预备、触碰与回收。展开各自的 thumb、index、middle、outer 属性轨道可以调整收指时间和力度。Idle 的 groove 负责随拍的重心与头胸律动。
- **实时调整**。演奏修改器按静止骨长解算手脚，再将部分握姿扭转分到前臂。站姿通过 IdleHips 横移重量，IdleSpine、IdleChest 和 IdleHead 依次跟拍。脚掌着地，卸重的一侧绕前脚掌抬跟。鼓手坐姿单独控制踩踏。鼓棒末端按实际鼓面校准。已有玩家输入、音高、乐句和播放节拍继续驱动各席位的 Play 动画。[动作修改器](../scripts/rig/frog_performance.gd)
- **重建网格**。在仓库根目录运行下方命令。安装的 Python 依赖只供美术构建使用。工具输出共享 GLB 和 Godot 骨架场景，输出文件一起提交。每次换 GLB 后从 Godot 文件系统重新导入，检查四个席位的近景和原作者署名。


## 角色外观与裙装

在席位场景的 Skeleton/Body 修改 appearance 可预览四种外观。液化材质沿用舞台噪声场，并对域扭曲后的采样做五点高斯柔化。水墨材质沿用墨边飞白函数，为模型加上宣纸纤维和浓淡墨块。几种配色都保留原角色的眼睛与嘴部贴图细节。

贝斯的 Skeleton/Skirt 使用同一角色骨架。裙身分为七排环形粒子，腰沿固定到骨盆。自由裙摆按每秒 60 次更新重力、惯性、拉伸约束和弯曲约束，并避开随骨骼更新的躯干和腿部碰撞代理。材质可在贝斯场景的 SkirtFabric 中调整。裙长、褶量和碰撞轮廓在 frog_skirt.gd 中定义。

## 姿势修形

选择席位场景里的 Skeleton/IK，可以用 repair_deformation 开关对比同一姿势下肩窝、肘弯和腿根的轮廓。修形以实际演奏姿势为样本，在局部恢复受压或被拉长的表面，再烘焙成 GLB 的混合形状。运行时用对应关节的旋转方向与角度驱动它们。

若持琴姿势、关节静止位置或演奏轨道大幅调整，先用已有导入资产更新样本，再重建并导入 GLB。只改材质时可以直接运行第二条命令。
```sh
godot --headless --path . --fixed-fps 60 --script tools/concert/capture_milk_frog_poses.gd
uv run --with numpy --with scipy --with pillow --with manifold3d python tools/concert/prepare_milk_frog.py
```
