extends Node3D

const Pickup = preload("res://pickup.gd")
const Layout = preload("res://warehouse_layout.gd")
const Palette = preload("res://warehouse_palette.gd")
const Lighting = preload("res://warehouse_lighting.gd")
const RoundedBox = preload("res://rounded_box.gd")
const AssetLibrary = preload("res://art/assets/industrial_library.gd")
const Prefabs = preload("res://art/assets/prefabs/industrial_prefabs.gd")
const MIST_ROOM_CODES := ["B3", "C4", "C5", "N5", "E2", "W3"]

enum Wear { CONTACT, OIL, WATERMARKS, DUST, SCUFFS }

var fixture_lights: Array[SpotLight3D] = []
var _flat_batch := Palette.flat(Color.WHITE)
var _rail_paint := Palette.flat(Color("#dcb356"))
var _tinted_meshes := {}
var _palette: Palette
var assets: AssetLibrary
var room_code := ""
var placed_models: Dictionary = {}
var battery_lights: Array[SpotLight3D] = []
var _origin := Vector3.ZERO
var _chunk: Node3D
var _rng := RandomNumberGenerator.new()
var _batches: Dictionary[Material, SurfaceTool] = {}
var _model_instances: Dictionary = {}
var _pending_meshes: Array[Dictionary] = []
var _occlusion_vertices := PackedVector3Array()
var _occlusion_indices := PackedInt32Array()
var collecting: bool:
	get:
		return _chunk != null
var _boxes: Dictionary[Vector4, Mesh] = {}
var _pipes: Dictionary[Vector2, CylinderMesh] = {}
var _quads: Dictionary[Vector3, ArrayMesh] = {}
var _dust_mesh: QuadMesh
var _dust_fade := Gradient.new()
var _sign_font := SystemFont.new()


func _init(palette: Palette) -> void:
	_palette = palette
	_rail_paint.roughness = 0.34
	_rail_paint.metallic = 0.17
	_rail_paint.metallic_specular = 0.50
	_flat_batch.vertex_color_use_as_albedo = true
	_flat_batch.vertex_color_is_srgb = true
	assets = AssetLibrary.new(palette)
	_sign_font.font_names = PackedStringArray(["Microsoft YaHei UI", "Microsoft YaHei", "Noto Sans CJK SC"])
	_dust_mesh = QuadMesh.new()
	_dust_mesh.size = Vector2(0.027,0.027)
	var dust_material := ShaderMaterial.new()
	dust_material.shader = preload("res://airborne_dust.gdshader")
	_dust_mesh.material = dust_material
	_dust_fade.offsets = PackedFloat32Array([0.0,0.18,0.74,1.0])
	_dust_fade.colors = PackedColorArray([Color.TRANSPARENT,Color.WHITE,Color.WHITE,Color.TRANSPARENT])


func begin_room(cell: Vector2i, seed_value: int, code := "") -> void:
	room_code = code
	_origin = Layout.center(cell)
	_chunk = Node3D.new()
	_chunk.name = "Details_%d_%d" % [cell.x, cell.y]
	_chunk.position = _origin
	add_child(_chunk)
	_rng.seed = hash([seed_value, cell])


# Parent transforms are resolved after the room is built; partition walls may rotate after creation.
func queue_static_mesh(mesh: Mesh, material: Material, parent: Node3D, local_transform: Transform3D) -> void:
	_pending_meshes.append({"mesh": mesh, "material": material, "parent": parent, "transform": local_transform})


func queue_wall_occluder(point: Vector3, size: Vector3, basis: Basis) -> void:
	var box := BoxOccluder3D.new()
	box.size = (size - Vector3.ONE * 0.035).max(Vector3.ONE * 0.02)
	var transform := Transform3D(basis, point - _origin)
	var start := _occlusion_vertices.size()
	for vertex: Vector3 in box.get_vertices():
		_occlusion_vertices.append(transform * vertex)
	for index: int in box.get_indices():
		_occlusion_indices.append(start + index)


func place_model(id: String, point: Vector3, size := Vector3.ZERO, basis := Basis.IDENTITY, collision := false) -> void:
	if Pickup.SUPPLIES.has(id):
		var data: Array = Pickup.SUPPLIES[id]
		var item := Pickup.new()
		item.configure(id,data[0],data[1],assets.visual(id,size))
		item.transform = Transform3D(basis,point-_origin+Vector3.UP*(item.size.y*0.5+0.008))
		_chunk.add_child(item)
		placed_models[id] = placed_models.get(id,0)+1
		return
	var transform := assets.placement(id, point - _origin, size, basis)
	if not _model_instances.has(id):
		_model_instances[id] = []
	_model_instances[id].append(transform)
	placed_models[id] = placed_models.get(id, 0) + 1
	if collision:
		var body := StaticBody3D.new()
		body.transform = Transform3D(basis, point - _origin)
		body.set_meta("asset_id", id)
		var kind: String = assets.descriptor(id).kind
		body.set_meta("asset_kind", kind if kind in ["container", "equipment"] else "decoration")
		body.set_meta("title", _asset_title(id))
		var shape := BoxShape3D.new()
		shape.size = assets.size_for(id, size).max(Vector3.ONE * 0.025)
		var collider := CollisionShape3D.new()
		collider.shape = shape
		collider.position.y = shape.size.y * 0.5
		body.add_child(collider)
		_chunk.add_child(body)


func place_pushable(id: String, point: Vector3, size := Vector3.ZERO, basis := Basis.IDENTITY) -> void:
	var extent := assets.size_for(id, size)
	var body := RigidBody3D.new()
	body.transform = Transform3D(basis, point - _origin + Vector3.UP * (extent.y * 0.5 + 0.012))
	body.mass = 18.0
	body.linear_damp = 2.1
	body.angular_damp = 2.4
	body.axis_lock_angular_x = true
	body.axis_lock_angular_z = true
	body.set_meta("asset_kind", "pushable")
	body.set_meta("asset_id", id)
	var material := PhysicsMaterial.new()
	material.friction = 0.8
	body.physics_material_override = material
	var collision := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = maxf(extent.x, extent.z) * 0.49
	shape.height = extent.y
	collision.shape = shape
	body.add_child(collision)
	var visual := assets.visual(id, size)
	visual.position.y = -extent.y * 0.5
	body.add_child(visual)
	_chunk.add_child(body)
	placed_models[id] = placed_models.get(id, 0) + 1


