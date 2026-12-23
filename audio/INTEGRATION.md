# 接力协作 · 冷舱 1.1

交给仓库主维护者。仅新增 audio/，未读取或修改仓库。下列文件名来自需求背景，调用点按行为描述，需在当前分支核对。先在独立分支复制目录并跑自检，再由主维护者接线、复验和发 PR。若已有同名目录，先比较差异。不要同时挂两份 Director。

## 文件与职责

|路径|作用|
|---|---|
|audio_director.gd|唯一入口、选择变体、反射、听者、预算、循环、信号|
|acoustics/audio_contract.json|运行时完整契约，事件、参数、映射、信标与随机声层|
|sfx/*.wav|189 个运行时单声道样本|
|manifest.json|逐条文件、合成种子、帧数、循环标记、来源与许可信息|
|tests/audio_component_test.gd、tests/listen.gd|无设备测试、独立试听录制|
|tools/|试听 WAV、源音频、离线构建与检查脚本、原始契约；.gdignore 排除编辑器扫描|
|README.md、INTEGRATION.md、QA.md|试听导览、接线与复验记录|

## 最小接线

推荐由主场景持有一个 Node，切关时随场景释放。也可将脚本注册成 AudioDirector AutoLoad，省去 new 和 add_child。下面示例中 camera、map_seed 由宿主传入。接线顺序为先挂载，再设种子与听者，最后开启氛围。切换视角时再次 set_listener，或传 null 使用当前 Camera3D。

```gdscript
var sound := preload("res://audio/audio_director.gd").new()

func start_audio(camera: Camera3D, map_seed: int) -> void:
    add_child(sound) # 此函数仅在首次建场调用
    sound.configure(map_seed)
    sound.set_listener(camera)
    sound.play_event("blackout_ambience", "", "cargo_bay", -1.0,
        camera.global_position, [], {"beacons": true, "rare_chance": 0.115})

func emit_step(point: Vector3, floor_tag: String, room_tag: String, gait: String) -> void:
    sound.play_event("footstep", floor_tag, room_tag, -1.0, point, [gait])

func emit_probe(point: Vector3, room_tag: String) -> void:
    sound.play_event("probe_ping", "", room_tag, -1.0, point, ["strong"])
```

保留节点重开时，configure 会停止旧声、清空门状态和随机序列，需重发当前供电床。自动信标默认关闭，例中显式开启。若宿主已在真实设施位置触发信标，建议保持自动关闭。无摄像机时按世界原点、朝向 -Z 计算。位置为世界米制坐标，Vector3.ZERO 表示原点，玩家自身声音也请传实际位置。

## 触发点清单

|建议负责方|触发时机|事件和标签|
|---|---|---|
|player.gd|落脚帧或累计步距跨阈值，离地暂停，着地一次|footstep + crouch / walk / sprint / carry，jump_land|
|player.gd 或输入层|探测动作确认，手电实际切换|probe_ping + light / medium / strong，flashlight|
|warehouse.gd 或门控制器|滑门开始移动，避免每帧重发|door_slide + open / close，传 portal_id|
|物理对象|开始推、停止推|push_object + roll / friction / stop，传同一 source_id|
|交互系统|搜索、拿起、放下、交付成功|container_search、item_pickup、item_drop、item_deliver；交付与普通放下二选一|
|供电系统|真实通断电状态变化|light_switch + facility_on / facility_off，已联动氛围床|
|监控系统|进入、切换成功、退出|console_enter、camera_switch、console_exit|
|角色状态|第一次倒地和恢复，避免每个骨骼发声|fall_down、recover|
|地图设施或自动信标|滴水、通风、金属应力、管道敲击、远响、电流|water_drip、vent_hum、metal_creak、pipe_knock、distant_thud、electric_buzz|

P0/P1 均有样本，主仓库所有调用点都待接。throw_object、impact_sound、threat_footstep、threat_vocal、alarm、coop_voice 仅保留 P2 契约，未制作专用声音。误调用走默认回退，threat_footstep 可复用脚步。未加入怪物、操作键、地图查询、声波显示或联网逻辑。

## 空间与兼容

```gdscript
# 门的稳定标识只作为运行时字典键，不用于预编写关卡逻辑
sound.play_event("door_slide", "painted_metal", room, -1, door_pos,
    ["open"], {"portal_id": door_key})
sound.play_event("pipe_knock", "rust", room, -1, pipe_pos, ["adjacent"],
    {"portal_id": door_key, "remote": true})
sound.play_event("push_object", "rust", room, 0.6, barrel.global_position,
    ["roll"], {"source_id": barrel.get_instance_id(), "follow": barrel})
sound.play_event("push_object", "", room, -1, barrel.global_position,
    ["stop"], {"source_id": barrel.get_instance_id()})
```

- 门事件即时记住目标开度。多个门请给所有相关事件传 portal_id；省略时采用最近一次滑门的全局状态。若已有开门动画或遮挡检测，逐次覆写 openness 和 occlusion（均 0 到 1）。adjacent 对关门邻室施加强低通与衰减。wall_bias 从 -1 左到 +1 右，提供粗略近墙线索。无需传具体墙坐标。
- 监听位置按水平声像与距离近似，采用双声道回声。无 HRTF、上下定位、几何射线或自动跨房传播。spatial 为 true 时每帧更新直达声，默认门、推物和信标开启。follow 接受 Node3D。推物以开始和停止为边界，重复触发同一 source_id 会重启。推物只在起推时激发一组反射，停止标签不广播。远程交互可传 remote 防止覆盖听者区域。
- 七种空间为 small_room、corridor、hall、damp_chamber、depot、airlock、cargo_bay。十种接触面为 concrete、painted_metal、grate、wet、water、wood、rubber、rust、paper、generic_surface。未知区域用小仓，未知材质用通用面，缺事件按事件默认、族默认、通用脚步、内置短敲击回退。未识别标签忽略。
- intensity 为 -1 时取标签力度，显式 0 到 1 调力度。探测可传标签或 overrides.tier。未设档时按力度分档。脚步四档共享每族 8 条基底，改变滤波、动态、反射和装备概率。暴露按标签独立查表。noise_level、exposure_radius、priority、gain_db、rt60、lowpass_hz、early_ms、mid_ms 等可实例覆盖。时间数组用毫秒，rt60 是混响控制目标，实际衰减取决于 Godot 效果器。
- 接收 sound.noise_event.connect(callback)，回调参数 Dictionary 含 event_id、position、noise_level、exposure_radius、timestamp（进程单调毫秒）。一次逻辑发声广播一次，即使声道不足也保留账本。反射与附加细节不重复记账。场灯还会触发一次零暴露氛围事件。AI 请过滤无关声源。主动探测的 detection_radius_by_tier 为 5 / 12 / 20 米，暴露为 4 / 11 / 24 米。探测范围由玩法侧读表，不在信号中强加字段。
- 添事件时扩展 events 下的 samples[材质][模式] 文件名数组以及 modes、default_surface 等字段。通用模式用 default。改名兼容可加顶层 aliases，如 {"scan":"probe_ping"}。新材质补 fallback_sample、brightness、rt60_scale 与对应样本。运行时只需维护一份 acoustics/audio_contract.json。离线重建需同步修改 tools/build.py 或输入表。

## 混音、性能与导出

运行时创建带实例前缀的 Sum、Dry、Echo 和各槽滤波、声像、混响总线，退出自动移除。无需项目总线预设。Sum 内置 -2 dB 限幅，默认再留 3 dB 余量。12 个发声槽、48 个反射抽头、2 个并发信标。压力下优先保留强探测。双层氛围独立播放。早反按帧调度，低帧率时相邻抽头可能合并。默认 64 条按需缓存，按条数而非字节限制，长音频替换前应做内存与首次加载测试。当前样本格式为 48 kHz PCM16 单声道 WAV；保留无压缩、无裁剪导入，避免把长录音直接塞入循环层。未压测完整 1 GB 游戏或目标机型。

建议先用“导出所有资源”并在非资源过滤器包含 audio/acoustics/*.json。使用精选导出时还需显式包括 audio/sfx/ 全部 WAV 及入口脚本，动态路径不会自动被静态依赖分析发现。排除 tools/ 和 tests/，勿把 .godot/ 缓存入库。发布前用导出包复测。若将目录改名，同步修改 ROOT 和测试预加载路径。

## 气氛微调

默认信标以 8–21 秒除以房间密度平方根安排。每次合格调度有 11.5% 机会选择稀有事件，触发后冷却 68 秒。期间普通信标仍可出现。把 rare_chance 设为 0 可关闭稀有事件，beacons=false 可关闭全部自动调度，airflow=false 关第二层通风。上述选项传给氛围床。details 为单事件随机细节倍率，0 到 1。全局可在挂载前改 detail_amount、cache_clips、trim_db。优先保留静默；如果信息太密，先降 details 和信标密度。
