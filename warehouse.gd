extends Node3D

const Layout = preload("res://warehouse_layout.gd")
const Door = preload("res://warehouse_door.gd")
const RoundedBox = preload("res://rounded_box.gd")
const Palette = preload("res://warehouse_palette.gd")
const Lighting = preload("res://warehouse_lighting.gd")
const Art = preload("res://warehouse_art.gd")
const Explorer = preload("res://player.gd")
const Prefabs = preload("res://art/assets/prefabs/industrial_prefabs.gd")

const WALL_HEIGHT := 4.20
const AMBIENT_LIGHTS_OFF := 0.032
const DELIVERY_PAD := Rect2(-2.63, -1.85, 1.9, 1.9)
const CONSOLE_POSITION := Vector3(1.58, 0.0, -1.4)

var console: StaticBody3D
var cameras: Array[Camera3D] = []
var layout: Layout
var objectives: Array[StaticBody3D] = []
var facility_lights_on := false
var preview_workers: Array[StaticBody3D] = []

var _room_environment: Environment
var _ceiling_lights: Array[SpotLight3D] = []
var _shadow_candidates: Array[SpotLight3D] = []
var _shadow_update_time := 0.0

var _palette := Palette.new()
var _art: Art
var _wall := _palette.concrete
var _floor: Material = _palette.sealed_slab
var _roof := _palette.ceiling
var _door_paint := _palette.door
var _steel := _palette.enamel
var _cold := _palette.cold
var _tread := _palette.tread
var _wood := _palette.wood
var _hazard := _palette.hazard
var _safety_green := _palette.safety_green
var _pipe := _palette.rust
var _screen := _palette.screen
var _dark := _palette.dark
var _lamp := _palette.lamp_cool
var _warm_lamp := _palette.lamp_warm
var _fonts := SystemFont.new()
var _zone_paints: Dictionary[Color, Material] = {}
var _boxes: Dictionary[Vector3, BoxMesh] = {}
var _rounded_boxes: Dictionary[Vector4, ArrayMesh] = {}
var _furnishing_cell: Vector2i
var _furnishing_slots: Array[Rect2] = []


func build(map_layout: Layout = null) -> void:
	layout = map_layout if map_layout != null else Layout.new()
	get_viewport().use_occlusion_culling = true
	_fonts.font_names = PackedStringArray(["Microsoft YaHei UI", "Microsoft YaHei", "Noto Sans CJK SC"])
	var world_environment := WorldEnvironment.new()
	_room_environment = _environment(AMBIENT_LIGHTS_OFF)
	world_environment.environment = _room_environment
	add_child(world_environment)
	_art = Art.new(_palette)
	_art.name = "IndustrialDetails"
	add_child(_art)

	for cell: Vector2i in layout.rooms:
		_art.begin_room(cell, layout.seed_value, layout.code(cell))
		_build_room(cell)
		if cell == Vector2i.ZERO:
			_build_depot()
		_art.decorate_room(layout, cell)
		_art.finish_room()
	_ceiling_lights.append_array(_art.fixture_lights)
	_build_objective(layout.objective_rooms[0], layout.objective_offsets[layout.objective_rooms[0]], "蓝色冷藏箱", Color("#3997c9"))
	_build_objective(layout.objective_rooms[1], layout.objective_offsets[layout.objective_rooms[1]], "黄色样本箱", Color("#d6a343"))
	for cell in layout.camera_rooms:
		_add_camera(cell)
	set_facility_lights(facility_lights_on)


func set_facility_lights(enabled: bool) -> void:
	facility_lights_on = enabled
	_shadow_update_time = 0.0
	Lighting.apply_facility_state(_room_environment, enabled)
	for light in _ceiling_lights:
		light.visible = enabled
	for surface in [_lamp, _warm_lamp, _screen, _safety_green, _palette.lamp_red]:
		surface.emission_enabled = enabled
	for item in objectives:
		var crate_surface: StandardMaterial3D = item.get_meta("surface")
		crate_surface.emission_enabled = enabled