func _asset_title(id: String) -> String:
	if assets.ORIGINAL.has(id):
		return assets.ORIGINAL[id]
	match id:
		"psx_metal_locker": return "储物柜"
		"psx_filing_cabinet": return "文件柜"
		"psx_wooden_crate", "psx_military_ammo_box", "q_prop_crate3": return "货箱"
		"psx_toolbox_red": return "工具箱"
		"psx_fuse_box": return "配电箱"
		"psx_crt_monitor", "psx_pc_tower", "q_prop_computer": return "监测设备"
		_: return "设施"


func place_group(kind: String, point: Vector3, basis := Basis.IDENTITY) -> void:
	Prefabs.group(self, kind, point, basis, _rng.randi_range(0, 1))


func room_group(code: String) -> String:
	return Prefabs.choose_group(code, _rng)


func finish_room() -> void:
	var chunk_inverse := _chunk.global_transform.affine_inverse()
	for pending in _pending_meshes:
		var transform: Transform3D = chunk_inverse * pending["parent"].global_transform * pending["transform"]
		_append(pending["mesh"], pending["material"], transform)
	_pending_meshes.clear()
	for id: String in _model_instances:
		var transforms: Array = _model_instances[id]
		if transforms.size() >= 8:
			# Repeated identical assets share a draw mesh and a room-local instance buffer.
			var multimesh := MultiMesh.new()
			multimesh.transform_format = MultiMesh.TRANSFORM_3D
			multimesh.mesh = assets.visual_mesh(id)
			multimesh.instance_count = transforms.size()
			for index in transforms.size():
				multimesh.set_instance_transform(index, transforms[index])
			var instances := MultiMeshInstance3D.new()
			instances.multimesh = multimesh
			_chunk.add_child(instances)
		else:
			for transform: Transform3D in transforms:
				for part: Dictionary in assets.model(id).parts:
					_append(part.mesh, part.material, transform * part.transform, part.surface)
	_model_instances.clear()
	if not _occlusion_vertices.is_empty():
		var occluder := ArrayOccluder3D.new()
		occluder.set_arrays(_occlusion_vertices, _occlusion_indices)
		var instance := OccluderInstance3D.new()
		instance.occluder = occluder
		_chunk.add_child(instance)
	_occlusion_vertices.clear()
	_occlusion_indices.clear()
	for material: Material in _batches:
		var instance := MeshInstance3D.new()
		instance.mesh = _batches[material].commit()
		instance.material_override = material
		if material == _palette.wear:
			instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_chunk.add_child(instance)
	_batches.clear()
	_chunk = null


func decorate_room(layout: Layout, cell: Vector2i) -> void:
	var segments := _wall_segments(layout, cell)
	segments.sort_custom(func(a: PackedVector2Array, b: PackedVector2Array) -> bool:
		return (a[1] - a[0]).length_squared() > (b[1] - b[0]).length_squared())
	var code := layout.recipe(cell)
	var industrial := code in ["B3", "W2", "W4", "W3", "E1", "E2", "N3", "C2", "C4", "C5"]
	var index := 0
	for segment: PackedVector2Array in segments:
		if index >= 4:
			break
		var delta := segment[1] - segment[0]
		if delta.length() < 1.4:
			continue
		var tangent := delta.normalized()
		var midpoint := (segment[0] + segment[1]) * 0.5
		_dress_wall(midpoint, tangent, delta.length(), index, industrial, code)
		if index <= 1 and delta.length() > 2.6:
			_imported_wall_module(midpoint, tangent, delta.length(), index, code)
		if index <= 1 and code in ["C4", "C5", "C6", "N5", "E2"]:
			_insulation_panels(midpoint, tangent, delta.length())
		if index == 0 and code in ["W2", "N3", "C5", "E2", "A0"]:
			_emergency_fixture(midpoint, tangent)
		index += 1

	# Suspended dust and faint low mist are sparse, local effects.
	if code in ["S0", "A1", "A4", "A6", "B2", "B3", "W2", "C4", "N1", "N5", "E2"]:
		_dust_cluster(layout,cell)
	if code in MIST_ROOM_CODES:
		_local_mist()
	if code == "B3":
		_battery_emergency(layout, cell)
	if layout.profiles[cell] == Layout.Profile.CORRIDOR:
		_corridor_ceiling(layout, cell, code == "B3")
		_corridor_floor(layout, cell, code == "B3")
	elif code in ["A4", "A6"]:
		_freight_service_details()
	elif code in ["E1", "E2", "N3"]:
		place_model("q_platform_darkplates", _origin + Vector3(-2.51, 0.025, -2.22), Vector3(1.86, 0.0, 1.55))


func door_frame(center: Vector3, along: Vector3, direction: Vector3, width: float, height: float, reinforced: bool) -> void:
	var basis := Basis(along, Vector3.UP, along.cross(Vector3.UP))
	for face_sign: float in [-1.0, 1.0]:
		var normal := direction * face_sign
		for jamb_sign: float in [-1.0, 1.0]:
			var jamb := center + along * ((width * 0.5 + 0.13) * jamb_sign) + normal * 0.193
			# Narrow steel reveals catch side light alongside the darker rubber seal.
			_box(jamb + Vector3.UP * (height * 0.5) + normal * 0.028,
				Vector3(0.08, height - 0.13, 0.065), _palette.steel, basis, 0.015)
			var seal := center + along * ((width * 0.5 + 0.018) * jamb_sign) + normal * 0.17
			_box(seal + Vector3.UP * (height * 0.5), Vector3(0.047, height - 0.1, 0.047),
				_palette.rubber, basis, 0.01)
			for y: float in [0.29, height - 0.25]:
				_box(jamb + normal * 0.057 + Vector3.UP * y, Vector3(0.086, 0.078, 0.034),
					_palette.rust, basis, 0.012)
			if width >= Layout.WIDE_OPENING:
				_box(jamb + Vector3.UP * 1.18, Vector3(0.16, 0.53, 0.03), _palette.hazard, basis)
		_box(center + normal * 0.232 + Vector3.UP * (height + 0.035),
			Vector3(width + 0.17, 0.075, 0.045), _palette.steel, basis, 0.016)
		var wear_center := center + normal * 0.83 + Vector3.UP * 0.033
		_wear_stamp(wear_center, Vector2(minf(width + 0.58, 2.9), 1.2), Wear.SCUFFS,
			basis * Basis(Vector3.RIGHT, -PI / 2.0))
		if not reinforced:
			continue
		# The reinforced columns sit outside the preserved sliding-door opening.
		var face_basis := Basis(along * face_sign, Vector3.UP, normal)
		for side: float in [-1.0, 1.0]:
			var pillar := center + along * (width * 0.5 + 0.24) * side + normal * 0.255
			place_model("q_column_simple", pillar, Vector3(0.26, height - 0.17, 0.17), face_basis)
		var controls := center + along * (width * 0.5 + 0.52) * face_sign + normal * 0.20
		place_model("q_prop_accesspoint", controls + Vector3.UP * 1.03, Vector3(0.21, 0.33, 0.14), face_basis, true)
		_box(controls + normal * 0.085 + Vector3.UP * 1.40, Vector3(0.085, 0.044, 0.035), _palette.lamp_red, face_basis)
		_box(center + normal * 0.27 + Vector3.UP * (height + 0.11),
			Vector3(width + 0.52, 0.09, 0.10), _palette.hazard, face_basis, 0.013)

