extends SceneTree

# Run with Godot --headless --path . --script res://tests/warehouse_generation_test.gd
const Layout = preload("res://warehouse_layout.gd")
const Door = preload("res://warehouse_door.gd")
const GameScene = preload("res://main.tscn")

var _failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var layouts := {}
	var footprints := {}
	var objective_locations := {}
	for seed in range(1, 401):
		var generated := Layout.new(seed)
		_check_layout(generated)
		var fingerprint := _fingerprint(generated)
		_expect(fingerprint == _fingerprint(Layout.new(seed)), "seed %d is reproducible" % seed)
		layouts[fingerprint] = true
		var footprint := generated.rooms.keys()
		footprint.sort()
		footprints[str(footprint)] = true
		objective_locations[str(generated.objective_rooms)] = true
	_expect(layouts.size() == 400, "all 400 seeds generate distinct maps")
	_expect(footprints.size() > 40, "floor footprints change between rounds")
	_expect(objective_locations.size() > 40, "target room positions change between rounds")
	print("Layout checks: %d seeds, %d floor footprints, %d objective-room combinations." % [
		layouts.size(), footprints.size(), objective_locations.size()])

	if _failures == 0:
		for seed in [17, 97, 294]:
			await _check_scene(seed)
	if _failures == 0:
		print("WAREHOUSE_GENERATION_OK")
	quit(1 if _failures > 0 else 0)


func _check_layout(layout: Layout) -> void:
	var description := "seed %d" % layout.seed_value
	var room_count := layout.rooms.size()
	var edge_count := layout.east_doors.size() + layout.south_doors.size()
	_expect(room_count >= 56 and room_count <= 65, description + " room count")
	var distances := layout.distances_from(Vector2i.ZERO)
	_expect(distances.size() == room_count, description + " all rooms reachable")
	_expect(edge_count >= room_count + 8, description + " at least nine independent loops")
	_expect(not layout.south_doors.has(Vector2i.UP), description + " depot north wall reserved")

	var unique_names := {}
	var irregular_count := 0
	var turning_count := 0
	for cell: Vector2i in layout.rooms:
		_expect(not layout.recipe(cell).is_empty() and layout.rooms[cell].length() > 2, description + " named room and valid recipe")
		_expect(Rect2i(Layout.MAP_ORIGIN,Vector2i(11,8)).has_point(cell),description + " inside monitor plan")
		unique_names[layout.code(cell)] = true
		var outline := layout.room_outline(cell)
		if layout.profiles[cell] == Layout.Profile.CORRIDOR and outline.size() > 6:
			turning_count += 1
		if layout.profiles[cell] in [Layout.Profile.CORRIDOR, Layout.Profile.CHAMFERED]:
			irregular_count += 1
		_expect(Geometry2D.is_point_in_polygon(Vector2.ZERO, outline), description + " centre inside room")
		for neighbor in layout.neighbors(cell):
			_expect(layout.rooms.has(neighbor), description + " edge has a destination")
			# A centre line to every connected doorway must remain inside the room.
			var port := Vector2(neighbor - cell) * (Layout.ROOM_SIZE * 0.5 - 0.04)
			_expect(Geometry2D.is_point_in_polygon(port, outline), description + " doorway on walkable footprint")
	_expect(unique_names.size() == room_count, description + " unique room codes")
	_expect(irregular_count >= 5, description + " irregular room profiles")
	_expect(turning_count >= 2, description + " corridor bends and junctions")

	var wide_count := 0
	for doors in [layout.east_doors, layout.south_doors]:
		for width: float in doors.values():
			if width >= Layout.WIDE_OPENING:
				wide_count += 1
	_expect(wide_count > 0 and wide_count <= 5, description + " limited wide openings")

	_expect(layout.objective_rooms.size() == 2, description + " two target rooms")
	_expect(layout.objective_rooms[0].x >= 2 and layout.objective_rooms[1].x <= -2, description + " separate wings")
	for cell in layout.objective_rooms:
		_expect(distances.get(cell, 0) >= 10, description + " target deep in annex")
		_expect(layout.objective_offsets.has(cell), description + " target has a placement")

	_expect(layout.camera_rooms.size() == Layout.CAMERA_COUNT, description + " six cameras")
	var camera_set := {}
	for cell in layout.camera_rooms:
		camera_set[cell] = true
		_expect(layout.rooms.has(cell) and layout.camera_offsets.has(cell), description + " camera in valid room")
	_expect(camera_set.size() == Layout.CAMERA_COUNT, description + " distinct camera rooms")