func place_preview_workers() -> void:
	if not preview_workers.is_empty():
		return
	var candidates: Array[Vector2i] = []
	for cell: Vector2i in layout.rooms:
		if layout.code(cell) == "B3":
			for neighbor in layout.neighbors(cell):
				if layout.code(neighbor) == "A6":
					candidates.push_front(neighbor)
				else:
					candidates.append(neighbor)
	for cell: Vector2i in layout.rooms:
		if not candidates.has(cell):
			candidates.append(cell)
	var shape := CapsuleShape3D.new()
	shape.height = 1.76
	shape.radius = 0.34
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = shape
	query.collision_mask = 1
	var space := get_world_3d().direct_space_state
	for cell: Vector2i in candidates:
		if cell == Vector2i.ZERO or layout.objective_offsets.has(cell) or layout.profiles[cell] == Layout.Profile.CORRIDOR:
			continue
		for local: Vector2 in [Vector2(-1.12, -1.12), Vector2(1.12, -1.12), Vector2(1.12, 1.12), Vector2(-1.12, 1.12)]:
			if not _preview_spot_clear(cell, local):
				continue
			var point := Layout.center(cell) + Vector3(local.x, 0.0, local.y)
			query.transform = Transform3D(Basis.IDENTITY, point + Vector3.UP * 0.89)
			if not space.intersect_shape(query, 1).is_empty():
				continue
			if not preview_workers.is_empty() and preview_workers[0].position.distance_to(point) < 1.0:
				continue
			var worker := StaticBody3D.new()
			var first := preview_workers.is_empty()
			worker.name = "TorchWorker" if first else "CargoWorker"
			worker.position = point
			worker.rotation.y = atan2(local.x,local.y) if first else atan2(-local.x,-local.y)
			var collision := CollisionShape3D.new()
			collision.shape = shape
			collision.position.y = 0.88
			worker.add_child(collision)
			var model := Explorer.WorkerScene.instantiate() as Explorer.Worker
			worker.add_child(model)
			add_child(worker)
			model.set_tool_visible(first)
			model.set_carrying(not first)
			preview_workers.append(worker)
			if preview_workers.size() == 2:
				return


func _preview_spot_clear(cell: Vector2i, local: Vector2) -> bool:
	var outline := layout.room_outline(cell)
	for corner: Vector2 in [Vector2(-0.56, -0.56), Vector2(0.56, -0.56), Vector2(0.56, 0.56), Vector2(-0.56, 0.56)]:
		if not Geometry2D.is_point_in_polygon(local + corner, outline):
			return false
	for neighbor in layout.neighbors(cell):
		var door := Vector2(neighbor - cell) * Layout.ROOM_SIZE * 0.5
		if Geometry2D.get_closest_point_to_segment(local, Vector2.ZERO, door).distance_to(local) < 0.91:
			return false
	return true


func _process(delta: float) -> void:
	if not facility_lights_on:
		return
	_shadow_update_time -= delta
	if _shadow_update_time > 0.0:
		return
	_shadow_update_time = 0.24
	var view := get_viewport().get_camera_3d()
	if view == null:
		return
	var eye := view.global_position
	_shadow_candidates.sort_custom(func(a: SpotLight3D, b: SpotLight3D) -> bool:
		return a.global_position.distance_squared_to(eye) < b.global_position.distance_squared_to(eye))
	for index in _shadow_candidates.size():
		var light := _shadow_candidates[index]
		var should_cast := index < 3 and light.global_position.distance_squared_to(eye) < 144.0
		if light.shadow_enabled != should_cast:
			light.shadow_enabled = should_cast


func room_name_at(point: Vector3) -> String:
	var cell := Vector2i(roundi(point.x / Layout.ROOM_SIZE), roundi(point.z / Layout.ROOM_SIZE))
	return layout.rooms.get(cell, "")


func has_local_mist(point: Vector3) -> bool:
	var cell := Vector2i(roundi(point.x / Layout.ROOM_SIZE), roundi(point.z / Layout.ROOM_SIZE))
	return layout.rooms.has(cell) and layout.recipe(cell) in Art.MIST_ROOM_CODES


func _environment(ambient_energy: float, low_light_camera: bool = false) -> Environment:
	return Lighting.create_environment(ambient_energy, low_light_camera)

