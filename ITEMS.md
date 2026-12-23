# 可拾取物品

探索时按 E 拾取并选中，数字键 1–5 切换格位，按 G 放下当前物品。选择空位可以腾出双手。监控模式仍用数字键切镜头。每件占一格，背包中的任务物品进入绿色交接区后一起交付。

## 新增物品

1. 在 `art/assets/catalog.gd` 注册模型，沿用资源库的米制尺寸。给只用作布景的同款模型分配不同 ID。
2. 在 `pickup.gd` 的 `SUPPLIES` 中登记 ID、显示名和公斤数，例如 `"psx_medkit": ["医疗箱", 2.0]`。
3. 通过 `warehouse_art.gd` 的 `place_model` 或预制体的 `_place` 布置。传入底面中心、尺寸和水平旋转。注册的 ID 会生成独立刚体，桌板和层架需有承托碰撞。未注册的装饰继续批量渲染。
4. 任务物品在 `warehouse.gd` 中调用同一个 `Pickup.configure`，加入 `objectives` 后参与交付。普通物品无需改任务清单。备用手电和医疗箱目前只作为物资，F 仍控制玩家自带照明。

## 参数与验证

- `Pickup.two_handed()` 使用缩放后的模型包围盒。最长边超过 0.38 米或体积超过 0.025 立方米时双手持有。手持双手物资不能冲刺，收起仍计重。
- `Inventory.LIMIT_KG` 默认 12 公斤。12 到 24 公斤间线性降低移动速度与起跳速度，分别最多下降 45% 和 40%。实际跳高由重力计算。
- `godot --headless --script res://tests/inventory_test.gd` 检查拾取、满格、阻挡、重力和交付。去掉 `--headless` 可附加实测按键、跑速和跳高。
- `godot --script res://tests/bio_worker_capture.gd -- user://inventory inventory` 输出单手和双手场景截图。
