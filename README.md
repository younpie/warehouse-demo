# 地下仓储区 · Godot Demo

基于 **Godot 4.8-stable（GL Compatibility）** 的第一人称地下仓储恐怖探索 Demo。地图按种子程序化生成，玩家在断电仓库中凭手电、场灯与六路监控寻找两件任务货箱，并带回 S0 交接控制室的绿色地垫。

## 快速开始

| 方式 | 操作 | 说明 |
| --- | --- | --- |
| 直接运行 | 双击 `play-demo.cmd` | 启动 `res://main.tscn`；未找到本地 Godot 时会提示 |
| 打开编辑器 | 双击 `start-godot.cmd` | 以 `--editor` 打开项目 |
| 本地工具链 | 将 Godot 4.8-stable 放入 `.tools\godot\4.8-stable\` | `Godot_v4.8-stable_win64.exe` 与 `..._console.exe`；`.tools/` 已忽略，不入库 |

- 主场景：`res://main.tscn`，项目名「地下仓储区」，默认视口 1280×720。
- 随机种子：`main.gd` 中 `generation_seed = -1` 表示每局随机；在编辑器导出参数中填整数可固定地图（回归测试常用 `17`、`97`、`294`）。
- 预览队友：`show_worker_preview = true` 时生成两名生物回收员，用于倒地 / Ragdoll 表现预览。

## 玩法目标

1. 在断电的仓储区探索，按 `L` 可开关全场设施灯与应急灯，按 `F` 开关手电。
2. 找到 **蓝色冷藏箱** 与 **黄色样本箱**，按 `E` 拾取（双手只能携带一件，`G` 可放下）。
3. 将两件货箱带回 S0 交接控制室的 **绿色地垫** 自动交付，完成后显示用时；按 `R` 生成新一局。
4. 可选交互：在监控台按 `E` 进入六路监控（`1–6` 切换，附仓储区平面图）、按 `E` 检查货架/货箱/柜子、推动油桶、观察两名队友的倒地与起身。

## 操作按键

| 按键 | 功能 |
| --- | --- |
| `W` `A` `S` `D` | 移动 |
| `Shift` | 冲刺（携带道具或蹲伏时不可用） |
| `Ctrl` | 蹲伏（起身时检测头顶净空） |
| `空格` | 跳跃 |
| 鼠标 | 视角；点击画面捕获鼠标，`Esc` 释放 |
| `E` | 交互：开滑门 / 查看监控 / 拾取任务箱 / 检查容器 / 查看设备 |
| `F` | 开关手电筒 |
| `L` | 开关全场设施灯与应急灯 |
| `G` | 放下携带的任务箱（需要周围有空地） |
| `1`–`6` | 监控模式内切换摄像头 |
| `V` | 倒地 / 回到倒地前位置起身 |
| `B` | 切换两名预览队友的倒地 / 起身（Ragdoll 演示） |
| `Q` | 主动探测（敲击装备发声，可听清空间纵深，但也会暴露自己的位置） |
| `R` | 重开一局并生成新种子 |

## 系统结构

| 模块 | 主要文件 | 内容 |
| --- | --- | --- |
| 主循环与交互 | `main.gd`、`hud.gd`、`warehouse_door.gd` | 拾取/携带/放下/交付、容器检查、滑门、监控切换、HUD 与平面图 |
| 程序化地图 | `warehouse_layout.gd`、`warehouse.gd` | 26–29 个房间、异形/斜切/走廊轮廓、宽窄门、连通与净空约束、种子可复现 |
| 玩家与角色 | `player.gd`、`art/characters/` | 第一人称手部与手电、蹲伏/冲刺/推桶、防化服骨骼动画、倒地起身与 Ragdoll |
| 光照与调色 | `warehouse_lighting.gd`、`warehouse_palette.gd`、`*.gdshader` | SSAO、深度雾、辉光、手电雾束、近距补光、按距离动态限制投影灯数量 |
| 工业资产与布置 | `warehouse_art.gd`、`art/assets/` | 60 个 CC0 归一化模型、24 张共享纹理、9 类 18 种组合、房间材质批次与 MultiMesh |
| 测试 | `tests/` | 布局与场景回归、资产与预制体校验、角色动画与倒地测试、画面采集脚本 |

## 音效系统