func _build_room(cell: Vector2i) -> void:
	_furnishing_cell = cell
	_furnishing_slots.clear()
	var center := Layout.center(cell)
	var size := Layout.ROOM_SIZE
	var half := size * 0.5
	var code := layout.recipe(cell)
	var floor_surface := _floor
	if code in ["C4","N5","E2"]:
		floor_surface = _tread
	elif code in Art.MIST_ROOM_CODES or code == "N1":
		floor_surface = _palette.wet_slab
	_solid(center + Vector3(0, -0.12, 0), Vector3(size, 0.24, size), floor_surface)
	_solid(center + Vector3(0, WALL_HEIGHT + 0.1, 0), Vector3(size, 0.2, size), _roof)

	_boundary(center + Vector3(half, 0, 0), Vector3.FORWARD,
		cell, cell + Vector2i.RIGHT, layout.east_doors.get(cell, 0.0))
	_boundary(center + Vector3(0, 0, half), Vector3.RIGHT,
		cell, cell + Vector2i.DOWN, layout.south_doors.get(cell, 0.0))
	if not layout.rooms.has(cell + Vector2i.LEFT):
		_boundary(center + Vector3(-half, 0, 0), Vector3.FORWARD, cell, cell + Vector2i.LEFT, 0.0)
	if not layout.rooms.has(cell + Vector2i.UP):
		_boundary(center + Vector3(0, 0, -half), Vector3.RIGHT, cell, cell + Vector2i.UP, 0.0)

	_build_partitions(cell, center)
	if layout.objective_offsets.has(cell):
		_furnish_target_room(center, code, layout.objective_offsets[cell])
	elif layout.profiles[cell] == Layout.Profile.CORRIDOR:
		_furnish_corridor(cell, center)
	elif layout.profiles[cell] == Layout.Profile.CHAMFERED:
		_furnish_chamfered(cell, center, code)
	else:
		_furnish_room(cell, center, code)
	if _furnishing_slots.is_empty() and cell != Vector2i.ZERO and layout.profiles[cell] != Layout.Profile.CORRIDOR and not layout.objective_offsets.has(cell):
		for quadrant: Vector2i in Layout.CORNERS:
			var candidate := center + Vector3(quadrant.x * 2.25, 0, quadrant.y * 2.25)
			if _furnish_group(candidate, Prefabs.primary_group(code)):
				break
	if code == "N1" and not layout.objective_offsets.has(cell):
		for x: float in [2.28,-2.28]:
			if _place_original("b3_wash_booth",center+Vector3(x,0,-2.15),-signf(x)*PI/2):
				_place_original("b3_overpack",center+Vector3(x,0,-1.11),-signf(x)*PI/2)
				break
	_place_trolley(cell, center, code)
	var lamp_position := center + Vector3(0, WALL_HEIGHT - 0.16, 0)
	if code in ["S0", "A1", "A4", "B2", "W2", "C4", "N1", "N5"] or layout.profiles[cell] == Layout.Profile.HALL:
		var color := Color("#c3d9e4") if cell.x >= 1 else Color("#efd5ab")
		_ceiling_light(lamp_position, color, 1.83 if code == "S0" else 1.62, true)
		if code in ["A4", "A6", "B2"]:
			_ceiling_light(lamp_position + Vector3(1.85, 0, -1.68), Color("#efc591"), 1.04, false)
	elif code in ["E1", "E2", "N3", "W4"]:
		var tint := Color("#b6ced9") if cell.x >= 1 else Color("#d8c6a6")
		_ceiling_light(lamp_position, tint, 0.93, false)
	elif code in ["A0", "W3", "B3", "N2", "C0", "C2", "C5", "E3"]:
		_ceiling_light(lamp_position, Color("#b7d2e6"), 1.21, true)


func _place_trolley(cell: Vector2i, center: Vector3, code: String) -> void:
	if layout.objective_offsets.has(cell) or layout.profiles[cell] not in [Layout.Profile.HALL, Layout.Profile.ROOM]:
		return
	var offset: Vector3
	if code in ["A1", "A2", "B2", "C3"]:
		offset = Vector3(2.35, 0, 2.20)
	elif code in ["A4", "A6", "C6"]:
		offset = Vector3(-2.37, 0, 2.20)
	else:
		return
	var point := center + offset
	if not _reserve_furnishing(point, Vector2(0.96, 1.3)):
		return
	var collision := StaticBody3D.new()
	collision.position = point
	add_child(collision)
	_box_collision(collision, Vector3(0.96, 1.16, 1.3), Vector3.UP * 0.58)
	_art.trolley(point)


func _build_partitions(cell: Vector2i, center: Vector3) -> void:
	var outline := layout.room_outline(cell)
	var half := Layout.ROOM_SIZE * 0.5
	for index in outline.size():
		var a := outline[index]
		var b := outline[(index + 1) % outline.size()]
		if (is_equal_approx(absf(a.x), half) and is_equal_approx(a.x, b.x)) \
				or (is_equal_approx(absf(a.y), half) and is_equal_approx(a.y, b.y)):
			continue
		var middle := (a + b) * 0.5
		var delta := b - a
		# Keep the original overlapping collision caps, but butt straight visual
		# sections together. Coplanar faces double the additive shadow pass.
		var wall := StaticBody3D.new()
		wall.position = center + Vector3(middle.x, WALL_HEIGHT * 0.5, middle.y)
		wall.rotation.y = atan2(-delta.y, delta.x)
		add_child(wall)
		_box_collision(wall,Vector3(delta.length()+0.24,WALL_HEIGHT,0.24))
		var prev := a - outline[posmod(index-1,outline.size())]
		var next := outline[(index+2)%outline.size()] - b
		var left := 0.0 if prev.normalized().dot(delta.normalized()) > 0.9999 else 0.12
		var right := 0.0 if next.normalized().dot(delta.normalized()) > 0.9999 else 0.12
		var width := delta.length()+left+right
		var shift := Vector3.RIGHT*((right-left)*0.5)
		var size := Vector3(width,WALL_HEIGHT,0.24)
		_mesh_box(shift,size,_palette.damp_wall if has_local_mist(center) else _wall,wall)
		_art.queue_wall_occluder(wall.transform*shift,size,wall.basis)
		_mesh_box(shift+Vector3.UP*(0.395-WALL_HEIGHT*0.5),Vector3(width,0.79,0.29),_steel,wall,0.021)