func decorate_shelf(point: Vector3) -> void:
	floor_shadow(point, Vector2(3.3, 1.85))
	for x: float in [-1.25, 1.25]:
		for y: float in [0.3, 1.04, 2.02]:
			_box(point + Vector3(x, y, 0.653), Vector3(0.09, 0.075, 0.032), _palette.rust)
	_box(point + Vector3(0, 1.1, 0.663), Vector3(0.48, 0.075, 0.026), _palette.hazard)
	_box(point + Vector3(-0.53, 0.49, 0.467), Vector3(0.66, 0.045, 0.018), _palette.rubber)
	_box(point + Vector3(0.48, 1.38, 0.481), Vector3(0.29, 0.12, 0.018), _palette.paper)
	for level: float in [0.19, 1.12, 2.08]:
		_box(point + Vector3(0, level - 0.024, 0.663), Vector3(2.52, 0.075, 0.048),
			_palette.steel, Basis.IDENTITY, 0.016)
		_box(point + Vector3(0, level - 0.08, -0.61), Vector3(2.45, 0.06, 0.055), _palette.dark)
	for slope: float in [-1.0, 1.0]:
		var brace := Vector2(2.24, slope * 1.87)
		_box(point + Vector3(0, 1.19, -0.655), Vector3(brace.length(), 0.061, 0.049),
			_palette.steel, Basis(Vector3.BACK, brace.angle()), 0.012)


func decorate_load(point: Vector3) -> void:
	floor_shadow(point, Vector2(2.65, 2.24))
	for x: float in [-0.66, 0.0, 0.66]:
		_box(point + Vector3(x, 0.085, 0.723), Vector3(0.14, 0.085, 0.023), _palette.rubber)
	_box(point + Vector3(-0.47, 0.77, 0.645), Vector3(0.086, 0.78, 0.018), _palette.rubber)
	_box(point + Vector3(-0.26, 0.79, 0.645), Vector3(0.22, 0.12, 0.018), _palette.paper)
	_box(point + Vector3(0.44, 0.61, 0.59), Vector3(0.34, 0.06, 0.018), _palette.steel)
	for x: float in [-0.84, -0.10]:
		_box(point + Vector3(x, 0.74, 0.638), Vector3(0.062, 0.73, 0.039), _palette.wood, Basis.IDENTITY, 0.012)
	for y: float in [0.42, 1.12]:
		_box(point + Vector3(-0.47, y, 0.64), Vector3(0.83, 0.048, 0.041), _palette.wood, Basis.IDENTITY, 0.011)
	_box(point + Vector3(0.46, 0.77, 0.41), Vector3(0.67, 0.034, 0.73), _palette.steel, Basis.IDENTITY, 0.012)


func decorate_utility(point: Vector3) -> void:
	floor_shadow(point, Vector2(2.5, 1.75))
	_wear_stamp(point + Vector3(0.55, 0.031, 0.66), Vector2(1.35, 1.0), Wear.OIL, Basis(Vector3.RIGHT, -PI / 2))
	for x: float in [-0.62, 0, 0.62]:
		_box(point + Vector3(x, 1.11, 0.562), Vector3(0.596, 1.95, 0.04),
			_palette.enamel, Basis.IDENTITY, 0.016)
		_box(point + Vector3(x, 2.035, 0.592), Vector3(0.51, 0.039, 0.023), _palette.steel)
	for x: float in [-0.32, 0.32]:
		_box(point + Vector3(x, 1.04, 0.567), Vector3(0.028, 1.96, 0.032), _palette.dark)
	for x: float in [-0.61, 0, 0.61]:
		_box(point + Vector3(x + 0.11, 1.15, 0.591), Vector3(0.11, 0.27, 0.075), _palette.steel, Basis.IDENTITY, 0.026)
		for y: float in [0.24, 2.02]:
			_box(point + Vector3(x, y, 0.599), Vector3(0.093, 0.075, 0.027), _palette.rust)
	_box(point + Vector3(0, 0.55, 0.607), Vector3(0.85, 0.29, 0.035), _palette.dark)
	for index in 6:
		_box(point + Vector3(0, 0.45 + index * 0.044, 0.632),
			Vector3(0.72, 0.019, 0.035), _palette.rust)


	# A used insulated screwdriver and loose retaining strap remain on the cabinet.
	_pipe(point + Vector3(-0.42, 2.235, 0.16), 0.23, 0.037, Basis.IDENTITY, _palette.rubber)
	_pipe(point + Vector3(-0.17, 2.235, 0.16), 0.31, 0.014, Basis.IDENTITY, _palette.steel)
	_box(point + Vector3(0.49, 2.227, -0.21), Vector3(0.32, 0.039, 0.14), _palette.rust)
	# An open service bay and a crooked cover suggest an interrupted repair.
	_box(point + Vector3(-0.65, 0.57, 0.572), Vector3(0.33, 0.43, 0.027), _palette.dark)
	_box(point + Vector3(-0.57, 0.45, 0.63), Vector3(0.31, 0.39, 0.035), _palette.rust,
		Basis(Vector3.BACK, -0.18) * Basis(Vector3.UP, 0.18), 0.012)
	_box(point + Vector3(-0.69, 0.68, 0.60), Vector3(0.031, 0.16, 0.042), _palette.rubber)


