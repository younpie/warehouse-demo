extends Node3D

const Warehouse = preload("res://warehouse.gd")
const Door = preload("res://warehouse_door.gd")
const Layout = preload("res://warehouse_layout.gd")
const Explorer = preload("res://player.gd")
const Overlay = preload("res://hud.gd")
const SoundBridge = preload("res://sound_bridge.gd")
const ScreenStyle = preload("res://warehouse_screen.tscn")

const INTERACTION_DISTANCE := 2.55
const DROP_DISTANCE := 0.92
const SPAWN := Vector3(0, 0.04, 3.14)

@export var generation_seed: int = -1
@export var show_worker_preview := true
## Audio is an optional component; set false to boot the demo without it.
@export var enable_audio := true

var _warehouse: Warehouse
var _player: Explorer
var _grade: ShaderMaterial
var _hud: Overlay
var _target: Object
var _carried: StaticBody3D
var _delivered: Array[StaticBody3D] = []
var _camera_index := -1
var _last_camera := 0
var _completed := false
var _started_at: int
var _message := ""
var _message_until := 0
var _drop_shape := BoxShape3D.new()
var _sound: SoundBridge = null


func _ready() -> void:
	_drop_shape.size = Vector3(0.63, 0.44, 0.53)
	_warehouse = Warehouse.new()
	_warehouse.name = "Warehouse"
	add_child(_warehouse)
	_warehouse.build(Layout.new(generation_seed))
	print("Warehouse seed: ", _warehouse.layout.seed_value)

	_player = Explorer.new()
	_player.name = "Explorer"
	_player.position = SPAWN
	add_child(_player)

	var screen := ScreenStyle.instantiate()
	add_child(screen)
	_grade = screen.get_node("SceneGrade").material
	_player.illumination_changed.connect(func(level: float): _grade.set_shader_parameter("light_level",level))
	_hud = Overlay.new()
	_hud.layer = 2
	add_child(_hud)
	_hud.setup(_warehouse.layout)
	_update_tasks()

	_player.capture_mouse()
	_started_at = Time.get_ticks_msec()
	_setup_audio()
	if show_worker_preview:
		_spawn_worker_preview.call_deferred()


## The audio component stays unaware of the game; this bridge maps world state
## to its event vocabulary and can be removed without touching the rest.
func _setup_audio() -> void:
	_sound = SoundBridge.new()
	_sound.name = "SoundBridge"
	add_child(_sound)
	_sound.setup(_warehouse,_player,_warehouse.layout.seed_value,_player.camera)
	if not enable_audio:
		_sound.enabled = false
	_player.sound = _sound


func _spawn_worker_preview() -> void:
	# Wait for generated static collision shapes to enter the physics world.
	await get_tree().physics_frame
	await get_tree().physics_frame
	if is_instance_valid(_warehouse):
		_warehouse.place_preview_workers()


var _fall_requested := false