func _furnish_corridor(cell: Vector2i, center: Vector3) -> void:
	for neighbor in layout.neighbors(cell):
		var offset := neighbor - cell
		var length := 3.38
		var size := Vector3(length, 0.014, 0.44) if offset.x != 0 else Vector3(0.44, 0.014, length)
		var position := center + Vector3(offset.x * length * 0.5, 0.016, offset.y * length * 0.5)
		_mesh_box(position, size, _tread)


func _furnish_chamfered(cell: Vector2i, center: Vector3, code: String) -> void:
	for quadrant in Layout.CORNERS:
		if layout.corner_cuts[cell].has(quadrant):
			continue
		var position := center + Vector3(quadrant.x * 2.24, 0, quadrant.y * 2.30)
		var group := Prefabs.primary_group(code)
		if _furnish_group(position, group):
			break


func _furnish_target_room(center: Vector3, code: String, objective_offset: Vector3) -> void:
	var reserve := center - objective_offset
	_shelf(reserve)


func _boundary(center: Vector3, along: Vector3, from: Vector2i, to: Vector2i, width: float) -> void:
	var span := Layout.ROOM_SIZE + 0.24
	if width == 0.0:
		_wall_side(center, along, span)
		return

	var direction := Vector3(to.x - from.x, 0, to.y - from.y)
	var wide := width >= Layout.WIDE_OPENING
	var height := 3.14 if wide else 2.32
	var side_width := (span - width) * 0.5
	for side: float in [-1.0, 1.0]:
		_wall_side(center + along * (width + side_width) * 0.5 * side, along, side_width)
		var jamb := center + along * (width * 0.5 + 0.055) * side
		_segment(jamb, along, 0.20, 0.0, height, 0.38, _steel, 0.055)
	_segment(center, along, width, height, WALL_HEIGHT - height, 0.24, _wall)
	_segment(center, along, width + 0.24, height - 0.06, 0.19, 0.40, _steel, 0.065)

	var threshold := _door_dimensions(along, width, 0.012, 0.42 if wide else 0.30)
	_mesh_box(center + Vector3.UP * 0.009, threshold, _hazard if wide else _tread)
	_door_sign(center - direction * 0.17, -direction, to, height + 0.34)
	_door_sign(center + direction * 0.17, direction, from, height + 0.34)
	var reinforced := wide or layout.code(from) in ["B3", "A4", "A6", "E1", "E2"] or layout.code(to) in ["B3", "A4", "A6", "E1", "E2"]
	_art.door_frame(center, along, direction, width, height, reinforced)
	if not wide:
		_sliding_door(center, along, direction, width, height, from.x >= 1 or to.x >= 1)


func _sliding_door(center: Vector3, along: Vector3, direction: Vector3, width: float, height: float, cold: bool) -> void:
	var door := Door.new()
	door.position = center + Vector3.UP * (height * 0.5 - 0.019)
	door.slide_offset = along * (width + 0.08)
	add_child(door)
	var panel := _door_dimensions(along, width - 0.05, height - 0.08, 0.18)
	_mesh_box(Vector3.ZERO, panel, _cold if cold else _door_paint, door, 0.063)
	_box_collision(door, panel)

	for side: float in [-1.0, 1.0]:
		var face := direction * side
		var guard := face * 0.089 + Vector3.DOWN * 0.72
		_mesh_box(guard, _door_dimensions(along, width - 0.24, 0.45, 0.04), _steel, door, 0.016)
		var handle := face * 0.118 - along * (width * 0.27)
		_mesh_box(handle, _door_dimensions(along, 0.19, 0.31, 0.067), _dark, door, 0.031)
		_mesh_box(handle + face * 0.041, _door_dimensions(along, 0.084, 0.22, 0.061), _tread, door, 0.028)


func _door_dimensions(along: Vector3, span: float, height: float, depth: float) -> Vector3:
	return Vector3(span, height, depth) if along.x != 0.0 else Vector3(depth, height, span)