func decorate_conveyor(point: Vector3) -> void:
	floor_shadow(point, Vector2(2.1, 3.6))
	_wear_stamp(point + Vector3(-0.66, 0.030, -0.92), Vector2(1.25, 1.4), Wear.OIL, Basis(Vector3.RIGHT, -PI / 2))
	for x: float in [-0.59, 0.59]:
		_box(point + Vector3(x, 1.05, 0), Vector3(0.085, 0.13, 2.68), _palette.steel, Basis.IDENTITY, 0.025)
		for z: float in [-1.12, 0, 1.12]:
			_box(point + Vector3(x, 0.34, z), Vector3(0.13, 0.48, 0.14), _palette.rust)
			_box(point + Vector3(x, 1.21, z), Vector3(0.08, 0.35, 0.08), _palette.rust, Basis.IDENTITY, 0.02)
		_box(point + Vector3(x, 1.39, 0), Vector3(0.09, 0.09, 2.64), _palette.hazard, Basis.IDENTITY, 0.026)
	_box(point + Vector3(0.702, 0.63, 0.38), Vector3(0.025, 0.33, 0.51), _palette.dark)


func trolley(point: Vector3) -> void:
	floor_shadow(point, Vector2(1.5, 1.95))
	_box(point + Vector3.UP * 0.34, Vector3(0.91, 0.15, 1.26), _palette.enamel, Basis.IDENTITY, 0.045)
	for x: float in [-0.35, 0.35]:
		for z: float in [-0.48, 0.48]:
			_pipe(point + Vector3(x, 0.13, z), 0.10, 0.125, Basis.IDENTITY, _palette.rubber)
		_box(point + Vector3(x, 0.71, 0.49), Vector3(0.09, 0.75, 0.09), _palette.steel, Basis.IDENTITY, 0.025)
	_box(point + Vector3(0, 1.07, 0.49), Vector3(0.79, 0.08, 0.10), _palette.rubber, Basis.IDENTITY, 0.025)
	_box(point + Vector3(-0.14, 0.54, -0.14), Vector3(0.49, 0.27, 0.61), _palette.wood, Basis.IDENTITY, 0.042)


func floor_shadow(point: Vector3, size: Vector2) -> void:
	_wear_stamp(Vector3(point.x, 0.032, point.z), size, Wear.CONTACT, Basis(Vector3.RIGHT, -PI / 2))


func _dress_wall(midpoint: Vector2, tangent: Vector2, span: float, index: int, industrial: bool, code: String) -> void:
	var along := Vector3(tangent.x, 0, tangent.y)
	var inward := Vector3(-tangent.y, 0, tangent.x)
	var basis := Basis(along, Vector3.UP, inward)
	var anchor := _origin + Vector3(midpoint.x, 0, midpoint.y)
	var usable := minf(span - 0.3, 6.4)

	# Wall sections, joints and a capital beam give the otherwise simple concrete its scale.
	_wall_sections(anchor, along, inward, basis, usable, industrial, index)
	_box(anchor + inward * 0.18 + Vector3.UP * 3.85, Vector3(usable, 0.22, 0.20), _palette.steel, basis, 0.026)
	_box(anchor + inward * 0.248 + Vector3.UP * 3.74, Vector3(usable, 0.052, 0.09), _palette.enamel, basis)
	if span > 2.3:
		var support := anchor + along * (usable * 0.39) + inward * 0.16
		_box(support + Vector3.UP * 1.98, Vector3(0.21, 3.79, 0.15), _palette.enamel, basis, 0.025)
		_box(support + inward * 0.065 + Vector3.UP * 1.98, Vector3(0.075, 3.58, 0.045), _palette.steel, basis, 0.012)
		_box(support + Vector3.UP * 0.37, Vector3(0.30, 0.34, 0.19), _palette.rust, basis, 0.02)
		_box(support + inward * 0.09 + Vector3.UP * 0.36, Vector3(0.085, 0.09, 0.028), _palette.steel, basis)
		if index == 0:
			_wear_stamp(anchor + along * (usable * 0.35) + inward * 0.199 + Vector3.UP * 0.39,
				Vector2(1.33, 0.72), Wear.DUST, basis)

	if index == 0 or (index == 1 and industrial):
		var runoff := index == 0 and (industrial or code in ["A4", "A6", "A3", "A5", "B2"])
		if runoff or (index == 0 and code != "S0" and _rng.randf() < 0.17):
			var insulated := code in ["C4", "C5", "C6", "N5", "E2"]
			var layer := 0.204 if insulated else 0.158
			_wear_stamp(anchor + inward * layer - along * (usable * 0.32) + Vector3.UP * 1.95,
				Vector2(minf(1.54, usable * 0.62), 2.24), Wear.WATERMARKS, basis)
		_pipe(anchor + inward * 0.33 + Vector3.UP * 3.02, usable, 0.10, basis, _palette.rust)
		_pipe(anchor + inward * 0.28 + Vector3.UP * 3.33, usable, 0.077, basis, _palette.steel)
		for side: float in [-0.33, 0.33]:
			_pipe(anchor + inward * 0.33 + along * (usable * side) + Vector3.UP * 3.02,
				0.11, 0.13, basis, _palette.steel)
			_box(anchor + inward * 0.19 + along * (usable * side) + Vector3.UP * 3.18,
				Vector3(0.12, 0.63, 0.37), _palette.enamel, basis, 0.014)
			_box(anchor + inward * 0.13 + along * (usable * side) + Vector3.UP * 3.18,
				Vector3(0.22, 0.66, 0.05), _palette.steel, basis)
		_box(anchor + inward * 0.39 + Vector3.UP * 3.57, Vector3(usable, 0.085, 0.28), _palette.dark, basis)
		for side: float in [-1, 1]:
			_box(anchor + inward * (0.39 + side * 0.12) + Vector3.UP * 3.64,
				Vector3(usable, 0.12, 0.04), _palette.steel, basis)
	elif index == 1 or (index == 2 and _rng.randf() < 0.33):
		_vent(anchor + inward * 0.155 + Vector3.UP * 2.72, basis)
	if index == 0 and (industrial or code in ["A1", "A2", "B2", "C3"]):
		_scattered_parts(anchor + inward * 0.54 - along * (usable * 0.25), basis, industrial)
		if industrial:
			_junction_box(anchor + inward * 0.155 + along * (usable * 0.25), basis)
	if index == 1 and span >= 2.1:
		var message := "检修区 / 高压" if industrial else "货运区 / 注意通行"
		if code in ["A0", "C0", "B3", "N2", "C5", "E3"]:
			message = "通道 / 禁止堆放"
		_warning_plate(anchor + inward * 0.19 + Vector3.UP * 1.68, basis, message)


