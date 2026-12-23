extends SceneTree
# Run with Godot --headless --path . --script res://tests/host_audio_test.gd
# Checks the host-side glue that maps warehouse state onto audio events.
const Bridge = preload("res://sound_bridge.gd")
const Explorer = preload("res://player.gd")
const Warehouse = preload("res://warehouse.gd")
const Layout = preload("res://warehouse_layout.gd")
const GameScene = preload("res://main.tscn")

var _failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var game = GameScene.instantiate()
	game.generation_seed = 17
	root.add_child(game)
	current_scene = game
	await _settle()

	var world = game.get_node("Warehouse") as Warehouse
	var player = game.get_node("Explorer") as Explorer
	var bridge = game.get_node("SoundBridge") as Bridge
	_expect(bridge != null, "bridge is mounted")
	_expect(player.sound == bridge, "player receives the bridge")

	# Room templates must follow the generated geometry, not fixed codes.
	var layout: Layout = world.layout
	var corridor := Vector2i.ZERO
	var hall := Vector2i.ZERO
	var damp := Vector2i.ZERO
	for cell: Vector2i in layout.rooms:
		if corridor == Vector2i.ZERO and layout.profiles[cell] == Layout.Profile.CORRIDOR:
			corridor = cell
		if hall == Vector2i.ZERO and layout.profiles[cell] == Layout.Profile.HALL:
			hall = cell
		if damp == Vector2i.ZERO and layout.code(cell) in Bridge.MIST_CODES:
			damp = cell
	_expect(corridor != Vector2i.ZERO and hall != Vector2i.ZERO, "seed 17 has corridor and hall")
	_expect(bridge.room_acoustics_at(Layout.center(corridor)) == "corridor", "corridor template")
	_expect(bridge.room_acoustics_at(Layout.center(hall)) == "hall", "hall template")
	_expect(bridge.room_acoustics_at(Vector3.ZERO) == "depot", "depot template")
	if damp != Vector2i.ZERO:
		_expect(bridge.room_acoustics_at(Layout.center(damp)) == "damp_chamber", "damp chamber template")
	_expect(bridge.room_acoustics_at(Vector3(999, 0, 999)) == "small_room", "unknown room falls back")

	# Floor families follow the same surface rules the builder uses.
	var grate_cell := Vector2i.ZERO
	var wet_cell := Vector2i.ZERO
	for cell: Vector2i in layout.rooms:
		if grate_cell == Vector2i.ZERO and layout.code(cell) in Bridge.GRATE_CODES:
			grate_cell = cell
		if wet_cell == Vector2i.ZERO and layout.code(cell) in Bridge.WET_CODES:
			wet_cell = cell
	if grate_cell != Vector2i.ZERO:
		_expect(bridge.floor_family_at(Layout.center(grate_cell)) == "grate", "tread floor maps to grate")
	if wet_cell != Vector2i.ZERO:
		_expect(bridge.floor_family_at(Layout.center(wet_cell)) == "wet", "damp floor maps to wet")
	_expect(bridge.floor_family_at(Vector3.ZERO) == "concrete", "depot floor maps to concrete")
	if corridor != Vector2i.ZERO:
		_expect(bridge.floor_family_at(Layout.center(corridor)) == "grate", "corridor tread strip maps to grate")

	# Event routing: every host action reaches the bridge with a known event id.
	var seen: Array[String] = []
	bridge.event_dispatched.connect(func(event_id: String, _details): seen.append(event_id))
	bridge.probe(Vector3.ZERO, "medium")
	bridge.door(Vector3.ZERO, true)
	bridge.search(Vector3.ZERO)
	bridge.pickup(Vector3.ZERO)
	bridge.drop(Vector3.ZERO)
	bridge.deliver(Vector3.ZERO)
	bridge.console_enter(Vector3.ZERO)
	bridge.camera_switch(Vector3.ZERO)
	bridge.console_exit(Vector3.ZERO)
	bridge.facility(Vector3.ZERO, true)
	bridge.facility(Vector3.ZERO, false)
	bridge.fall(Vector3.ZERO)
	bridge.recover(Vector3.ZERO)
	for expected in ["probe_ping","door_slide","container_search","item_pickup","item_drop","item_deliver",
			"console_enter","camera_switch","console_exit","light_switch","fall_down","recover"]:
		_expect(seen.has(expected), "event routed: " + expected)

	# Footsteps are distance gated and carry the gait tag.
	bridge._step_travel = 0.0
	player.velocity = Vector3(0, 0, 3.6)
	bridge.step(player.global_position, 0.5)
	_expect(seen.has("footstep"), "walking triggers a footstep")
	var last := bridge.last_event
	_expect(last.event_id == "footstep" and last.tags.has("walk"), "footstep carries gait")
	_expect(last.surface_family == "concrete" and last.room_acoustics == "depot", "footstep carries surface and room")

	bridge._step_travel = 0.0
	player.velocity = Vector3.ZERO
	bridge.step(player.global_position, 0.5)
	_expect(bridge.last_event.event_id != "footstep", "standing still is silent")

	# A prop that stops being pushed must release its rolling loop.
	var prop := Node3D.new()
	root.add_child(prop)
	bridge.push(prop)
	_expect(not bridge._push_times.is_empty(), "push registers the prop")
	for key in bridge._push_times.keys():
		bridge._push_times[key] = {"time": -100.0, "body": prop}
	bridge.push_prune()
	_expect(bridge._push_times.is_empty(), "stale push is released")
	_expect(bridge.last_event.event_id == "push_object" and bridge.last_event.tags.has("stop"), "push stop is dispatched")

	# The listener follows the surveillance camera while the monitor is open.
	game.call("_select_camera", 0)
	_expect(bridge.director.get("_listener") == world.cameras[0], "listener moves to the camera")
	game.call("_leave_monitor")
	_expect(bridge.director.get("_listener") == player.camera, "listener returns to the player")

	current_scene = null
	game.queue_free()
	await process_frame
	await process_frame

	if _failures == 0:
		print("HOST_AUDIO_OK")
	quit(1 if _failures > 0 else 0)


func _settle() -> void:
	for frame in 4:
		await physics_frame
	await process_frame


func _expect(ok: bool, message: String) -> void:
	if not ok:
		_failures += 1
		push_error("FAIL: " + message)
