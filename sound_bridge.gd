extends Node
## Host-side glue between the warehouse demo and the audio component.
##
## The component in res://audio/ is intentionally unaware of this project: it
## only understands events, surface families and room templates. This bridge
## translates live world state into those events and keeps the component
## untouched, so future gameplay, maps or materials only change this file.

signal event_dispatched(event_id: String, details: Dictionary)

const Director = preload("res://audio/audio_director.gd")
const Layout = preload("res://warehouse_layout.gd")

## Floor codes that use the steel tread surface, wet codes that use the damp slab.
const GRATE_CODES := ["C4", "N5", "E2"]
const WET_CODES := ["B3", "C5", "W3", "N1"]
const MIST_CODES := ["B3", "C4", "C5", "N5", "E2", "W3"]

const STEP_DISTANCE := {"crouch": 0.55, "walk": 0.74, "sprint": 1.06, "carry": 0.82}
## Per gait tone shaping. The component keeps one shared footstep family, so the
## crouch / sprint character is expressed through level and tail brightness.
const STEP_TONE := {
	"crouch": {"gain_db": -3.5, "lowpass_hz": 4200.0, "details": 0.2},
	"walk": {},
	"sprint": {"gain_db": 1.2, "details": 1.2},
	"carry": {"gain_db": -1.0, "lowpass_hz": 5600.0, "details": 1.8},
}
const PUSH_INTERVAL := 0.34
const PUSH_RELEASE := 0.70
## Ambient beacons are re-declared whenever the ambience bed is swapped.
const AMBIENCE_OPTIONS := {"beacons": true, "rare_chance": 0.115}

var director: Director
var enabled := true
var last_event: Dictionary = {}

var _warehouse: Node3D
var _player: Node
var _step_travel := 0.0
var _push_times: Dictionary = {}


func setup(warehouse: Node3D, player: Node, seed_value: int, listener: Node3D) -> void:
	_warehouse = warehouse
	_player = player
	# Headless runs stay silent so the existing regression suite keeps its timing.
	enabled = DisplayServer.get_name() != "headless"
	director = Director.new()
	director.name = "AudioDirector"
	add_child(director)
	director.configure(seed_value)
	director.set_listener(listener)
	start_ambience()


func start_ambience() -> void:
	_dispatch("blackout_ambience", "", _listener_position(), [], AMBIENCE_OPTIONS)


# --- World queries -----------------------------------------------------------

func room_code_at(point: Vector3) -> String:
	if _warehouse == null or _warehouse.layout == null:
		return ""
	var layout: Layout = _warehouse.layout
	var cell := Vector2i(roundi(point.x / Layout.ROOM_SIZE), roundi(point.z / Layout.ROOM_SIZE))
	if not layout.rooms.has(cell):
		return ""
	return layout.code(cell)


func room_acoustics_at(point: Vector3) -> String:
	var template := "small_room"
	if _warehouse == null or _warehouse.layout == null:
		return template
	var layout: Layout = _warehouse.layout
	var cell := Vector2i(roundi(point.x / Layout.ROOM_SIZE), roundi(point.z / Layout.ROOM_SIZE))
	if not layout.rooms.has(cell):
		return template
	if cell == Vector2i.ZERO:
		template = "depot"
	else:
		var profile: int = layout.profiles.get(cell, Layout.Profile.ROOM)
		if profile == Layout.Profile.CORRIDOR:
			template = "corridor"
		elif profile == Layout.Profile.HALL:
			template = "hall"
		elif layout.code(cell) in MIST_CODES:
			template = "damp_chamber"
	return template


func floor_family_at(point: Vector3) -> String:
	# Corridors are paved with a steel tread strip down the middle, so they read
	# as grating underfoot; rooms follow the floor material the builder used.
	if _profile_at(point) == Layout.Profile.CORRIDOR:
		return "grate"
	var code := room_code_at(point)
	if code in GRATE_CODES:
		return "grate"
	if code in WET_CODES:
		return "wet"
	return "concrete"


func _profile_at(point: Vector3) -> int:
	if _warehouse == null or _warehouse.layout == null:
		return Layout.Profile.ROOM
	var layout: Layout = _warehouse.layout
	var cell := Vector2i(roundi(point.x / Layout.ROOM_SIZE), roundi(point.z / Layout.ROOM_SIZE))
	if not layout.rooms.has(cell):
		return Layout.Profile.ROOM
	return layout.profiles.get(cell, Layout.Profile.ROOM)


