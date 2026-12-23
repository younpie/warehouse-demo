extends CharacterBody3D

const WorkerScene = preload("res://art/characters/bio_recovery_worker.tscn")
const Worker = preload("res://art/characters/bio_worker.gd")
const BODY_LAYER := 19
const HANDS_LAYER := 18
const STAND_HEIGHT := 1.76
const STAND_EYE_HEIGHT := 1.59
const CROUCH_HEIGHT := 1.41
const SPEED := Worker.WALK_SPEED
const CROUCH_SPEED := Worker.CROUCH_SPEED
const RUN_SPEED := 4.5
const JUMP_SPEED := 2.85
const Pickup = preload("res://pickup.gd")
const Inventory = preload("res://inventory.gd")
var inventory := Inventory.new()
var _two_handed := false
var _hand_fill := OmniLight3D.new()
const MOUSE_SENSITIVITY := 0.0024
const FLASHLIGHT_RANGE := 16.0
const FLASHLIGHT_HALF_ANGLE := 46.0
const FLASHLIGHT_ENERGY := 4.1
const FLASHLIGHT_NEAR_LIMIT := 1.15
const FLASHLIGHT_HAZE_LAYER := 20
const FLASHLIGHT_HAZE := preload("res://flashlight_haze.gdshader")

var avatar: Worker
var _collision: CollisionShape3D
var _crouched := false
var _grip := Node3D.new()
var _hands: Array[Node3D] = []
var _tool: Node3D
var _guards: Array[Node3D] = []
var _palms: Array[MeshInstance3D] = []
var _grasp: Array[Mesh] = [null,null]
signal illumination_changed(level: float)

var active := true
var camera: Camera3D
var flashlight: SpotLight3D
var near_visibility: OmniLight3D
var held_box: MeshInstance3D
var _head: Node3D
var _beam_haze: MeshInstance3D
var _facility_lights_on := false
var _local_mist := false
var _ignore_mouse_until := 0
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")


func _ready() -> void:
	var body_shape := CapsuleShape3D.new()
	body_shape.radius = 0.29
	body_shape.height = STAND_HEIGHT
	_collision = CollisionShape3D.new()
	_collision.shape = body_shape
	_collision.position.y = STAND_HEIGHT/2
	add_child(_collision)
	avatar = WorkerScene.instantiate()
	add_child(avatar)
	avatar.set_render_layer(BODY_LAYER)

	_head = Node3D.new()
	_head.position.y = STAND_EYE_HEIGHT
	add_child(_head)

	camera = Camera3D.new()
	camera.fov = 65.0
	camera.near = 0.05
	_head.add_child(camera)
	camera.make_current()
	camera.set_cull_mask_value(BODY_LAYER, false)

	flashlight = _make_flashlight_beam()
	flashlight.position = Vector3(0.0, -0.045, -0.06)
	flashlight.hide()
	flashlight.shadow_caster_mask &= ~(1 << (BODY_LAYER-1))
	camera.add_child(flashlight)
	# Keep the near view model out of the high intensity exploration beam.
	_hand_fill.light_cull_mask = 1 << (HANDS_LAYER-1)
	_hand_fill.omni_range = 0.95
	_hand_fill.light_color = flashlight.light_color
	_hand_fill.light_energy = 0.46
	_hand_fill.light_specular = 0.1
	_hand_fill.hide()
	_hand_fill.position = flashlight.position
	_grip.add_child(_hand_fill)
	_create_beam_haze()
	var contour := MeshInstance3D.new()
	contour.name = "VisorContour"
	contour.mesh = _beam_haze.mesh
	contour.layers = _beam_haze.layers
	contour.position.z = -0.12
	contour.extra_cull_margin = 1.0
	contour.ignore_occlusion_culling = true
	contour.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var ink := ShaderMaterial.new()
	ink.shader = preload("res://visor_contour.gdshader")
	ink.render_priority = -20
	contour.material_override = ink
	camera.add_child(contour)

	# Very weak nearby fill keeps the floor and door shapes legible in a blackout.
	near_visibility = OmniLight3D.new()
	near_visibility.position = Vector3(0.0, 1.21, 0.0)
	near_visibility.omni_range = 2.72
	near_visibility.omni_attenuation = 1.34
	near_visibility.light_color = Color("#b5c3b8")
	near_visibility.light_energy = 0.40
	near_visibility.light_cull_mask &= ~preload("res://warehouse_palette.gd").DUST_MASK
	near_visibility.shadow_enabled = true
	near_visibility.shadow_bias = 0.065
	near_visibility.shadow_normal_bias = 1.05
	near_visibility.shadow_caster_mask &= ~(1 << (BODY_LAYER-1))
	add_child(near_visibility)

	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.29, 0.22, 0.24)
	held_box = MeshInstance3D.new()
	held_box.mesh = mesh
	held_box.position = Vector3(0, -0.34, -0.62)
	held_box.layers = 1 << (HANDS_LAYER-1)
	held_box.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	held_box.hide()
	camera.add_child(_grip)
	_grip.add_child(held_box)
	for side in ["L","R"]:
		var hand := Node3D.new()
		_grip.add_child(hand)
		_hands.append(hand)
		var guard := Node3D.new()
		hand.add_child(guard)
		_guards.append(guard)
		for module in ["Glove","ArmGuard"]:
			for child in avatar.rig.get_node(module+side).get_children():
				if child is MeshInstance3D or child.name == "HandheldFlashlight":
					var copy := child.duplicate() as Node3D
					if module == "ArmGuard":
						guard.add_child(copy)
						copy.position.y += 0.255
					else:
						hand.add_child(copy)
					if copy.name == "GlovePalm":
						_palms.append(copy)
					if copy.name == "HandheldFlashlight":
						_tool = copy
		for mesh_part: MeshInstance3D in hand.find_children("*","MeshInstance3D",true,false):
			mesh_part.layers = held_box.layers
			mesh_part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_refresh_hands()