func _wall_side(point: Vector3, along: Vector3, span: float) -> void:
	_segment(point, along, span, 0.0, WALL_HEIGHT, 0.24, _wall)
	var skirting := Vector3(span, 0.79, 0.29) if along.x != 0.0 else Vector3(0.29, 0.79, span)
	_mesh_box(point + Vector3.UP * 0.395, skirting, _steel, self, 0.021)


func _segment(point: Vector3, along: Vector3, span: float, bottom: float, height: float, depth: float, surface: Material, bevel := 0.0) -> void:
	var size := Vector3(span, height, depth) if along.x != 0.0 else Vector3(depth, height, span)
	var finish := surface
	if surface == _wall and has_local_mist(point):
		finish = _palette.damp_wall
	var body := _solid(point + Vector3.UP * (bottom + height * 0.5), size, finish, bevel)
	if surface == _wall:
		_art.queue_wall_occluder(body.position, size, body.basis)


func _door_sign(point: Vector3, facing: Vector3, destination: Vector2i, height: float) -> void:
	var title: String = layout.rooms[destination]
	var center := point + Vector3.UP * height
	var width := 1.10 + 0.11 * title.length()
	var backing := Vector3(width, 0.33, 0.035) if facing.x == 0.0 else Vector3(0.035, 0.33, width)
	_mesh_box(center, backing, _dark, self, 0.014)
	var tint := Layout.sector(destination)
	if not _zone_paints.has(tint):
		_zone_paints[tint] = Palette.flat(tint)
	var bar_size := Vector3(width, 0.035, 0.045) if facing.x == 0.0 else Vector3(0.045, 0.035, width)
	_mesh_box(center - Vector3.UP * 0.15 + facing * 0.015, bar_size, _zone_paints[tint])
	_sign(title, center + facing * 0.024, facing, 0.0046, tint.lightened(0.53))


func _build_depot() -> void:
	var pad := Vector3(DELIVERY_PAD.get_center().x, 0.012, DELIVERY_PAD.get_center().y)
	_mesh_box(pad, Vector3(1.9, 0.024, 1.9), _safety_green)
	_mesh_box(pad + Vector3.UP * 0.017, Vector3(1.65, 0.018, 1.65), _tread)
	_sign("道具交付区", Vector3(-1.7, 1.5, -3.84), Vector3.BACK, 0.006)
	_sign("S0   交接控制室", Vector3(0.0, 2.58, -3.84), Vector3.BACK, 0.0067)

	_art.floor_shadow(CONSOLE_POSITION, Vector2(2.1, 1.35))
	console = _solid(CONSOLE_POSITION + Vector3.UP * 0.54, Vector3(1.6, 1.08, 0.74), _steel, 0.09)
	_mesh_box(CONSOLE_POSITION + Vector3(0, 1.1, 0), Vector3(1.67, 0.12, 0.86), _tread, self, 0.045)
	_art.place_model("psx_crt_monitor", CONSOLE_POSITION + Vector3(-0.30, 1.17, -0.04), Vector3(0.67, 0.60, 0.45))
	_art.place_model("psx_pc_tower", CONSOLE_POSITION + Vector3(0.36, 1.17, -0.06), Vector3(0.26, 0.48, 0.44))
	_art.place_model("psx_desk_radio", CONSOLE_POSITION + Vector3(0.35, 1.17, 0.24), Vector3(0.27, 0.26, 0.12), Basis(Vector3.UP, -0.18))
	_box_collision(console, Vector3(1.4, 0.58, 0.2), Vector3(0, 0.83, -0.2))
	_sign("监控台", CONSOLE_POSITION + Vector3(0, 1.03, 0.47), Vector3.BACK, 0.0047, Color("#b5ded1"))


func _place_original(id: String, point: Vector3, yaw := 0.0) -> bool:
	var size := _art.assets.size_for(id)
	var basis := Basis(Vector3.UP,yaw)
	var extent := basis.x.abs()*size.x + basis.z.abs()*size.z
	var footprint := Vector2(extent.x,extent.z)
	if not _reserve_furnishing(point,footprint):
		return false
	_art.place_model(id,point,Vector3.ZERO,basis,true)
	_art.floor_shadow(point,footprint+Vector2(0.34,0.34))
	return true


