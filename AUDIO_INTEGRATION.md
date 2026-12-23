# 音效接入与适配（宿主侧）

## 结论

本次接入只做了 **7 处最小适配**：游戏逻辑、渲染、地图生成、既有美术与全部既有测试均未改动，音效组件 `audio/` 保持"零仓库知识"——它只消费标准化事件，任何未来改动都收敛在 `sound_bridge.gd` 一个文件里。

| 文件 | 改动 | 原因 |
| --- | --- | --- |
| `audio/`（新增） | 组件原样引入（189 个单声道样本、契约、自检脚本） | 组件不认识本项目，由宿主喂事件 |
| `sound_bridge.gd`（新增） | 宿主翻译层：房间 / 材质 / 步态 → 事件 | 换地图、加材质、加实体只改这里 |
| `main.gd` | 创建桥接层；转发交互类事件；进入监控时把听者移到摄像头；新增 `enable_audio` 导出开关 | 交互点与状态机都在这里 |
| `player.gd` | 脚步节流、落地、主动探测、推桶与停止、倒地与起身 | 动作状态只有角色自己知道 |
| `project.godot` | 新增 `probe` 输入（Q）；新增 `export.include_filter` | 运行时动态加载的音频必须显式打包 |
| `hud.gd` | 按键提示加入 `Q 探测` | UI 与实际输入保持一致 |
| `tests/host_audio_test.gd`（新增） | 宿主映射回归 | 让接线可自动化验证，而不是靠手感 |

## 事件映射

| 宿主行为 | 触发位置 | 组件事件 | 备注 |
| --- | --- | --- | --- |
| 移动落脚 | `player.gd` 位移节流（0.55/0.74/1.06/0.82 m） | `footstep` + `crouch/walk/sprint/carry` | 携带时不能冲刺，与原逻辑一致 |
| 跳起落地 | `player.gd` 离地→着地 | `jump_land` | 每次落地只发一次 |
| 主动探测（Q） | `player.gd` | `probe_ping`（medium） | 三档强度可换，暴露半径随之变化 |
| 推动油桶 | `player.gd` | `push_object` + `roll` | 按对象 `source_id` 独立循环，0.7 s 未再推动自动停止 |
| 滑门开启 | `main.gd` 交互 | `door_slide` + `open` | 同时改变房间声学耦合（门开时邻室声学串入） |
| 容器检查 | `main.gd` | `container_search` | 与"已检查"状态同帧触发 |
| 拾取 / 放下 / 交付 | `main.gd` | `item_pickup` / `item_drop` / `item_deliver` | 交付为克制确认感，不是胜利音乐 |
| 场灯总闸 | `main.gd` | `light_switch` + `facility_on/off` | 组件自动在断电 / 供电两套氛围床间切换 |
| 监控进入 / 切镜头 / 退出 | `main.gd` | `console_enter` / `camera_switch` / `console_exit` | 监控期间听者切到对应摄像头 |
| 倒地 / 起身 | `player.gd` | `fall_down` / `recover` | 倒地是显著暴露事件 |
| 环境信标 | 组件自动调度 | 滴水、通风、金属应力、管道敲击、远响、电流 | 低密度、非等间隔、自带小回声 |

## 声学映射规则

- **房间模板**：交接控制室 → `depot`；走廊 → `corridor`；大厅 → `hall`；雾区（`B3 C4 C5 N5 E2 W3`）→ `damp_chamber`；其余 → `small_room`。全部取自地图生成结果，不写死房间编号。
- **地面材质**：走廊中央为钢格栅走道 → `grate`；`C4 N5 E2` 整室格栅 → `grate`；`B3 C5 W3 N1` 潮湿地面 → `wet`；其余 → `concrete`。与 `warehouse.gd` 的地面铺设规则一致。

## 三档发声的玩法含义

| 行为 | 暴露半径 | 空间信息量 |
| --- | --- | --- |
| 蹲行 | 1.5 m | 几乎无回声尾，安全但看不清 |
| 行走 | 6 m | 3–5 个早期反射 + 短尾 |
| 冲刺 | 14 m | 反射密集，位置暴露 |
| 主动探测（Q） | 11 m（medium） | 6–8 抽头 + 长尾，可听清纵深 |