func _fingerprint(layout: Layout) -> String:
	return str([layout.rooms, layout._recipes, layout.east_doors, layout.south_doors, layout.profiles,
		layout.corner_cuts, layout.objective_rooms, layout.objective_offsets,
		layout.camera_rooms, layout.camera_offsets])


func _check_scene(seed: int) -> void:
	var game := GameScene.instantiate()
	game.generation_seed = seed
	root.add_child(game)
	current_scene = game
	await _settle()

	var world = game.get_node("Warehouse")
	var layout: Layout = world.layout
	var player: CharacterBody3D = game.get_node("Explorer")
	var camera: Camera3D = player.get("camera")
	var space := player.get_world_3d().direct_space_state
	await _check_art(game, world, player)
	var workers: Array = world.preview_workers
	_expect(workers.size()==2, "seed %d two preview workers" % seed)
	for worker in workers:
		var model = worker.get_node("BioRecoveryWorker")
		_expect(model.rig.get_bone_count()==15 and model.animator.get_animation_list().size()==15 and model.animator.has_animation("jump_right"),"worker rig and actions")
		for module in model.MODULES:
			_expect(model.rig.has_node(module),"worker module "+module)
	_expect(not camera.get_cull_mask_value(19),"local hood is excluded from first person")

	player.call("_set_crouch",true)
	_expect(player.get("_crouched"), "crouch at spawn")
	player.call("_set_crouch",false)
	_expect(not player.get("_crouched"), "standing clearance")
	var door_count := 0
	for node: Node in world.get_children():
		if node is Door:
			door_count += 1
			var has_leaf := false
			for child in node.get_children():
				if child is MeshInstance3D:
					has_leaf = true
			_expect(has_leaf, "seed %d moving door retains its separate leaf mesh" % seed)
			node.open()
	await create_timer(0.58).timeout
	await _settle()

	var capsule := CapsuleShape3D.new()
	capsule.height = player.STAND_HEIGHT
	capsule.radius = 0.29
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = capsule
	query.collision_mask = 1
	query.exclude = [player.get_rid()]
	var checked := 0
	var expected_doors := 0
	for cell: Vector2i in layout.rooms:
		var origin := Layout.center(cell) + Vector3.UP * 0.89
		query.transform = Transform3D(Basis.IDENTITY, origin)
		query.motion = Vector3.ZERO
		_expect(space.intersect_shape(query, 1).is_empty(), "seed %d room centre %s is clear" % [seed, cell])
		for direction: Vector2i in [Vector2i.RIGHT, Vector2i.DOWN]:
			var neighbor := cell + direction
			var width := layout.width_between(cell, neighbor)
			var destination := Layout.center(neighbor) + Vector3.UP * 0.89
			if width <= 0.0:
				var ray := PhysicsRayQueryParameters3D.create(origin, destination, 1, [player.get_rid()])
				_expect(not space.intersect_ray(ray).is_empty(), "seed %d closed boundary %s" % [seed, cell])
				continue
			query.motion = destination - origin
			_expect(space.cast_motion(query)[0] > 0.999, "seed %d passable doorway %s -> %s" % [seed, cell, neighbor])
			checked += 1
			if width < Layout.WIDE_OPENING:
				expected_doors += 1
	_expect(door_count == expected_doors, "seed %d physical sliding door count" % seed)
	_expect(world.cameras.size() == Layout.CAMERA_COUNT, "seed %d rendered monitor count" % seed)

	player.global_position = Vector3(1.58, 0.04, 0.16)
	await _aim(camera, world.console.position + Vector3.UP * 0.72)
	_expect(game.get("_target") == world.console, "seed %d console ray" % seed)
	game.call("_interact")
	for slot in Layout.CAMERA_COUNT:
		var event := InputEventKey.new()
		event.physical_keycode = (KEY_1 + slot) as Key
		event.pressed = true
		game.call("_unhandled_input", event)
		_expect(root.get_camera_3d() == world.cameras[slot], "seed %d camera %d switches" % [seed, slot])
	var grade: ShaderMaterial = game.get("_grade")
	_expect(grade.get_shader_parameter("visor") == false,"monitor bypasses visor")
	game.call("_leave_monitor")
	_expect(grade.get_shader_parameter("visor") == true,"exploration restores visor")

	for index in world.objectives.size():
		var objective: RigidBody3D = world.objectives[index]
		var cell := layout.objective_rooms[index]
		var approach := Layout.center(cell).lerp(objective.global_position, 0.43)
		approach.y = 0.04
		query.transform = Transform3D(Basis.IDENTITY, Layout.center(cell) + Vector3.UP * 0.89)
		query.motion = Vector3(approach.x, 0.89, approach.z) - query.transform.origin
		_expect(space.cast_motion(query)[0] > 0.999, "seed %d target approach clear" % seed)
		player.global_position = approach
		await _aim(camera, objective.global_position)
		_expect(game.get("_target") == objective, "seed %d target pickup ray" % seed)
		game.call("_interact")
		_expect(game.get("_carried") == objective, "seed %d target can be carried" % seed)
		_expect(player.get("avatar").get_node("CarryCase").visible, "carry model visible to surveillance")
		_expect(player.get("held_box").mesh == objective.get_meta("asset_mesh"), "imported objective retains model while held")
		if index == 0:
			player.global_position = Layout.center(cell) + Vector3.UP * 0.04
			var neighbor := layout.neighbors(cell)[0] - cell
			player.rotation.y = atan2(-float(neighbor.x), -float(neighbor.y))
			await _settle()
			game.call("_drop")
			_expect(game.get("_carried") == null and objective.visible and objective.collision_layer == 1, "imported objective can be dropped")
			await _aim(camera, objective.global_position)
			game.call("_interact")
			_expect(game.get("_carried") == objective, "dropped objective can be picked up again")
		player.global_position = Vector3(-1.68, 0.04, -0.9)
		await _settle()
		_expect(game.get("_delivered").has(objective), "seed %d target can be delivered" % seed)

	_expect(game.get("_completed"), "seed %d round completes" % seed)
	print("Scene %d: %d rooms, %d collision-checked passages, monitor and two deliveries." % [
		seed, layout.rooms.size(), checked])

	if seed == 294:
		var event := InputEventKey.new()
		event.physical_keycode = KEY_R
		event.pressed = true
		game.call("_unhandled_input", event)
		await scene_changed
		await _settle()
		var reloaded = current_scene.get_node("Warehouse")
		_expect(reloaded.layout.seed_value != seed, "restart generates a new seed")
		_expect(not current_scene.get("_completed"), "restart resets completion")
		game = current_scene

	current_scene = null
	game.queue_free()
	await process_frame
	await process_frame