func refresh_item(pickup := false) -> void:
	var item := inventory.current()
	_two_handed = item != null and item.two_handed()
	held_box.visible = item != null
	if item != null:
		held_box.material_override = item.visual.material_override
		held_box.mesh = item.visual.mesh
		var factor := minf(0.56,(0.29 if _two_handed else 0.155)/item.size[item.size.max_axis_index()])
		held_box.scale = item.visual.scale*factor
		var center := Vector3(0,-0.182,-0.62) if _two_handed else Vector3(-0.215,-0.158,-0.53)
		held_box.position = center+item.visual.position*factor
		for i in (2 if _two_handed else 1):
			_grasp[i] = Worker.Glove.new().build(i*2-1,item.size.z*factor*1000)
		avatar.set_cargo_mesh(held_box.mesh,held_box.material_override,item.visual.scale)
	avatar.set_carrying(item != null,_two_handed)
	if pickup:
		avatar.play_action("pickup")
	_refresh_hands()


func movement_speed(crouching: bool, running: bool, backward := false) -> float:
	var base := CROUCH_SPEED if crouching else (RUN_SPEED if running else SPEED)
	if backward:
		base = minf(base,Worker.BACK_SPEED)
	return base*(1.0-0.45*inventory.overload())


func jump_speed() -> float:
	return JUMP_SPEED*(1.0-0.4*inventory.overload())


func _refresh_hands() -> void:
	_hand_fill.visible = held_box.visible and flashlight.visible
	if held_box.visible:
		flashlight.light_cull_mask &= ~held_box.layers
	else:
		flashlight.light_cull_mask |= held_box.layers
	_tool.visible = flashlight.visible and not _two_handed
	_hands[0].visible = held_box.visible
	_hands[1].visible = _two_handed or _tool.visible
	if held_box.visible:
		var bounds := held_box.get_aabb()
		var center := held_box.position+bounds.get_center()*held_box.scale
		var half := bounds.size*held_box.scale*0.5
		for i in (2 if _two_handed else 1):
			var side := i*2-1
			var edge := center+Vector3(side*(half.x+0.027),-minf(half.y*0.34,0.035),half.z+0.043)
			_pose_wrist(i,edge,_grasp[i])
	if _tool.visible:
		_pose_wrist(1,Vector3(0.283,-0.224,-0.482),avatar.torch_glove)


func _pose_wrist(i: int, wrist: Vector3, mesh: Mesh) -> void:
	var side := i*2-1
	var hand := _hands[i]
	_palms[i].mesh = mesh
	hand.position = wrist
	# Thumb up, palm inward. Aim the sleeve back toward the elbow independently.
	hand.basis = Basis(Vector3.UP*side,Vector3.BACK,Vector3.RIGHT*side)
	var elbow := Vector3(side*0.46,-0.50,-0.15)
	var toward_elbow := (elbow-wrist).normalized()
	_guards[i].basis = hand.basis.inverse()*Basis(Quaternion(Vector3.UP,toward_elbow))