func _imported_wall_module(midpoint: Vector2, tangent: Vector2, span: float, index: int, code: String) -> void:
	var along := Vector3(tangent.x, 0, tangent.y)
	var inward := Vector3(-tangent.y, 0, tangent.x)
	var basis := Basis(along, Vector3.UP, inward)
	var anchor := _origin + Vector3(midpoint.x, 0, midpoint.y)
	var width := minf(span - 0.38, 2.1)
	var freight_left_wall := code in ["A4", "A6"] and inward.x > 0.85
	if (index == 0 and code in ["B3", "A4", "A6", "W2", "W4", "E1", "E2", "N3", "C4"]) or freight_left_wall:
		var panel_offset := minf(span * 0.27, 1.30) if freight_left_wall else minf(width * 0.25, 0.52)
		var panel := anchor - along * panel_offset + inward * 0.22
		place_model("psx_fuse_box", panel + Vector3.UP * 1.19, Vector3(0.62, 0.80, 0.24), basis, true)
		place_model("psx_fuse_box", panel + along * 0.59 + Vector3.UP * 1.27, Vector3(0.30, 0.46, 0.17), basis)
		for offset: float in [-0.18, 0.16]:
			var conduit := panel + along * offset + inward * 0.045 + Vector3.UP * 2.50
			_pipe(conduit, 1.0, 0.034, Basis(Vector3.UP, -along, inward), _palette.steel)
			_box(conduit - Vector3.UP * 0.27, Vector3(0.12, 0.055, 0.075), _palette.rust, basis)
		_warning_plate(panel + inward * 0.16 + along * 0.61 + Vector3.UP * 2.03, basis, "380V / 检修断电")
		_wear_stamp(panel - along * 0.34 + inward * 0.03 + Vector3.UP * 1.25,
			Vector2(1.1, 1.4), Wear.WATERMARKS, basis)
		if code == "B3":
			place_model("q_topcables_straight", anchor + inward * 0.16 + Vector3.UP * 3.77,
				Vector3(minf(span - 0.3, 3.3), 0.34, 0.21), basis)
	elif index == 1 and code in ["N1", "S0", "E1", "C4"]:
		place_model("q_wallastra_straight_flat_window", anchor + inward * 0.24 + Vector3.UP * 1.01,
			Vector3(width, 1.35, 0.17), basis)
	elif index == 1 or code == "B3":
		place_model("q_prop_vent_wide", anchor + inward * 0.19 + Vector3.UP * 2.64,
			Vector3(minf(width, 1.25), 0.14, 0.47), basis * Basis(Vector3.RIGHT, PI / 2.0))
		if code == "B3":
			place_model("b3_eyewash", anchor + along*0.42 + inward*0.36 + Vector3.UP*0.76, Vector3.ZERO, basis, true)
			place_model("psx_fuse_box", anchor - along * minf(span * 0.25, 1.10) + inward * 0.19 + Vector3.UP * 1.16,
				Vector3(0.43, 0.56, 0.18), basis)
	else:
		place_model("q_wallband_straight", anchor + inward * 0.205 + Vector3.UP * 0.09,
			Vector3(width, 0.64, 0.045), basis)


func _corridor_ceiling(layout: Layout, cell: Vector2i, detailed: bool) -> void:
	for neighbor in layout.neighbors(cell):
		var offset := neighbor - cell
		var direction := Vector3(offset.x, 0, offset.y)
		var across := direction.cross(Vector3.UP)
		var basis := Basis(direction, Vector3.UP, across)
		var point := _origin + direction * 2.24
		place_model("psx_vent_duct", point + Vector3.UP * 3.61 + across * 0.40,
			Vector3(2.32, 0.39, 0.49), basis)
		if not detailed:
			_box(point + Vector3.UP * 3.94, Vector3(0.15, 0.17, 2.35), _palette.steel, basis, 0.028)
			continue
		for depth: float in [-0.76, 0.76]:
			_box(point + direction * depth + across * 0.40 + Vector3.UP * 3.78,
				Vector3(0.10, 0.46, 0.58), _palette.steel, basis, 0.02)
			_box(point + direction * depth + Vector3.UP * 3.94,
				Vector3(0.15, 0.17, 2.35), _palette.steel, basis, 0.028)
		place_model("psx_fluorescent_light", point + Vector3.UP * 3.74 - across * 0.45,
			Vector3(1.31, 0.13, 0.22), basis * Basis(Vector3.RIGHT, PI))
		# Mount one warm pool beneath each existing twin tube. Keep it short
		# and off the shadow budget, with a shallow angle across the handrail.
		var tube := Lighting.industrial_spot(point + Vector3.UP*3.55 - across*0.45, Color("#ffd39d"),0.56,false)
		tube.spot_range = 4.55
		tube.spot_angle = 36.0
		tube.light_specular = 0.52
		add_child(tube)
		tube.look_at(tube.global_position - Vector3.UP*3.0 - across*0.29,direction)
		fixture_lights.append(tube)
		for rail: float in [0.51,0.39]:
			_box(point + Vector3.UP*3.66 - across*rail, Vector3(1.24,0.048,0.052), _palette.lamp_warm, basis)
		_box(point + Vector3.UP * 3.60 - across * 0.82, Vector3(2.55, 0.09, 0.30), _palette.dark, basis)
		for side: float in [-1.0, 1.0]:
			_box(point + Vector3.UP * 3.67 - across * (0.82 + side * 0.13),
				Vector3(2.55, 0.14, 0.045), _palette.steel, basis)


