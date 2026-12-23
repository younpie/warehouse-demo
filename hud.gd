extends CanvasLayer

const Inventory = preload("res://inventory.gd")

const Layout = preload("res://warehouse_layout.gd")

const TEXT := Color("#eaf2f0")
const MUTED := Color("#c5cec8")
const ACCENT := Color("#f3cb78")
const PANEL := Color(0.045, 0.07, 0.085, 0.93)

var _root: Control
var _status: Label
var _location: Label
var _task_items: Label
var _progress: Label
var _prompt: Label
var _keys: Label
var _reticle: Label
var _map_panel: PanelContainer
var _map: Control
var _result: PanelContainer
var _result_time: Label
var _held_status: Label
var _belt: HBoxContainer
var _weight: Label
var _layout: Layout
var _active_camera := -1


func setup(layout: Layout) -> void:
	_layout = layout
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var typeface := SystemFont.new()
	typeface.font_names = PackedStringArray(["Microsoft YaHei UI", "Microsoft YaHei", "Noto Sans CJK SC"])
	var skin := Theme.new()
	skin.default_font = typeface
	skin.set_color("font_shadow_color","Label",Color(0.01,0.01,0.02,0.9))
	skin.set_constant("shadow_offset_y","Label",2)
	skin.set_constant("shadow_outline_size","Label",1)
	_root.theme = skin
	add_child(_root)

	var header := _panel(Vector2(0, 0), Rect2(24, 23, 222, 0))
	_label(header, "地下仓储区", 24)
	_location = _label(header, "", 15, ACCENT)
	_status = _label(header, "", 14, MUTED)

	var tasks := _panel(Vector2(1, 0), Rect2(-259, 23, 235, 0))
	_progress = _label(tasks, "", 21)
	_task_items = _label(tasks, "", 16)
	_held_status = _label(tasks, "", 14, ACCENT)

	_weight = _label(tasks,"",14,MUTED)
	_belt = HBoxContainer.new()
	_root.add_child(_belt)
	_belt.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_belt.offset_left = -254
	_belt.offset_right = 254
	_belt.offset_top = -97
	_belt.offset_bottom = -59
	_belt.add_theme_constant_override("separation",7)
	for i in Inventory.CAPACITY:
		var slot := _label(_belt,"",14)
		slot.custom_minimum_size.x = 96
		slot.clip_text = true
		slot.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_reticle = _overlay_label(Vector2(0.5, 0.5), Rect2(-12, -16, 24, 32), 22, ACCENT)
	_reticle.text = "·"
	_prompt = _overlay_label(Vector2(0.5, 1), Rect2(-385, -143, 770, 34), 23, TEXT)
	_keys = _overlay_label(Vector2(0.5, 1), Rect2(-474, -52, 948, 28), 15, MUTED)

	var map_content := _panel(Vector2(1, 1), Rect2(-464, -394, 440, 0))
	_map_panel = map_content.get_parent() as PanelContainer
	_label(map_content, "仓储区平面图", 17)
	_map = Control.new()
	_map.custom_minimum_size = Vector2(408, 304)
	_map.mouse_filter = Control.MOUSE_FILTER_IGNORE
	map_content.add_child(_map)
	_map.draw.connect(_draw_map)
	_map_panel.hide()

	var result_content := _panel(Vector2(0.5, 0.5), Rect2(-192, -71, 384, 0))
	_result = result_content.get_parent() as PanelContainer
	_label(result_content, "任务完成", 32, ACCENT)
	_label(result_content, "任务道具已全部入库。", 18)
	_result_time = _label(result_content, "", 16, MUTED)
	_label(result_content, "按 R 生成下一局", 16, ACCENT)
	_result.hide()


func exploration(location: String, has_light: bool, facility_lights_on: bool, mouse_captured: bool) -> void:
	_belt.show()
	_location.text = location
	var flashlight_status := "手电开启" if has_light else "手电关闭"
	_status.text = "%s   ·   %s" % [_facility_status(facility_lights_on), flashlight_status]
	_keys.text = "1–5 切换  ·  WASD 移动  ·  Shift 跑  ·  Ctrl 蹲  ·  空格 跳  ·  E 交互  ·  F 手电  ·  G 放下  ·  L 场灯  ·  R 重开  ·  Esc 释放鼠标"
	if not mouse_captured:
		_keys.text = "点击画面继续"
	_reticle.visible = mouse_captured
	_map_panel.hide()


func monitor(camera_index: int, location: String, facility_lights_on: bool) -> void:
	_belt.hide()
	_active_camera = camera_index
	_location.text = "监控 %02d   %s" % [camera_index + 1, location]
	_status.text = _facility_status(facility_lights_on)
	_keys.text = "1–6 切换镜头   ·   L 场灯   ·   E / Esc 退出监控"
	_reticle.hide()
	_map_panel.show()
	_map.queue_redraw()


func _facility_status(enabled: bool) -> String:
	return "场灯开启" if enabled else "场灯关闭"