func _furnish_room(cell: Vector2i, center: Vector3, code: String) -> void:
	match code:
		"S0":
			return
		"A4", "A6", "A3", "C6":
			var back_offset := -2.93 if layout.width_between(cell, cell + Vector2i.UP) < Layout.WIDE_OPENING else -2.0
			if not _shelf(center + Vector3(-2.16, 0, back_offset)):
				_shelf(center + Vector3(-2.16, 0, -2.0))
			if code in ["A4", "A6"]:
				var cabinet_z := -2.95 if back_offset < -2.5 else 2.50
				if not _furnish_group(center + Vector3(2.02, 0, cabinet_z), "service"):
					_furnish_group(center + Vector3(2.02, 0, 2.50), "service", Basis(Vector3.UP, PI))
			else:
				_shelf(center + Vector3(2.16, 0, 2.0))
			if code == "A6":
				_place_original("b3_floodlight",center+Vector3(-2.64,0,-1.41),0.38)
				_place_original("b3_compressor",center+Vector3(-2.48,0,1.84),PI/2)
				_place_original("b3_pallet_jack",center+Vector3(2.05,0,2.58),-PI/2)
				_place_original("b3_roll_cage",center+Vector3(2.32,0,1.51),-PI/2)
		"B1", "B2", "C3":
			_conveyor(center + Vector3(2.22, 0.0, -2.15))
			_wooden_load(center + Vector3(-2.12, 0.0, 2.6))
			_mesh_box(center + Vector3(0, 0.011, 2.99), Vector3(4.9, 0.014, 0.15), _hazard)
			var barrier := center + Vector3(-2.72, 0, -2.56)
			if _reserve_furnishing(barrier, Vector2(1.35, 0.48)):
				_art.place_model("psx_road_barricade", barrier, Vector3(1.35, 0.85, 0.42), Basis.IDENTITY, true)
		"W2", "W4", "W1":
			_furnish_group(center + Vector3(-2.48, 0, -2.30), "repair")
			_pipe_bank(center + Vector3(3.52, 0, 2.18))
		"W3", "C2", "E1", "E2", "N3":
			_utility_bank(center + Vector3(-2.66, 0, -2.26))
			if code in ["E1","E2","N3"]:
				_place_original("b3_switchgear",center+Vector3(2.86,0,-2.21),-PI/2)
				_place_original("b3_diesel",center+Vector3(-2.40,0,2.36),PI/2)
			_pipe_bank(center + Vector3(3.52, 0, 2.18))
		"A0", "C0", "B3", "N2", "C5", "E3":
			_pipe_bank(center + Vector3(-3.52, 0, -2.14))
			_mesh_box(center + Vector3(0, 0.017, 0), Vector3(0.53, 0.016, 5.4), _tread)
		"N1", "N5":
			_shelf(center + Vector3(2.24, 0, 2.01))
			_furnish_group(center + Vector3(-2.58, 0, 2.32), "repair" if code == "N1" else "equipment")
		"C4", "N4":
			_solid(center + Vector3(-2.52, 0.9, -2.22), Vector3(2.17, 1.8, 1.72), _cold, 0.11)
			_pipe_bank(center + Vector3(3.52, 0, 2.18))
		_:
			_furnish_group(center + Vector3(-2.04, 0, 2.32), _art.room_group(code))
			_furnish_group(center + Vector3(2.24, 0, -2.32), "discarded" if code in ["A5", "C7"] else "freight")


func _reserve_furnishing(point: Vector3, size: Vector2) -> bool:
	var local := point - Layout.center(_furnishing_cell)
	var bounds := Rect2(Vector2(local.x, local.z) - size * 0.5, size)
	var expanded := bounds.grow(0.12)
	var outline := layout.room_outline(_furnishing_cell)
	for corner in [expanded.position, expanded.end, Vector2(expanded.end.x, expanded.position.y), Vector2(expanded.position.x, expanded.end.y)]:
		if not Geometry2D.is_point_in_polygon(corner, outline):
			return false
	for slot: Rect2 in _furnishing_slots:
		if slot.grow(0.12).intersects(bounds):
			return false
	# Preserve the capsule route from the centre to every connected opening.
	for neighbor in layout.neighbors(_furnishing_cell):
		var direction := neighbor - _furnishing_cell
		var width := layout.width_between(_furnishing_cell, neighbor)
		var reach := Vector2(direction) * 4.0
		var lane := Rect2(Vector2(minf(0, reach.x), minf(0, reach.y)), Vector2(absf(reach.x), absf(reach.y))).grow(0.60)
		if lane.intersects(bounds):
			return false
		if width >= Layout.WIDE_OPENING:
			var mouth := Rect2(Vector2(direction) * 3.55 - (Vector2(0.65, width * 0.5 + 0.18) if direction.x != 0 else Vector2(width * 0.5 + 0.18, 0.65)),
				Vector2(1.30, width + 0.36) if direction.x != 0 else Vector2(width + 0.36, 1.30))
			if mouth.intersects(bounds):
				return false
	_furnishing_slots.append(bounds)
	return true


