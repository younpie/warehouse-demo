# 冷舱 · Hold 09　/　1.1

Godot 4.8 第一人称探索音效组件。先戴耳机，从较低音量播放 **tools/Hold09-preview.wav**。接手合并请看 **INTEGRATION.md**。解压后仅有 audio/，可整体复制进项目。

## 试听顺序

1. 橡胶、混凝土、格栅、湿地、积水、木板、漆面钢板各两步。注意前掌擦过地面的声音，以及两步之间的差别。
2. 强探测依次经过小仓、走廊、大厅、湿舱和交接室。走廊左右交替，大厅的尾音更宽，湿舱的高频收得快。
3. 左侧滑门打开，探测串入邻室。场灯接通后，拿起、放下、交付货箱。
4. 单独展示四个稀有事件，依次为船壳伸缩、阀门泄压、冰晶剥落、松动螺栓弹跳。试听为方便比较而连续点播，游戏中会隔开。

## 留给玩家的静默

平时听见的是两条周期不同的微弱气流和舱体传振。供电时增加电机谐波，断电时撤下。脚步由靴底、材质碰撞和可选的装备细节构成。行动后留出听回声的空隙。没有配乐、尖叫、语音或怪物提示。稀有声都是环境现象，暴露值为零。若接入 AI，请按声源类型过滤普通信标。

## 独立复验

在带 project.godot 的工程根目录执行。可使用空白工程。第一次使用编辑器时等音频导入结束。

```sh
godot --headless --path . --script res://audio/tests/audio_component_test.gd
godot --path . --script res://audio/tests/listen.gd
```

第一条应打印 AUDIO_COMPONENT_OK 并返回 0。第二条约一分钟，写入 user://hold_preview.wav。仅在独立试听进程运行，录制期间临时在 Master 加录音效果。测试脚本不会修改游戏玩法或地图。

tools/ 由 .gdignore 隔离。可选离线校验用 Python 3、NumPy 和 SciPy，在项目根目录运行 `python audio/tools/check.py`。如要重制，先在副本中运行 `python audio/tools/build.py`，会依据 base.json 和五条源素材重写样本、运行契约和样本清单。手调契约前请做版本管理。游戏运行无需 Python、网络或扩展。