func gait() -> String:
	if _player == null:
		return "walk"
	if _player.is_crouched():
		return "crouch"
	if _player.is_carrying():
		return "carry"
	if _player.is_sprinting():
		return "sprint"
	return "walk"


# --- Events ------------------------------------------------------------------

func step(point: Vector3, delta: float) -> void:
	if _player == null:
		return
	var speed := Vector2(_player.velocity.x, _player.velocity.z).length()
	if speed < 0.35:
		_step_travel = 0.0
		return
	var mode := gait()
	_step_travel += speed * delta
	var threshold: float = STEP_DISTANCE.get(mode, 0.74)
	if _step_travel < threshold:
		return
	_step_travel -= threshold
	_dispatch("footstep", floor_family_at(point), point, [mode], STEP_TONE.get(mode, {}))


func land(point: Vector3) -> void:
	_dispatch("jump_land", floor_family_at(point), point, [])


func probe(point: Vector3, tier := "medium") -> void:
	_dispatch("probe_ping", "", point, [tier])


func push(body: Node3D) -> void:
	if body == null:
		return
	var key := str(body.get_instance_id())
	var now := Time.get_ticks_msec() / 1000.0
	if now - float(_push_times.get(key, {}).get("time", -99.0)) < PUSH_INTERVAL:
		return
	_push_times[key] = {"time": now, "body": body}
	_dispatch("push_object", "rust", body.global_position, ["roll"], {"source_id": key, "follow": body})


## Ends the rolling loop of a prop that is no longer being pushed.
func push_stop(body: Node3D) -> void:
	if body == null:
		return
	var key := str(body.get_instance_id())
	if not _push_times.has(key):
		return
	_push_times.erase(key)
	_dispatch("push_object", "rust", body.global_position, ["stop"], {"source_id": key})


## Called every frame by the player: releases props that stopped being pushed.
func push_prune() -> void:
	if _push_times.is_empty():
		return
	var now := Time.get_ticks_msec() / 1000.0
	for key in _push_times.keys():
		var record: Dictionary = _push_times[key]
		if now - float(record.get("time", 0.0)) < PUSH_RELEASE:
			continue
		var body: Node3D = record.get("body", null)
		_push_times.erase(key)
		if body != null and is_instance_valid(body):
			_dispatch("push_object", "rust", body.global_position, ["stop"], {"source_id": key})


## Moves the audio listener, for example onto a surveillance camera.
func set_listener(listener: Node3D) -> void:
	if director != null:
		director.set_listener(listener)


func door(point: Vector3, opening: bool) -> void:
	_dispatch("door_slide", "painted_metal", point, ["open" if opening else "close"])


func search(point: Vector3) -> void:
	_dispatch("container_search", "painted_metal", point, [])


func pickup(point: Vector3) -> void:
	_dispatch("item_pickup", "painted_metal", point, [])


func drop(point: Vector3) -> void:
	_dispatch("item_drop", "painted_metal", point, [])


func deliver(point: Vector3) -> void:
	_dispatch("item_deliver", "painted_metal", point, [])


func console_enter(point: Vector3) -> void:
	_dispatch("console_enter", "", point, [])


func console_exit(point: Vector3) -> void:
	_dispatch("console_exit", "", point, [])


func camera_switch(point: Vector3) -> void:
	_dispatch("camera_switch", "", point, [])


func facility(point: Vector3, powered: bool) -> void:
	# The ambience bed is swapped here, so the beacon schedule is declared again.
	_dispatch("light_switch", "", point, ["facility_on" if powered else "facility_off"], AMBIENCE_OPTIONS)


func fall(point: Vector3) -> void:
	_dispatch("fall_down", "rubber", point, [])


func recover(point: Vector3) -> void:
	_dispatch("recover", "rubber", point, [])


# --- Plumbing ----------------------------------------------------------------

func _listener_position() -> Vector3:
	if _player == null:
		return Vector3.ZERO
	var camera: Node3D = _player.camera
	return camera.global_position if camera != null else _player.global_position


func _dispatch(event_id: String, surface: String, position: Vector3, tags: Array = [], overrides: Dictionary = {}) -> void:
	var room := room_acoustics_at(position)
	last_event = {
		"event_id": event_id,
		"surface_family": surface,
		"room_acoustics": room,
		"tags": tags.duplicate(),
		"position": position,
	}
	event_dispatched.emit(event_id, last_event)
	if not enabled or director == null:
		return
	director.play_event(event_id, surface, room, -1.0, position, tags, overrides)