func _corridor_floor(layout: Layout, cell: Vector2i, detailed: bool) -> void:
	for neighbor in layout.neighbors(cell):
		var offset := neighbor - cell
		var direction := Vector3(offset.x, 0, offset.y)
		var across := Vector3.UP.cross(direction)
		var basis := Basis(across, Vector3.UP, direction)
		var point := _origin + direction * 2.12
		if detailed:
			# Return both grab rails to the solid wall away from the door and junction.
			var rail_basis := Basis(direction,Vector3.UP,-across)
			for side: float in [-1.0,1.0]:
				var grip := _origin+direction*2.46+across*side*1.085+Vector3.UP*0.925
				_pipe(grip,1.78,0.036,rail_basis,_rail_paint)
				for end: float in [-0.86,0.86]:
					var joint := grip+direction*end
					_pipe(joint+across*side*0.076,0.18,0.035,basis,_rail_paint)
					_pipe(joint+across*side*0.137,0.038,0.074,basis,_palette.steel)
					_pipe(joint-direction*end*0.11,0.048,0.038,rail_basis,_palette.dark)
			# A recessed steel grating between the edge strips, clear of the door tracks.
			_box(point + Vector3.UP*0.028,Vector3(1.48,0.012,2.35),_palette.rubber,basis)
			for bar in 26:
				_box(point+direction*(bar-12.5)*0.09+Vector3.UP*0.04,Vector3(1.48,0.014,0.026),_palette.steel,basis)
			for bar in 13:
				_box(point+across*(bar-6)*0.12+Vector3.UP*0.04,Vector3(0.017,0.012,2.35),_palette.steel,basis)
			place_model("q_platform_squares", point + across * 0.93 + Vector3.UP * 0.027,
				Vector3(0.24, 0.0, 2.45), basis)
		_box(point - across * 0.92 + Vector3.UP * 0.023, Vector3(0.09, 0.012, 2.35), _palette.hazard, basis)
		_wear_stamp(point + across * 0.51 + Vector3.UP * 0.041, Vector2(0.72, 2.1), Wear.SCUFFS,
			basis * Basis(Vector3.RIGHT, -PI / 2.0))
		if detailed:
			_wear_stamp(point + across * 0.82 + Vector3.UP * 0.042, Vector2(0.7, 0.9), Wear.OIL,
				basis * Basis(Vector3.RIGHT, -PI / 2.0))


func _battery_emergency(layout: Layout, cell: Vector2i) -> void:
	var neighbors := layout.neighbors(cell)
	if neighbors.is_empty():
		return
	var offset := neighbors[0] - cell
	var inward := Vector3(-offset.x, 0, -offset.y)
	var across := Vector3.UP.cross(inward)
	var basis := Basis(across, Vector3.UP, inward)
	var position := _origin - inward * 3.72 + across * 1.09 + Vector3.UP * 2.65
	_box(position, Vector3(0.29, 0.13, 0.12), _palette.dark, basis, 0.02)
	_box(position + inward * 0.071, Vector3(0.15, 0.06, 0.03), _palette.lamp_red, basis)
	var light := Lighting.emergency_spot(position + inward * 0.15)
	light.light_energy = 0.25
	light.spot_range = 2.8
	light.shadow_enabled = false
	add_child(light)
	light.look_at(light.global_position + inward * 1.0 - Vector3.UP * 0.5)
	battery_lights.append(light)


func _freight_service_details() -> void:
	# The warehouse uses long services along the side, leaving the primary light and path unobstructed.
	for z: float in [-1.95, 0.0, 1.95]:
		place_model("psx_vent_duct", _origin + Vector3(-2.15, 3.58, z),
			Vector3(1.95, 0.38, 0.57), Basis(Vector3.UP, PI / 2.0))
		_box(_origin + Vector3(-2.15, 3.79, z - 0.74), Vector3(0.68, 0.46, 0.095), _palette.steel, Basis.IDENTITY, 0.025)
		_box(_origin + Vector3(0, 3.98, z), Vector3(7.42, 0.21, 0.24), _palette.steel, Basis.IDENTITY, 0.025)
		_box(_origin + Vector3(-2.75, 3.75, z), Vector3(0.29, 0.09, 1.95), _palette.dark)
		for side: float in [-1.0, 1.0]:
			_box(_origin + Vector3(-2.75 + side * 0.12, 3.81, z), Vector3(0.045, 0.14, 1.95), _palette.enamel)
	var floor := Basis(Vector3.RIGHT, -PI / 2.0)
	_wear_stamp(_origin + Vector3(-1.63, 0.039, -0.55), Vector2(1.4, 3.2), Wear.SCUFFS, floor)
	_wear_stamp(_origin + Vector3(2.63, 0.041, -2.00), Vector2(1.2, 1.6), Wear.OIL, floor)
	_wear_stamp(_origin + Vector3(-2.80, 0.038, -2.74), Vector2(1.4, 1.0), Wear.CONTACT, floor)
	# A flush grate with cross pieces visually reads as a drainage trench.
	var drain := _origin + Vector3(-2.80, 0.020, -0.55)
	_box(drain, Vector3(0.32, 0.018, 2.5), _palette.dark)
	for index in 16:
		_box(drain + Vector3(0, 0.013, (float(index) - 7.5) * 0.145),
			Vector3(0.27, 0.014, 0.053), _palette.steel)
	for side: float in [-1.0, 1.0]:
		_box(drain + Vector3(side * 0.158, 0.01, 0), Vector3(0.025, 0.018, 2.5), _palette.rust)
	_box(_origin + Vector3(-1.28, 0.022, -1.18), Vector3(0.09, 0.012, 2.75), _palette.hazard)