探测半径与暴露半径是**两个独立参数**，玩法侧读表即可做平衡调整，不必改样本。

## 组件与玩法之间的三处适配（组件保持原样）

| 现象 | 组件行为 | 宿主适配 |
| --- | --- | --- |
| 脚步四档共用同一批样本，标签只改强度与暴露 | 蹲行不会自动变闷、装备细节不会自动收敛 | 用 `overrides` 调电平、回声亮度与细节概率：蹲行 `gain_db -3.5 / lowpass 4.2k / details 0.2`，冲刺 `gain_db +1.2 / details 1.2`，携带 `gain_db -1 / lowpass 5.6k / details 1.8` |
| 监控、场灯等电子类事件只有通用样本 | 传具体材质会回退到默认族 | 宿主对 `console_enter / camera_switch / console_exit / light_switch` 直接传空材质，使用组件默认族 |
| 场灯切换会更换氛围床 | 新床若不带信标配置，自动信标会停 | 每次切换都重新声明 `beacons` 与稀有事件概率 |

## 运行时注意

- **无头静默**：`--headless` 下桥接层不发声，既有回归测试的时序与结果不受影响。
- **预算**：12 个发声槽、48 个反射抽头、2 个并发环境信标；组件按距离、遮挡与优先级剔除。
- **总线**：组件运行时自建 Sum / Dry / Echo 与各槽滤波总线，场景退出自动回收，不需要项目总线预设。
- **导出**：音频为运行时动态加载，静态依赖分析抓不到，已在 `project.godot` 配置 `include_filter`；`audio/sfx/*.wav.import` 元数据随仓库提交。
- **组件来源**：`audio/tools/` 内含离线重建脚本与源素材（`.gdignore` 隔离，不参与引擎导入）；`audio/README.md`、`audio/INTEGRATION.md`、`audio/QA.md` 为组件自带文档。

## 测试矩阵

| 脚本 | 覆盖 |
| --- | --- |
| `res://audio/tests/audio_component_test.gd` | 组件内部：189 样本载入、回退链、确定性、暴露差异、门状态、循环停止、缓存上限、总线回收 |
| `res://tests/host_audio_test.gd` | 宿主映射：房间模板、地面材质、事件路由、脚步节流与步态标签、推桶停止回收 |
| `res://tests/warehouse_generation_test.gd` | 地图生成与场景回归（400 种子 + 3 场景） |
| `res://tests/industrial_asset_test.gd` | 工业资产与预制体 |
| `res://tests/bio_worker_test.gd` / `worker_fall_test.gd` | 角色动画、法线、Ragdoll 与倒地起身 |

全部为无头运行：

```powershell
%GODOT% --headless --path . --script res://audio/tests/audio_component_test.gd
%GODOT% --headless --path . --script res://tests/host_audio_test.gd
%GODOT% --headless --path . --script res://tests/warehouse_generation_test.gd
%GODOT% --headless --path . --script res://tests/industrial_asset_test.gd
%GODOT% --headless --path . --script res://tests/bio_worker_test.gd
%GODOT% --headless --path . --script res://tests/worker_fall_test.gd
```

## 后续扩展点（均无需改动现有逻辑）

| 需求 | 做法 |
| --- | --- |
| 追击型威胁 | 发 `threat_footstep`（复用脚步材质染色）；AI 订阅 `noise_event` 判断暴露 |
| 投掷引开 | 发 `throw_object` / `impact_sound`，沿用探测的暴露模型 |
| 声呐可视化 | 订阅 `noise_event`，按 `position` 与 `noise_level` 画波纹 |
| 联机语音 | 发 `coop_voice`，声像交给引擎 |
| 新材质 | 契约补一条 `surface_family` + 样本，桥接层补一行映射 |
| 新房间类型 | 契约补一条 `room_acoustics` 模板，桥接层补一行映射 |

## 人工验收

戴耳机，按 `Q` 在走廊与大厅各做一次主动探测，确认回声纵深差异；对比走混凝土、格栅、湿地与水洼的脚步；开一次场灯确认氛围床切换；开门后确认邻室声音串入；推动油桶后松开确认滚动声停止；连续游玩五分钟确认无循环疲劳与削波。