func _furnish_group(point: Vector3, kind: String, basis := Basis.IDENTITY) -> bool:
	match kind:
		"storage": return _shelf(point)
		"freight": return _wooden_load(point)
		_:
			if not _reserve_furnishing(point, Prefabs.footprint(kind)):
				return false
			_art.place_group(kind, point, basis)
			return true


func _shelf(point: Vector3) -> bool:
	if not _reserve_furnishing(point, Prefabs.footprint("storage")):
		return false
	_art.place_group("storage", point)
	var body := StaticBody3D.new()
	body.position = point
	add_child(body)
	_box_collision(body, Vector3(2.56, 2.45, 0.95), Vector3.UP * 1.225)
	body.set_meta("asset_kind", "container")
	body.set_meta("title", "货架")
	return true


func _wooden_load(point: Vector3) -> bool:
	if not _reserve_furnishing(point, Prefabs.footprint("freight")):
		return false
	_art.place_group("freight", point)
	var body := StaticBody3D.new()
	body.position = point
	add_child(body)
	_box_collision(body, Vector3(1.93, 0.98, 1.42), Vector3.UP * 0.49)
	body.set_meta("asset_kind", "container")
	body.set_meta("title", "托盘货箱")
	return true


func _conveyor(point: Vector3) -> void:
	if not _reserve_furnishing(point, Vector2(1.42, 2.9)):
		return
	_art.decorate_conveyor(point)
	_solid(point + Vector3.UP * 0.49, Vector3(1.38, 0.98, 2.86), _steel, 0.10)
	for index in 8:
		var z := (float(index) - 3.5) * 0.31
		_mesh_box(point + Vector3(0, 0.99, z), Vector3(1.14, 0.09, 0.19), _tread, self, 0.035)
	_mesh_box(point + Vector3(0, 0.66, 1.44), Vector3(1.09, 0.16, 0.02), _hazard)


func _utility_bank(point: Vector3) -> void:
	_furnish_group(point, "equipment")


func _pipe_bank(point: Vector3) -> void:
	_pipe_section(point + Vector3(0, 2.47, 0), Vector3.FORWARD, 3.05, 0.095, _pipe)
	_pipe_section(point + Vector3(0, 2.77, 0), Vector3.FORWARD, 3.05, 0.086, _steel)
	for offset: float in [-1.12, 1.12]:
		_mesh_box(point + Vector3(0, 2.62, offset), Vector3(0.33, 0.57, 0.12), _steel)


func _pipe_section(point: Vector3, axis: Vector3, length: float, radius: float, surface: Material) -> void:
	var pipe := CylinderMesh.new()
	pipe.top_radius = radius
	pipe.bottom_radius = radius
	pipe.height = length
	pipe.radial_segments = 12
	pipe.rings = 1
	var basis := Basis(Vector3.UP.cross(axis).normalized(), PI / 2.0)
	if _art.collecting:
		_art.queue_static_mesh(pipe, surface, self, Transform3D(basis, point))
		return
	var instance := MeshInstance3D.new()
	instance.transform = Transform3D(basis, point)
	instance.mesh = pipe
	instance.material_override = surface
	add_child(instance)


func _build_objective(cell: Vector2i, offset: Vector3, title: String, tint: Color) -> void:
	var point := Layout.center(cell) + offset
	_solid(point + Vector3.UP * 0.16, Vector3(1.26, 0.32, 1.22), _wood)
	_mesh_box(point + Vector3.UP * 0.014, Vector3(1.72, 0.015, 1.63), _hazard)
	var surface := Palette.textured("enamel_chipped", tint, 0.78, 0.88, 0.12, 0.23)
	surface.emission = tint
	surface.emission_energy_multiplier = 0.13
	var box := StaticBody3D.new()
	box.position = point + Vector3.UP * 0.53
	add_child(box)
	var model_size := Vector3(0.58, 0.42, 0.48)
	var visual := _art.assets.visual("psx_military_ammo_box", model_size)
	visual.position.y = -model_size.y * 0.5
	visual.material_override = surface
	box.add_child(visual)
	_box_collision(box, model_size)
	box.set_meta("title", title)
	box.set_meta("surface", surface)
	box.set_meta("asset_kind", "pickup")
	box.set_meta("asset_id", "psx_military_ammo_box")
	box.set_meta("asset_mesh", visual.mesh)
	box.set_meta("asset_scale", visual.scale)
	var label := _sign(title, box.position + Vector3.UP * 0.35, Vector3.BACK, 0.0032, tint.lightened(0.52))
	_mesh_box(Vector3(0.0, 0.032, 0.249), Vector3(0.21, 0.14, 0.022), _palette.paper, box, 0.012)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.reparent(box)
	objectives.append(box)