func _make_flashlight_beam() -> SpotLight3D:
	var light := SpotLight3D.new()
	light.spot_range = FLASHLIGHT_RANGE
	light.spot_attenuation = 1.0
	light.spot_angle = FLASHLIGHT_HALF_ANGLE
	light.spot_angle_attenuation = 5.0
	light.light_energy = FLASHLIGHT_ENERGY
	light.light_color = Color("#fff6e9")
	light.light_specular = 0.30
	light.shadow_enabled = true
	light.shadow_bias = 0.065
	light.shadow_normal_bias = 1.05
	light.shadow_blur = 1.45
	return light


func _create_beam_haze() -> void:
	var material := ShaderMaterial.new()
	material.shader = FLASHLIGHT_HAZE
	material.set_shader_parameter("beam_range", FLASHLIGHT_RANGE)
	material.set_shader_parameter("outer_cos", cos(deg_to_rad(FLASHLIGHT_HALF_ANGLE)))
	var quad := QuadMesh.new()
	quad.size = Vector2(2.0, 2.0)
	_beam_haze = MeshInstance3D.new()
	_beam_haze.mesh = quad
	_beam_haze.material_override = material
	_beam_haze.position.z = -0.12
	_beam_haze.extra_cull_margin = 1.0
	_beam_haze.layers = 1 << (FLASHLIGHT_HAZE_LAYER - 1)
	_beam_haze.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_beam_haze.ignore_occlusion_culling = true
	_beam_haze.hide()
	camera.add_child(_beam_haze)


func set_flashlight(enabled: bool) -> void:
	flashlight.visible = enabled
	avatar.set_tool_visible(enabled)
	_refresh_hands()
	if not enabled:
		flashlight.light_energy = FLASHLIGHT_ENERGY
	_refresh_local_lighting()


func set_facility_lights(enabled: bool) -> void:
	_facility_lights_on = enabled
	_refresh_local_lighting()


func set_local_mist(enabled: bool) -> void:
	if _local_mist == enabled:
		return
	_local_mist = enabled
	_refresh_local_lighting()


func _refresh_local_lighting() -> void:
	illumination_changed.emit(1.0 if _facility_lights_on else (0.65 if flashlight.visible else 0.0))
	near_visibility.visible = not _facility_lights_on and not flashlight.visible
	_beam_haze.visible = flashlight.visible and _local_mist


