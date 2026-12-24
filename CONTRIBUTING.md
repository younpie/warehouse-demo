# 协作约定

欢迎为「地下仓储区」提改动。为保证程序化地图、物理通行与低配渲染稳定，请按以下流程提交。

## 环境与基线

- 引擎：**Godot 4.8-stable**，渲染器 **GL Compatibility**（`project.godot` 已锁定），请勿在未讨论的情况下升级引擎或切换渲染方法。
- 本地 Godot 放在 `.tools\godot\4.8-stable\`，与 `.godot/`、`builds/` 一样被 `.gitignore` 忽略，不要提交。
- 资产来源与许可要求见 [`art/assets/README.md`](art/assets/README.md)；新增外部模型须为可商用/CC0 许可，并把来源、版本、SHA-256 与许可文件登记到 `art/assets/catalog.json` 与 `art/assets/licenses/`。

## 协作流程

1. Fork 本仓库到个人账号，并将上游加为 `upstream`。
2. 从上游 `main` 切出短分支，按用途命名：`feat/…`、`fix/…`、`docs/…`、`refactor/…`。
3. **保持最小必要改动**：一次 PR 只解决一个问题，不夹带引擎升级、美术风格重做或无关格式化。
4. 提交前跑下方核心回归；改动涉及地图或碰撞时，务必跑 `warehouse_generation_test.gd`。
5. 向 `upstream/main` 提 PR，写明改动目的、受影响文件与验证结果（含测试输出的关键标志行）。

## 提交前验证

```powershell
.\.tools\godot\4.8-stable\Godot_v4.8-stable_win64_console.exe --headless --path . --script res://tests/industrial_asset_test.gd
.\.tools\godot\4.8-stable\Godot_v4.8-stable_win64_console.exe --headless --path . --script res://tests/warehouse_generation_test.gd
.\.tools\godot\4.8-stable\Godot_v4.8-stable_win64_console.exe --headless --path . --script res://tests/bio_worker_test.gd
.\.tools\godot\4.8-stable\Godot_v4.8-stable_win64_console.exe --headless --path . --script res://tests/worker_fall_test.gd
```

涉及渲染、灯光或手部/角色观感时，另用 `play-demo.cmd` 在固定种子（如 `17`）下做实际画面检查。

## 改动约束与自检

- [ ] 地图改动保持 400 个种子可复现、全部房间可达、门洞通行与交付路线净空。
- [ ] 新增装饰或模型走 `_reserve_furnishing()` 预留占地，不阻塞中央通道与宽门口。
- [ ] 灯光/着色器改动不突破当前投影灯数量限制与材质批次策略（房间级合并、MultiMesh、遮挡剔除）。
- [ ] 交互改动同步更新 `hud.gd` 的按键提示与根目录 `README.md`。
- [ ] 未提交 `.tools/`、`.godot/`、临时截图或导出构建产物。