func _check_art(game: Node, world: Node3D, player: CharacterBody3D) -> void:
	var layout: Layout = world.get("layout")
	var art: Node3D = world.get_node("IndustrialDetails")
	var palette = world.get("_palette")
	var room_batches := 0
	var mesh_batches := 0
	var instance_batches := 0
	var dust_count := 0
	for node in art.get_children():
		if String(node.name).begins_with("Details_"):
			room_batches += 1
			for detail in node.get_children():
				if detail is MeshInstance3D:
					mesh_batches += 1
				elif detail is MultiMeshInstance3D:
					instance_batches += 1
				elif detail is CPUParticles3D:
					dust_count += 1
					_expect(detail.mesh is QuadMesh and detail.color_ramp != null,"soft fading airborne dust")
					_expect((detail.layers & player.near_visibility.light_cull_mask)==0,"blackout fill excludes dust")
					_expect((detail.layers & player.flashlight.light_cull_mask)!=0,"torch illuminates dust")
	_expect(room_batches == layout.rooms.size(), "one local decoration chunk per room")
	_expect(mesh_batches < room_batches * 20, "decorative geometry stays grouped into material batches")
	var placed: Dictionary = art.get("placed_models")
	if layout.seed_value == 17:
		var library = art.get("assets")
		for id in library.ORIGINAL:
			_expect(placed.has(id), "industrial sample placement "+id)
			var mesh: ArrayMesh = library.visual_mesh(id)
			_expect(mesh.get_faces().size() > 0 and mesh.get_faces().size() <= 6000,"mesh budget "+id)
			_expect(absf(mesh.get_aabb().position.y)<0.002,"bottom pivot "+id)
			_expect(mesh.surface_get_material(0).albedo_texture != null,"industrial atlas "+id)
	var placements := 0
	for amount: int in placed.values():
		placements += amount
	_expect(placed.has("psx_metal_shelf") and placed.has("q_column_simple"), "both CC0 packs are visible in the generated map")
	_expect(placements > 100 and art.get("assets").cache_count() < placements, "normalized assets are cached and reused")
	print("Art: ", placements, " imported placements / ", mesh_batches, " material groups / ", instance_batches, " instance groups")
	var containers := world.find_children("*", "StaticBody3D", true, false)
	for container: StaticBody3D in containers:
		if container.get_meta("asset_kind", "") == "container":
			game.set("_target", container)
			_expect(String(game.call("_interaction_hint")).contains("检查"), "container search prompt")
			game.call("_interact")
			_expect(container.get_meta("searched", false), "container search records state")
			break
	_expect(dust_count > 0 and dust_count <= 11, "bounded atmospheric particle emitters")
	for material: StandardMaterial3D in [palette.concrete, palette.floor, palette.enamel, palette.steel, palette.rust, palette.wood, palette.rubber]:
		_expect(material.albedo_texture != null and material.albedo_texture.get_width() == 256, "original low-res palette loaded")
		_expect(material.normal_enabled and material.normal_texture != null and material.roughness_texture != null, "surface texture channels loaded")

	var finishes := {}
	for surface: StandardMaterial3D in [palette.floor, palette.damp_floor, palette.damp_wall, palette.tread, palette.steel, palette.enamel]:
		var mask := surface.roughness_texture
		_expect(mask != null and mask.get_size() == Vector2(256,256),"architectural finish mask")
		finishes[mask] = true
	_expect(finishes.size() == 6,"distinct architectural roughness maps")
	_expect(palette.steel.metallic > palette.rust.metallic,"brushed steel and oxidation differ")
	var drawn := {}
	for mesh: MeshInstance3D in world.find_children("*","MeshInstance3D",true,false):
		drawn[mesh.material_override] = true
	_expect(drawn.has(palette.sealed_slab) and drawn.has(palette.wet_slab),"floor shaders survive room batching")
	_expect(palette.wet_slab.get_shader_parameter("finish") == palette.damp_floor.roughness_texture,"wet mask bound")
	_expect(palette.wear.albedo_texture.get_width() == 1024, "shared padded wear atlas imported")
	var environment: Environment = world.get("_room_environment")
	_expect(environment.ssao_enabled and environment.fog_enabled and environment.glow_enabled, "environment effects configured")
	var torch: SpotLight3D = player.get("flashlight")
	var camera: Camera3D = player.get("camera")
	var near_fill: OmniLight3D = player.get("near_visibility")
	var haze: MeshInstance3D = player.get("_beam_haze")
	_expect(not torch.visible and near_fill.visible and torch.spot_range >= 12.0, "blackout starts with only close-range visibility")
	_expect(torch.get_parent() == camera and torch.rotation.is_zero_approx() and torch.shadow_enabled, "single shadow-casting spotlight follows camera")
	_expect(torch.get_child_count() == 0, "flashlight has no overlapping spotlights")
	player.call("set_flashlight", true)
	_expect(game.get("_grade").get_shader_parameter("light_level") > 0.0,"torch exposure active")
	_expect(torch.visible and not near_fill.visible and not haze.visible, "flashlight replaces blackout fill")
	player.call("set_local_mist", true)
	_expect(haze.visible, "flashlight scatters in local mist")
	for monitor: Camera3D in world.get("cameras"):
		_expect(not monitor.get_cull_mask_value(20), "monitor excludes first-person haze")
	player.call("set_flashlight", false)
	_expect(game.get("_grade").get_shader_parameter("light_level") == 0.0,"no shadow lift during blackout")
	_expect(not torch.visible and near_fill.visible and not haze.visible, "blackout fill restored when torch is switched off")
	player.call("set_local_mist", false)
	_expect(not world.get("facility_lights_on") and not palette.lamp_red.emission_enabled, "blackout starts dark")
	var event := InputEventKey.new()
	event.physical_keycode = KEY_L
	event.pressed = true
	game.call("_unhandled_input", event)
	await create_timer(0.27).timeout
	await _settle()
	_expect(world.get("facility_lights_on") and palette.lamp_red.emission_enabled, "facility and emergency lighting switch on")
	_expect(not near_fill.visible, "blackout fill disabled when facility lights are on")
	var shadow_count := 0
	for light: SpotLight3D in world.get("_ceiling_lights"):
		_expect(light.visible, "facility fixture renders locally")
		if light.shadow_enabled:
			shadow_count += 1
	_expect(shadow_count >= 1 and shadow_count <= 3, "limited nearby shadow-casting fixtures")
	game.call("_unhandled_input", event)
	_expect(not world.get("facility_lights_on") and not palette.lamp_red.emission_enabled, "all facility fixtures return to blackout")
	_expect(near_fill.visible, "blackout fill restored after facility lights switch off")


func _aim(camera: Camera3D, point: Vector3) -> void:
	var player := camera.get_parent().get_parent() as CharacterBody3D
	await _settle()
	var offset := point - camera.global_position
	player.rotation.y = atan2(-offset.x, -offset.z)
	camera.get_parent().rotation.x = atan2(offset.y, Vector2(offset.x, offset.z).length())
	await _settle()


func _settle() -> void:
	for frame in 4:
		await physics_frame
	await process_frame


func _expect(ok: bool, message: String) -> void:
	if not ok:
		_failures += 1
		push_error("FAIL: " + message)