func _update_flashlight_exposure(delta: float) -> void:
	if not flashlight.visible:
		return
	var origin := flashlight.global_position
	var end := origin - flashlight.global_transform.basis.z * FLASHLIGHT_NEAR_LIMIT
	var query := PhysicsRayQueryParameters3D.create(origin, end, 1, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	var target := FLASHLIGHT_ENERGY
	if not hit.is_empty():
		var distance := origin.distance_to(hit["position"])
		target *= lerpf(0.42, 1.0, smoothstep(0.3, FLASHLIGHT_NEAR_LIMIT, distance))
	# Only very close surfaces reduce the output; blend to prevent visible jumps.
	flashlight.light_energy = lerpf(flashlight.light_energy, target, 1.0 - exp(-delta * 18.0))


func capture_mouse() -> void:
	_ignore_mouse_until = Time.get_ticks_msec() + 120
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _unhandled_input(event: InputEvent) -> void:
	if Time.get_ticks_msec() < _ignore_mouse_until:
		return
	if active and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and event is InputEventMouseMotion:
		avatar.rotation.y += event.screen_relative.x * MOUSE_SENSITIVITY
		rotate_y(-event.screen_relative.x * MOUSE_SENSITIVITY)
		_head.rotation.x = clampf(_head.rotation.x - event.screen_relative.y * MOUSE_SENSITIVITY, -1.45, 1.45)


func _set_crouch(enabled: bool) -> void:
	if enabled == _crouched:
		return
	var capsule := _collision.shape as CapsuleShape3D
	if not enabled:
		var query := PhysicsShapeQueryParameters3D.new()
		var standing := CapsuleShape3D.new()
		standing.height = STAND_HEIGHT
		standing.radius = capsule.radius
		query.shape = standing
		query.transform.origin = global_position + Vector3.UP*(STAND_HEIGHT/2+0.005)
		query.exclude = [get_rid()]
		if not get_world_3d().direct_space_state.intersect_shape(query,1).is_empty():
			return
	_crouched = enabled
	capsule.height = CROUCH_HEIGHT if enabled else STAND_HEIGHT
	_collision.position.y = capsule.height/2


var fallen := false
var _saved_light := false


func toggle_fall() -> void:
	if fallen:
		avatar.stop_ragdoll()
		fallen = false
		active = true
		camera.transform = Transform3D.IDENTITY
		camera.set_cull_mask_value(BODY_LAYER,false)
		set_flashlight(_saved_light)
		return
	fallen = true
	active = false
	_saved_light = flashlight.visible
	set_flashlight(false)
	camera.set_cull_mask_value(BODY_LAYER,true)
	# Keep the controller at the recovery point without trapping its own bones.
	avatar.start_ragdoll(velocity*3.0 - global_basis.z*16.0 + global_basis.x*4.0)
	avatar.ragdoll.physical_bones_add_collision_exception(get_rid())
	velocity = Vector3.ZERO
	_follow_fall()


func _follow_fall() -> void:
	var focus: Vector3 = avatar.ragdoll.get_node("PhysicsPelvis").global_position
	focus.y = maxf(focus.y,global_position.y+0.35)
	var offset := global_basis*Vector3(0.86,1.45,2.15)
	var query := PhysicsRayQueryParameters3D.create(focus,focus+offset,1,[get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	camera.global_position = focus+offset if hit.is_empty() else hit.position-offset.normalized()*0.13
	camera.look_at(focus)


func _physics_process(delta: float) -> void:
	if fallen:
		_follow_fall()
		return
	var direction := Vector3.ZERO
	if active and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var movement := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
		direction = transform.basis * Vector3(movement.x, 0.0, movement.y)
		_set_crouch(Input.is_action_pressed("crouch"))
		if is_on_floor() and not _crouched and Input.is_action_just_pressed("jump"):
			velocity.y = jump_speed()
	var retreat := direction.dot(transform.basis.z) > 0.01
	var sprinting := not retreat and not _crouched and not _two_handed and Input.is_action_pressed("sprint")
	var speed := movement_speed(_crouched,sprinting,retreat)
	# Preserve takeoff momentum. Releasing input in flight only adds light drag.
	var horizontal := Vector2(velocity.x,velocity.z)
	var rate := 34.0 if direction.is_zero_approx() else 28.0
	if not is_on_floor():
		rate = 0.8 if direction.is_zero_approx() else 7.0
	horizontal = horizontal.move_toward(Vector2(direction.x,direction.z)*speed,rate*delta)
	if not active or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		horizontal = Vector2.ZERO
	velocity.x = horizontal.x
	velocity.z = horizontal.y
	_head.position.y = move_toward(_head.position.y,1.24 if _crouched else STAND_EYE_HEIGHT,delta*2.8)
	if not is_on_floor():
		velocity.y -= _gravity * delta
	move_and_slide()
	for index in get_slide_collision_count():
		var collision := get_slide_collision(index)
		var body := collision.get_collider() as RigidBody3D
		if body is Pickup and direction.dot(-collision.get_normal()) > 0.1:
			# Nudge loose supplies along the floor without launching light items.
			var away := -collision.get_normal().slide(Vector3.UP).normalized()
			if body.linear_velocity.dot(away)<1.6:
				body.apply_central_impulse(away*minf(body.mass*7.0,26.0)*delta)
		if body != null and body.get_meta("asset_kind", "") == "pushable" and direction.dot(-collision.get_normal()) > 0.1:
			body.apply_central_impulse(-collision.get_normal().slide(Vector3.UP).normalized() * 230.0 * delta)
	# Let the gaze lead the torso on turns, preserving the camera's absolute yaw.
	avatar.rotation.y = clampf(lerp_angle(avatar.rotation.y,0,1.0-exp(-delta*9)), -0.74, 0.74)
	avatar.set_look(_head.rotation.x,-avatar.rotation.y)
	var planar_speed := Vector2(velocity.x,velocity.z).length()
	var backward := velocity.dot(global_basis.z) > planar_speed*0.5
	avatar.set_motion(planar_speed,sprinting,_crouched,is_on_floor(),velocity.y,backward)
	if avatar.animator.current_animation == &"jump" or avatar.animator.current_animation == &"jump_right":
		avatar.animator.speed_scale = 3.6/jump_speed()
	# Move hands and held items together. Keep camera and beam aim steady.
	var sway := Vector3.ZERO
	var phase := avatar.animator.current_animation_position
	match avatar.animator.current_animation:
		&"run":
			var angle := TAU*phase/avatar.animator.current_animation_length
			sway = Vector3(0.015*sin(angle),-0.015+0.011*cos(2.0*angle),0.013*cos(angle))
		&"jump", &"jump_right":
			sway.y = -0.008*velocity.y
		&"land":
			sway.y = -0.035*sin(PI*phase/avatar.animator.current_animation_length)
	_grip.position = _grip.position.lerp(sway,1.0-exp(-delta*24.0))
	_update_flashlight_exposure(delta)