func _physics_process(_delta: float) -> void:
	if _fall_requested:
		_fall_requested = false
		if not _completed and _camera_index < 0 and (_player.fallen or _player.is_on_floor()):
			if _carried != null:
				_drop()
			if _carried == null:
				_player.toggle_fall()
				_target = null
	if _player.fallen:
		_hud.exploration(_warehouse.room_name_at(_player.position),false,_warehouse.facility_lights_on,Input.mouse_mode == Input.MOUSE_MODE_CAPTURED)
		_hud.prompt("V   回到倒地前的位置起身")
		return
	if _completed or _camera_index >= 0:
		return

	var position_2d := Vector2(_player.position.x, _player.position.z)
	if _carried != null and Warehouse.DELIVERY_PAD.has_point(position_2d):
		_deliver()
		if _completed:
			return

	_target = _look_target()
	_player.set_local_mist(_warehouse.has_local_mist(_player.position))
	var captured := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	_hud.exploration(_warehouse.room_name_at(_player.position), _player.flashlight.visible, _warehouse.facility_lights_on, captured)
	var message := ""
	if captured:
		message = _message if Time.get_ticks_msec() < _message_until else _interaction_hint()
	_hud.prompt(message)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("restart"):
		get_tree().reload_current_scene()
		return
	if _completed:
		return

	var keypress: bool = event is InputEventKey and event.pressed and not event.echo
	if keypress and event.physical_keycode == KEY_V and _camera_index < 0 and (_player.fallen or Input.mouse_mode == Input.MOUSE_MODE_CAPTURED):
		_fall_requested = true
		return
	if _player.fallen:
		if event.is_action_pressed("ui_cancel"):
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			_player.capture_mouse()
		return

	if event.is_action_pressed("facility_lights"):
		var enabled := not _warehouse.facility_lights_on
		_warehouse.set_facility_lights(enabled)
		_player.set_facility_lights(enabled)
		if _sound != null:
			_sound.facility(_player.global_position,enabled)
		if _camera_index >= 0:
			_select_camera(_camera_index)
		return

	if _camera_index >= 0:
		if event.is_action_pressed("interact") or event.is_action_pressed("ui_cancel"):
			_leave_monitor()
		elif event is InputEventKey and event.pressed and not event.echo:
			var slot := int(event.physical_keycode) - KEY_1
			if slot >= 0 and slot < _warehouse.cameras.size():
				_select_camera(slot)
		return

	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			_player.capture_mouse()
		return

	if keypress and event.physical_keycode == KEY_B:
		_toggle_preview_falls()
	elif event.is_action_pressed("ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event.is_action_pressed("flashlight"):
		_player.set_flashlight(not _player.flashlight.visible)
	elif event.is_action_pressed("drop_item") and _carried != null:
		_drop()
	elif event.is_action_pressed("interact"):
		_interact()


func _toggle_preview_falls() -> void:
	for worker in _warehouse.preview_workers:
		if worker.collision_layer == 0 and worker.global_position.distance_to(_player.global_position) < 0.65:
			_notify("离队友远一点再按 B 起身")
			return
	for worker in _warehouse.preview_workers:
		var model := worker.get_node("BioRecoveryWorker") as Explorer.Worker
		if model.ragdoll.is_simulating_physics():
			model.stop_ragdoll()
			worker.collision_layer = 1
		else:
			worker.collision_layer = 0
			model.start_ragdoll(worker.global_basis*Vector3(5,1,16))


func _look_target() -> Object:
	var camera := _player.camera
	var origin := camera.global_position
	var end := origin - camera.global_transform.basis.z * INTERACTION_DISTANCE
	var query := PhysicsRayQueryParameters3D.create(origin, end, 1, [_player.get_rid()])
	return get_world_3d().direct_space_state.intersect_ray(query).get("collider")


func _interaction_hint() -> String:
	if _target is Door and not _target.is_open:
		return "E   打开滑门"
	if _target == _warehouse.console:
		return "E   查看监控"
	if _warehouse.objectives.has(_target):
		if _carried != null:
			return "双手已占用   ·   按 G 放下"
		return "E   拾取 " + String(_target.get_meta("title"))
	if _target is StaticBody3D:
		var kind := String(_target.get_meta("asset_kind", ""))
		if kind == "container":
			return "已检查" if _target.get_meta("searched", false) else "E   检查 " + String(_target.get_meta("title", "容器"))
		if kind == "equipment":
			return "E   查看 " + String(_target.get_meta("title", "设备"))
	return ""


func _interact() -> void:
	if _target is Door:
		_target.open()
		if _sound != null:
			_sound.door((_target as Node3D).global_position,true)
		return
	if _target == _warehouse.console:
		_player.active = false
		if _sound != null:
			_sound.console_enter(_warehouse.console.global_position)
		_select_camera(_last_camera)
	elif _carried == null and _warehouse.objectives.has(_target):
		_pick_up(_target as StaticBody3D)
	elif _target is StaticBody3D:
		var kind := String(_target.get_meta("asset_kind", ""))
		if kind == "container" and not _target.get_meta("searched", false):
			_target.set_meta("searched", true)
			if _sound != null:
				_sound.search((_target as Node3D).global_position)
			_notify("只有废旧零件，未发现任务物品")
		elif kind == "equipment":
			_notify("设备供电正常" if _warehouse.facility_lights_on else "设备当前无供电")


func _select_camera(index: int) -> void:
	_grade.set_shader_parameter("visor", false)
	_camera_index = index
	_last_camera = index
	_warehouse.cameras[index].make_current()
	_hud.monitor(index, _warehouse.layout.rooms[_warehouse.layout.camera_rooms[index]], _warehouse.facility_lights_on)
	_hud.prompt("")
	if _sound != null:
		_sound.camera_switch(_warehouse.cameras[index].global_position)
		_sound.set_listener(_warehouse.cameras[index])


func _leave_monitor() -> void:
	_grade.set_shader_parameter("visor", true)
	_camera_index = -1
	_player.camera.make_current()
	_player.active = true
	if _sound != null:
		_sound.console_exit(_player.global_position)
		_sound.set_listener(_player.camera)


func _pick_up(item: StaticBody3D) -> void:
	_carried = item
	_carried.hide()
	_carried.collision_layer = 0
	_player.held_box.material_override = _carried.get_meta("surface")
	if _carried.has_meta("asset_mesh"):
		_player.held_box.mesh = _carried.get_meta("asset_mesh")
		_player.held_box.scale = Vector3(_carried.get_meta("asset_scale")) * 0.5
		_player.held_box.position.y = -0.34
	_player.set_carrying(true)
	_update_tasks()
	if _sound != null:
		_sound.pickup(item.global_position)
	_notify("带回交接区的绿色地垫")


func _drop() -> void:
	var origin := _player.global_position + Vector3.UP * 0.24
	var destination := origin - _player.global_transform.basis.z * DROP_DISTANCE
	var space := get_world_3d().direct_space_state
	var ray := PhysicsRayQueryParameters3D.create(origin, destination, 1, [_player.get_rid()])
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = _drop_shape
	query.transform = Transform3D(Basis.IDENTITY, Vector3(destination.x, 0.23, destination.z))
	query.collision_mask = 1
	query.exclude = [_player.get_rid()]
	if not space.intersect_ray(ray).is_empty() or not space.intersect_shape(query, 1).is_empty():
		_notify("这里空间不足，找一块空地再放下")
		return
	_carried.global_position = Vector3(destination.x, 0.23, destination.z)
	_carried.collision_layer = 1
	_carried.show()
	if _sound != null:
		_sound.drop(_carried.global_position)
	_clear_carry()


func _deliver() -> void:
	var title := String(_carried.get_meta("title"))
	_delivered.append(_carried)
	if _sound != null:
		_sound.deliver(_carried.global_position)
	_clear_carry()
	if _delivered.size() == _warehouse.objectives.size():
		_completed = true
		_player.active = false
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		_hud.finish(int((Time.get_ticks_msec() - _started_at) / 1000.0))
	else:
		_notify(title + " 已交付")


func _clear_carry() -> void:
	_carried = null
	_player.set_carrying(false)
	_update_tasks()


func _update_tasks() -> void:
	var checklist: Array[String] = []
	for item: StaticBody3D in _warehouse.objectives:
		var state := "已交付" if _delivered.has(item) else "待交付"
		checklist.append("%s   %s" % [state, item.get_meta("title")])
	var held_title := String(_carried.get_meta("title")) if _carried != null else ""
	_hud.tasks(_delivered.size(), _warehouse.objectives.size(), held_title, "\n".join(checklist))


func _notify(message: String) -> void:
	_message = message
	_message_until = Time.get_ticks_msec() + 2700