func _add_camera(cell: Vector2i) -> void:
	var center := Layout.center(cell)
	var corner := layout.camera_offsets[cell]
	var mount := center + Vector3(corner.x * 3.25, WALL_HEIGHT - 0.43, corner.y * 3.25)
	var camera := Camera3D.new()
	camera.position = mount
	camera.fov = 83.0
	camera.near = 0.08
	camera.set_cull_mask_value(Explorer.FLASHLIGHT_HAZE_LAYER, false)
	camera.set_cull_mask_value(Explorer.HANDS_LAYER, false)
	camera.environment = _environment(0.94, true)
	add_child(camera)
	var aim := center + Vector3(0, 0.64, 0)
	if layout.objective_offsets.has(cell):
		aim += layout.objective_offsets[cell] * 0.65
	camera.look_at(aim)
	cameras.append(camera)
	var bracket := Vector3(corner.x, 0, corner.y).normalized() * 0.26
	var camera_housing := _art.assets.visual("psx_security_camera", Vector3(0.24, 0.19, 0.44))
	camera_housing.position = mount + bracket + Vector3.UP * 0.12
	var facing := aim - mount
	camera_housing.rotation.y = atan2(facing.x, facing.z)
	add_child(camera_housing)
	_mesh_box(mount + bracket + Vector3.UP * 0.48, Vector3(0.085, 0.44, 0.08), _dark)


func _ceiling_light(point: Vector3, tint: Color, energy: float, casts_shadow: bool) -> void:
	_mesh_box(point + Vector3.UP * 0.065, Vector3(1.84, 0.17, 0.43), _palette.steel, self, 0.035)
	_mesh_box(point - Vector3.UP * 0.025, Vector3(1.63, 0.042, 0.24),
		_warm_lamp if tint.r > tint.b else _lamp, self, 0.012)
	for side: float in [-1, 1]:
		_mesh_box(point + Vector3(0, 0.005, side * 0.185), Vector3(1.71, 0.06, 0.057),
			_palette.enamel, self, 0.013)
		_mesh_box(point + Vector3(side * 0.83, 0.008, 0), Vector3(0.115, 0.143, 0.43),
			_palette.rust, self, 0.025)
		_mesh_box(point + Vector3(side * 0.65, 0.135, 0), Vector3(0.16, 0.09, 0.38),
			_palette.steel, self, 0.012)
	var light := Lighting.industrial_spot(point - Vector3.UP * 0.075, tint, energy, false)
	add_child(light)
	_ceiling_lights.append(light)
	if energy >= 0.9:
		light.add_child(Lighting.luminaire_bounce(tint, energy))
	if casts_shadow:
		_shadow_candidates.append(light)

func _sign(title: String, point: Vector3, facing: Vector3, pixel_size: float, tint := Color("#e4ece7")) -> Label3D:
	var label := Label3D.new()
	label.text = title
	label.font = _fonts
	label.shaded = true
	label.font_size = 40
	label.outline_size = 7
	label.pixel_size = pixel_size
	label.modulate = tint
	label.outline_modulate = Color("#182222")
	label.position = point
	label.rotation.y = atan2(facing.x, facing.z)
	add_child(label)
	return label


func _solid(point: Vector3, size: Vector3, surface: Material, bevel := 0.0) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = point
	add_child(body)
	_mesh_box(Vector3.ZERO, size, surface, body, bevel)
	_box_collision(body, size)
	return body


func _box_collision(body: PhysicsBody3D, size: Vector3, offset := Vector3.ZERO) -> void:
	var shape := BoxShape3D.new()
	shape.size = size
	var collision := CollisionShape3D.new()
	collision.shape = shape
	collision.position = offset
	body.add_child(collision)


func _mesh_box(point: Vector3, size: Vector3, surface: Material, parent: Node3D = self, bevel := 0.0) -> void:
	var mesh: Mesh
	if bevel > 0.0:
		var radius := minf(bevel, minf(size.x, minf(size.y, size.z)) * 0.47)
		var key := Vector4(size.x, size.y, size.z, radius)
		if not _rounded_boxes.has(key):
			_rounded_boxes[key] = RoundedBox.mesh(size, radius)
		mesh = _rounded_boxes[key]
	else:
		if not _boxes.has(size):
			var box := BoxMesh.new()
			box.size = size
			_boxes[size] = box
		mesh = _boxes[size]
	if _art != null and _art.collecting and (parent == self or (parent is StaticBody3D and not (parent is Door))):
		_art.queue_static_mesh(mesh, surface, parent, Transform3D(Basis.IDENTITY, point))
		return
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = surface
	instance.position = point
	parent.add_child(instance)