`audio/` 是独立可插拔的音效组件（`冷舱 / Hold 09`，189 个单声道样本、10 种接触面、7 种空间模板），它不认识本项目，只消费标准化事件；宿主侧由 `sound_bridge.gd` 把仓库状态翻译成事件。

| 宿主事件 | 触发点 | 声音事件 |
| --- | --- | --- |
| 脚步 / 落地 | `player.gd` 位移节流 | `footstep`（按混凝土 / 格栅 / 湿地）、`jump_land` |
| 主动探测 | `Q` 键 | `probe_ping`（轻 / 中 / 强三档，暴露半径不同） |
| 滑门 | `main.gd` 交互 | `door_slide`（开 / 关，改变房间声学耦合） |
| 拾取 / 放下 / 交付 | `main.gd` | `item_pickup`、`item_drop`、`item_deliver` |
| 容器检查 | `main.gd` | `container_search` |
| 场灯总闸 | `main.gd` | `light_switch`，并切换断电 / 供电两套氛围床 |
| 监控进入 / 切镜头 / 退出 | `main.gd` | `console_enter`、`camera_switch`、`console_exit` |
| 倒地 / 起身 | `player.gd` | `fall_down`、`recover` |
| 推动油桶 | `player.gd` | `push_object`（按对象独立循环） |
| 环境信标 | 组件自动调度 | 滴水、通风、金属应力、管道敲击、远响、电流 |

- 组件文档与接线说明见 `audio/README.md`、`audio/INTEGRATION.md`、`audio/QA.md`；契约在 `audio/acoustics/audio_contract.json`。
- 每次发声都会通过 `noise_event` 广播 `{event_id, position, noise_level, exposure_radius, timestamp}`，供未来加入的 AI 听觉或声呐可视化直接订阅。
- 无头模式（`--headless`）下桥接层保持静音，保证既有回归测试的时序不受影响。

## 验证与测试

核心回归脚本（在仓库根目录执行，需将 `%GODOT%` 指向本地 `Godot_v4.8-stable_win64_console.exe`）：

```powershell
%GODOT% --headless --path . --script res://tests/industrial_asset_test.gd
%GODOT% --headless --path . --script res://tests/warehouse_generation_test.gd
%GODOT% --headless --path . --script res://tests/bio_worker_test.gd
%GODOT% --headless --path . --script res://tests/worker_fall_test.gd
%GODOT% --headless --path . --script res://tests/host_audio_test.gd
%GODOT% --headless --path . --script res://audio/tests/audio_component_test.gd
```

| 脚本 | 覆盖内容 | 通过标志 |
| --- | --- | --- |
| `warehouse_generation_test.gd` | 400 个种子可复现与布局约束，种子 17/97/294 的完整场景通行、监控、拾取交付与重开回归 | `WAREHOUSE_GENERATION_OK` |
| `industrial_asset_test.gd` | 60 个归一化模型、9 类 18 种组合、可推动油桶 | `INDUSTRIAL_ASSET_OK` / `INDUSTRIAL_PREFABS_OK` |
| `bio_worker_test.gd` | 角色面数、法线、动画脚底贴合、手电朝向、Ragdoll 重力与复位 | `BIO_TEST ... failures=0` |
| `worker_fall_test.gd` | 倒地后骨盆与相机位置、起身复位与手电恢复 | `WORKER_FALL_OK` |
| `bio_worker_capture.gd` / `industrial_capture.gd` | 角色与工业场景画面采集（需渲染环境，非无头回归） | 生成对应截图 |

资产导入、房间实测统计与 RTX 3050 渲染采样记录见 [`art/assets/README.md`](art/assets/README.md)。

## 资产与许可

场景使用两套 CC0 1.0 工业资产：[PSX Industrial Props Vol. 1](https://bigfatcaracal.itch.io/psx-industrial-props-vol-1) 与 [Modular Sci-Fi MegaKit](https://quaternius.com/packs/modularscifimegakit)。原始文件 SHA-256、模型 ID 与路径记录在 `art/assets/catalog.json`，许可证原文见 `art/assets/licenses/`，重新导入脚本为 `art/assets/import_cc0.py`。

## 协作

贡献方式、分支约定与提交前检查见 [CONTRIBUTING.md](CONTRIBUTING.md)。
