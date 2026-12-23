# 回收员模型

Reclaimer.blend 是完整静态装配，单位为米。身体网格的原点对齐骨骼关节，Blender 中面朝 +Y，Godot 中面朝 -Z。标记 from_godot 的物件由游戏装配回传，包含静止的软管。动画、骨架、软管变形和可换装备以 Godot 场景为准。

服装褶皱由 build.py 的 creases 定义，参数为高度、倾斜量、深度和宽度，单位为毫米。导出 GLB 时保留活动顶点颜色 FoldShade，Godot 靠 COLOR_0 读取暗部。含装备及动态软管的角色测试预算为 12,000 三角面。

黄色连体服含束口袖、裤脚和高筒靴。站立绑定姿态下，鞋底到头套顶高 1.759 米，镜片覆盖 1.59 米视线。BootShaft 随小腿转动，鞋底和鞋面随脚踝转动。VisorRim 与 DarkGreenGlass 使用头部关节原点。双肩背带沿胸廓表面采样。更改服装后需要重新装配并重建动作工程。

在项目根目录执行以下命令可从参数重新生成。build.py 会覆盖手工修改过的同名文件，请先另存手工版本。

~~~sh
python art/characters/build_bio_atlas.py
blender --background --factory-startup --python-exit-code 1 --python art/characters/source/build.py
godot --headless --import
godot --headless --script res://art/characters/build_bio_worker.gd
godot --headless --script res://tests/bio_worker_test.gd
godot --headless --script res://art/characters/export_fittings.gd
blender --background art/characters/source/Reclaimer.blend --python-exit-code 1 --python art/characters/source/assemble.py
~~~

## 跑步与跳跃

Reclaimer_Motion.blend 包含可编辑的 walk、backstep、crouch_back、run、jump、land 六个 Action，采样率为 48 fps，默认循环预览跑步。切换动作后按各段末帧 36、40、40、24、35、10 调整播放范围。头部在游戏中跟随视角，软管由游戏动态生成，Blender 中仅保留静态管件。角色水平位移和跳跃高度由控制器驱动。Godot 打包时镜像生成 jump_right，用于右腿领跳。行走按 2 m/s 标定，18 帧一步，前 21 帧脚跟过渡到脚尖。搬运时沿用行走步法，减小肩部转动。跑步按 5.2 m/s 标定，每 12 帧迈一步，前 7 帧从平脚支撑过渡到脚尖蹬地。修改跑速、腿长或鞋底尺寸后需同步调整 motion.py 的 stride、运行时步频和脚尖位移测试。

重新生成动作工程时运行第一行。手工编辑动作后只运行第二行导出，避免覆盖手工关键帧。最后两行负责重新打包和测试。

~~~sh
blender --background art/characters/source/Reclaimer.blend --python-exit-code 1 --python art/characters/source/motion.py
blender --background art/characters/source/Reclaimer_Motion.blend --python-exit-code 1 --python art/characters/source/motion.py -- --export
godot --headless --script res://art/characters/build_bio_worker.gd
godot --headless --script res://tests/bio_worker_test.gd
~~~

手工改模时，仅导出未标记 from_godot 的身体网格到上一级的 reclaimer.glb，保留物件名称、关节原点、UV 与法线，关闭材质导出。随后从 Godot 导入步骤开始。装备位置、斜背带贴合和实际材质在 build_bio_worker.gd 中调整。更改鞋底尺寸时同步校准 bio_worker.gd 中的落脚计算。