func _wall_sections(anchor: Vector3, along: Vector3, inward: Vector3, basis: Basis,
		usable: float, industrial: bool, index: int) -> void:
	var panel_count := maxi(1, int(usable / 1.38))
	var width := usable / panel_count
	for segment in panel_count:
		var offset := (float(segment) + 0.5) * width - usable * 0.5
		var point := anchor + along * offset + inward * 0.159
		var panel_material := _palette.steel if industrial else _palette.enamel
		_box(point + Vector3.UP * 0.42, Vector3(width - 0.024, 0.64, 0.055),
			panel_material, basis, 0.015)
		if segment % 2 == 0:
			for side: float in [-1, 1]:
				_box(point + along * (side * (width * 0.5 - 0.10)) + inward * 0.032 + Vector3.UP * 0.66,
					Vector3(0.045, 0.045, 0.024), _palette.rust, basis, 0.009)
		if segment > 0 and segment % 2 == 0 and index <= 1:
			var seam := anchor + along * (offset - width * 0.5) + inward * 0.132
			_box(seam + Vector3.UP * 2.19, Vector3(0.016, 2.63, 0.018), _palette.steel, basis)
	_box(anchor + inward * 0.188 + Vector3.UP * 0.81, Vector3(usable, 0.044, 0.052),
		_palette.steel, basis, 0.01)
	if index <= 1:
		_box(anchor + inward * 0.132 + Vector3.UP * 2.31, Vector3(usable, 0.018, 0.018), _palette.steel, basis)


func _junction_box(point: Vector3, basis: Basis) -> void:
	var box_center := point + Vector3.UP * 1.96 + basis.z * 0.075
	_box(box_center, Vector3(0.46, 0.39, 0.22), _palette.steel, basis, 0.045)
	_box(box_center + basis.z * 0.117, Vector3(0.39, 0.31, 0.041), _palette.enamel, basis, 0.025)
	for side: float in [-1.0, 1.0]:
		_box(box_center + basis.z * 0.14 + basis.x * (side * 0.147), Vector3(0.049, 0.049, 0.027),
			_palette.rust, basis, 0.009)
	var vertical := Basis(Vector3.UP, -basis.x, basis.z)
	_pipe(point + basis.z * 0.11 + Vector3.UP * 2.50, 0.79, 0.032, vertical, _palette.rubber)


func _insulation_panels(midpoint: Vector2, tangent: Vector2, span: float) -> void:
	var along := Vector3(tangent.x, 0, tangent.y)
	var inward := Vector3(-tangent.y, 0, tangent.x)
	var basis := Basis(along, Vector3.UP, inward)
	var anchor := _origin + Vector3(midpoint.x, 1.71, midpoint.y) + inward * 0.142
	var width := minf(span - 0.30, 4.4)
	var count := maxi(1, int(width / 0.84))
	var panel_width := width / count
	for index in count:
		var offset := (float(index) + 0.5) * panel_width - width * 0.5
		var point := anchor + along * offset
		_box(point, Vector3(panel_width - 0.023, 1.56, 0.062), _palette.cold, basis, 0.022)
		_box(point + inward * 0.036 + Vector3.UP * 0.76,
			Vector3(panel_width - 0.042, 0.034, 0.023), _palette.steel, basis)


func _warning_plate(point: Vector3, basis: Basis, message: String) -> void:
	_box(point, Vector3(0.76, 0.33, 0.045), _palette.rust, basis, 0.015)
	_box(point + basis.z * 0.027, Vector3(0.69, 0.26, 0.025), _palette.dark, basis)
	_box(point - Vector3.UP * 0.12 + basis.z * 0.043, Vector3(0.69, 0.038, 0.019), _palette.hazard, basis)
	var label := Label3D.new()
	label.text = message
	label.font = _sign_font
	label.font_size = 30
	label.pixel_size = 0.0023
	label.outline_size = 2
	label.outline_modulate = Color("#241e14")
	label.modulate = Color("#e0ce9b")
	label.shaded = true
	label.transform = Transform3D(basis, point + basis.z * 0.052 - _origin)
	_chunk.add_child(label)


func _scattered_parts(point: Vector3, basis: Basis, industrial: bool) -> void:
	# Scrap is deliberately placed against an existing wall, outside the central walking lane.
	var angle := _rng.randf_range(-0.70, 0.70)
	var paper_basis := basis * Basis(Vector3.UP, angle)
	_box(Vector3(point.x, 0.02, point.z), Vector3(0.29, 0.010, 0.18), _palette.paper, paper_basis)
	if industrial:
		var handle := point + basis.x * 0.28
		handle.y = 0.039
		_pipe(handle, 0.19, 0.023, paper_basis, _palette.rubber)
		_pipe(handle + paper_basis.x * 0.19, 0.25, 0.010, paper_basis, _palette.steel)
	else:
		var cardboard := point + basis.x * 0.31
		cardboard.y = 0.025
		_box(cardboard, Vector3(0.22, 0.026, 0.13), _palette.wood, paper_basis)


func _vent(point: Vector3, basis: Basis) -> void:
	_box(point, Vector3(0.94, 0.55, 0.08), _palette.rust, basis, 0.028)
	_box(point + basis.z * 0.045, Vector3(0.80, 0.41, 0.035), _palette.dark, basis)
	for index in 5:
		_box(point + basis.z * 0.073 + Vector3.UP * (0.16 - index * 0.079),
			Vector3(0.76, 0.039, 0.065), _palette.enamel, basis)
	for x: float in [-0.42, 0.42]:
		_box(point + basis.x * x + basis.z * 0.052 + Vector3.UP * 0.21,
			Vector3(0.046, 0.046, 0.03), _palette.steel, basis)


func _emergency_fixture(midpoint: Vector2, tangent: Vector2) -> void:
	var along := Vector3(tangent.x, 0, tangent.y)
	var inward := Vector3(-tangent.y, 0, tangent.x)
	var basis := Basis(along, Vector3.UP, inward)
	var point := _origin + Vector3(midpoint.x, 2.46, midpoint.y) + inward * 0.24
	_box(point, Vector3(0.35, 0.19, 0.18), _palette.dark, basis, 0.03)
	_box(point + inward * 0.108, Vector3(0.27, 0.12, 0.05), _palette.lamp_red, basis, 0.02)
	var light := Lighting.emergency_spot(point + inward * 0.28)
	add_child(light)
	light.look_at(light.global_position + inward * 0.63 - Vector3.UP)
	fixture_lights.append(light)