func tasks(delivered: int, total: int, held_title: String, checklist: String) -> void:
	_progress.text = "任务道具   %d / %d" % [delivered, total]
	_task_items.text = checklist
	_held_status.visible = not held_title.is_empty()
	_held_status.text = held_title


func inventory(pack: Inventory) -> void:
	var overloaded := pack.overload()>0.0
	_weight.text = "负重  %.1f / %.0f kg%s" % [pack.total_kg(),pack.LIMIT_KG,"   超重 ↓" if overloaded else ""]
	_weight.add_theme_color_override("font_color",Color("#ff9467") if overloaded else MUTED)
	for i in pack.slots.size():
		var slot := _belt.get_child(i) as Label
		var item := pack.slots[i]
		var active := i == pack.selected
		slot.text = "%d   %s" % [i+1,item.title if item != null else "—"]
		var style := StyleBoxFlat.new()
		style.bg_color = Color(0.18,0.14,0.08,0.88) if active else Color(0.04,0.06,0.07,0.76)
		style.border_width_bottom = 3 if active else 1
		style.border_color = ACCENT if active else Color("#607577")
		slot.add_theme_stylebox_override("normal",style)
		slot.add_theme_color_override("font_color",ACCENT if active else MUTED)


func prompt(message: String) -> void:
	_prompt.text = message


func finish(seconds: int) -> void:
	_result_time.text = "用时  %d:%02d" % [seconds / 60, seconds % 60]
	_belt.hide()
	_result.show()
	_prompt.hide()
	_keys.hide()
	_reticle.hide()


func _panel(anchor: Vector2, bounds: Rect2) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var box := StyleBoxFlat.new()
	box.bg_color = PANEL
	box.border_color = Color("#355357")
	box.set_border_width_all(1)
	if anchor.y == 0.0:
		box.bg_color = Color(0.033,0.037,0.043,0.46)
		box.set_border_width_all(0)
		box.border_color = Color("#dbac5d")
		if anchor.x == 0.0:
			box.border_width_left = 3
		else:
			box.border_width_right = 3
	else:
		box.set_corner_radius_all(6)
	box.content_margin_left = 16
	box.content_margin_top = 12
	box.content_margin_right = 16
	box.content_margin_bottom = 12
	panel.add_theme_stylebox_override("panel", box)
	_place(panel, anchor, bounds)

	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 5)
	panel.add_child(column)
	return column


func _label(parent: Control, title: String, size: int, tint: Color = TEXT) -> Label:
	var label := Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.text = title
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", tint)
	parent.add_child(label)
	return label


func _overlay_label(anchor: Vector2, bounds: Rect2, size: int, tint: Color) -> Label:
	var label := Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", tint)
	label.add_theme_color_override("font_outline_color", Color("#0a1115"))
	label.add_theme_constant_override("outline_size", 7)
	_place(label, anchor, bounds)
	return label


func _place(control: Control, anchor: Vector2, bounds: Rect2) -> void:
	_root.add_child(control)
	control.anchor_left = anchor.x
	control.anchor_right = anchor.x
	control.anchor_top = anchor.y
	control.anchor_bottom = anchor.y
	control.offset_left = bounds.position.x
	control.offset_top = bounds.position.y
	control.offset_right = bounds.end.x
	control.offset_bottom = bounds.end.y


func _draw_map() -> void:
	for cell: Vector2i in _layout.east_doors:
		_draw_connection(cell, Vector2i.RIGHT, _layout.east_doors[cell])
	for cell: Vector2i in _layout.south_doors:
		_draw_connection(cell, Vector2i.DOWN, _layout.south_doors[cell])

	var typeface: Font = _root.theme.default_font
	for cell: Vector2i in _layout.rooms:
		var point := _map_center(cell)
		var has_camera := _layout.camera_rooms.has(cell)
		var camera_is_active := has_camera and _layout.camera_rooms.find(cell) == _active_camera
		var fill := Layout.sector(cell).darkened(0.57) if not camera_is_active else Color("#47786b")
		var polygon := PackedVector2Array()
		for vertex in _layout.room_outline(cell):
			polygon.append(point + vertex * Vector2(3.8, 3.8))
		_map.draw_colored_polygon(polygon, fill)
		var code: String = _layout.rooms[cell].left(2)
		_map.draw_string(typeface, point + Vector2(-10, 5), code, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, TEXT)
		if has_camera:
			var camera_number := str(_layout.camera_rooms.find(cell) + 1)
			_map.draw_string(typeface, point + Vector2(7, -5), camera_number, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, ACCENT)


func _draw_connection(cell: Vector2i, direction: Vector2i, width: float) -> void:
	var wide := width >= Layout.WIDE_OPENING
	_map.draw_line(_map_center(cell), _map_center(cell + direction), Color("#58777b"), 5.0 if wide else 2.0)


func _map_center(cell: Vector2i) -> Vector2:
	return Vector2(19, 20) + Vector2(cell - Layout.MAP_ORIGIN) * 37.0