func _dust_cluster(layout: Layout, cell: Vector2i) -> void:
	var dust := CPUParticles3D.new()
	dust.position = Vector3(0, 1.75, 0)
	var corridor := room_code == "B3"
	dust.amount = 126 if corridor else 92
	dust.lifetime = 8.0
	dust.preprocess = 8.0
	dust.local_coords = true
	dust.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	dust.layers = Palette.DUST_MASK
	dust.emission_box_extents = Vector3(2.3,1.4,2.3)
	if corridor:
		# Follow the longest connected axis, including rotated and dead-end rooms.
		var links := layout.neighbors(cell)
		var along_x := int(links.has(cell+Vector2i.LEFT))+int(links.has(cell+Vector2i.RIGHT))
		var axis := Vector2i.RIGHT if along_x*2 > links.size() else Vector2i.DOWN
		var start := -3.16 if links.has(cell-axis) else -1.18
		var end := 3.16 if links.has(cell+axis) else 1.18
		dust.position += Vector3(axis.x,0,axis.y)*(start+end)*0.5
		dust.rotation.y = PI/2 if axis == Vector2i.RIGHT else 0.0
		dust.emission_box_extents = Vector3(1.22,1.28,(end-start)*0.5)
	dust.gravity = Vector3(0.0,-0.005,0.0)
	dust.direction = Vector3(0.8,0.1,0.6)
	dust.spread = 165.0
	dust.initial_velocity_min = 0.022
	dust.initial_velocity_max = 0.076
	dust.scale_amount_min = 0.36
	dust.scale_amount_max = 1.0
	dust.color_ramp = _dust_fade
	dust.visibility_range_end = 14.0
	dust.extra_cull_margin = 0.6
	dust.mesh = _dust_mesh
	dust.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_chunk.add_child(dust)


func _local_mist() -> void:
	var sheet := MeshInstance3D.new()
	var mesh := QuadMesh.new()
	mesh.size = Vector2(3.2, 1.25)
	sheet.mesh = mesh
	var material := _palette.mist.duplicate() as StandardMaterial3D
	material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	sheet.material_override = material
	sheet.position = Vector3(0.0, 0.59, -0.35)
	sheet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_chunk.add_child(sheet)
	var drift := sheet.create_tween().set_loops()
	drift.tween_property(sheet, "position:x", 0.36, 4.8).set_trans(Tween.TRANS_SINE)
	drift.tween_property(sheet, "position:x", -0.32, 7.0).set_trans(Tween.TRANS_SINE)


func _wall_segments(layout: Layout, cell: Vector2i) -> Array[PackedVector2Array]:
	var result: Array[PackedVector2Array] = []
	var outline := layout.room_outline(cell)
	var half := Layout.ROOM_SIZE * 0.5
	for index in outline.size():
		var a := outline[index]
		var b := outline[(index + 1) % outline.size()]
		var delta := b - a
		var length := delta.length()
		var direction := Vector2i.ZERO
		if is_equal_approx(absf(a.x), half) and is_equal_approx(a.x, b.x):
			direction.x = 1 if a.x > 0 else -1
		elif is_equal_approx(absf(a.y), half) and is_equal_approx(a.y, b.y):
			direction.y = 1 if a.y > 0 else -1
		var width := layout.width_between(cell, cell + direction) if direction != Vector2i.ZERO else 0.0
		if width > 0.0:
			var unit := delta / length
			var portal := Vector2(direction) * half
			var middle := (portal - a).dot(unit)
			var clearance := width * 0.5 + 0.25
			var before := clampf(middle - clearance, 0, length)
			var after := clampf(middle + clearance, 0, length)
			if before >= 1.4:
				result.append(PackedVector2Array([a, a + unit * before]))
			if length - after >= 1.4:
				result.append(PackedVector2Array([a + unit * after, b]))
		elif length >= 1.4:
			result.append(PackedVector2Array([a, b]))
	return result


func _box(point: Vector3, size: Vector3, material: Material, basis: Basis = Basis.IDENTITY, bevel: float = 0.0) -> void:
	var key := Vector4(size.x, size.y, size.z, bevel)
	if not _boxes.has(key):
		if bevel > 0.0:
			_boxes[key] = RoundedBox.mesh(size, minf(bevel, minf(size.x, minf(size.y, size.z)) * 0.44))
		else:
			var mesh := BoxMesh.new()
			mesh.size = size
			_boxes[key] = mesh
	_append(_boxes[key], material, Transform3D(basis, point - _origin))


func _pipe(point: Vector3, length: float, radius: float, basis: Basis, material: Material) -> void:
	var key := Vector2(length, radius)
	if not _pipes.has(key):
		var mesh := CylinderMesh.new()
		mesh.top_radius = radius
		mesh.bottom_radius = radius
		mesh.height = length
		mesh.radial_segments = 8
		mesh.rings = 1
		_pipes[key] = mesh
	var pipe_basis := basis * Basis(Vector3.BACK, -PI / 2)
	_append(_pipes[key], material, Transform3D(pipe_basis, point - _origin))


func _wear_stamp(point: Vector3, size: Vector2, kind: Wear, basis: Basis) -> void:
	var key := Vector3(size.x, size.y, float(kind))
	if not _quads.has(key):
		var quad := QuadMesh.new()
		quad.size = size
		var arrays := quad.get_mesh_arrays()
		var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var atlas_size := Vector2(1024, 512)
		var tile := Vector2((int(kind) % 4) * 256 + 4, floori(float(kind) / 4) * 256 + 4)
		for index in uv.size():
			uv[index] = (tile + uv[index] * 248.0) / atlas_size
		arrays[Mesh.ARRAY_TEX_UV] = uv
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		_quads[key] = mesh
	_append(_quads[key], _palette.wear, Transform3D(basis, point - _origin))

func _append(mesh: Mesh, material: Material, transform: Transform3D, surface_index := 0) -> void:
	# Share the opaque, untextured paint pass without changing the source meshes.
	if material == _palette.dark or material == _palette.paper:
		var key := [mesh,surface_index,material]
		if not _tinted_meshes.has(key):
			var arrays := mesh.surface_get_arrays(surface_index)
			var colors := PackedColorArray()
			colors.resize(arrays[Mesh.ARRAY_VERTEX].size())
			colors.fill(material.albedo_color)
			arrays[Mesh.ARRAY_COLOR] = colors
			var tinted := ArrayMesh.new()
			tinted.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
			_tinted_meshes[key] = tinted
		mesh = _tinted_meshes[key]
		surface_index = 0
		material = _flat_batch
	if not _batches.has(material):
		var surface := SurfaceTool.new()
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		_batches[material] = surface
	_batches[material].append_from(mesh, surface_index, transform)
