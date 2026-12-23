extends Node3D

const WALK_SPEED := 2.0
const BACK_SPEED := 1.4
const CROUCH_SPEED := 1.0
const Palette = preload("res://warehouse_palette.gd")
const MODULES := ["Hood","RespiratorMask","VisorModule","FilterL","FilterR","HelmetLight","CommunicationsSocket",
	"UpperSuit","UpperSleeveL","UpperSleeveR","ArmGuardL","ArmGuardR","GloveL","GloveR","WaistBelt","LowerSuit",
	"TrouserThighL","TrouserThighR","TrouserShinL","TrouserShinR","BootL","BootR","RespirationPack","EnergyBattery"]

@onready var rig: Skeleton3D = $Rig
@onready var animator: AnimationPlayer = $Animator
@onready var ragdoll: PhysicalBoneSimulator3D = $Rig/Ragdoll
@onready var _case: Node3D = $CarryCase
@onready var _torch: Node3D = $Rig/GloveR/HandheldFlashlight

var _beam_aim := Basis.IDENTITY
var _look := Vector2.ZERO
var _applied_look := Vector2.ZERO
var _airborne := false
var _motion := &"idle"
var _action_until := 0
var _carrying := false
var _single_hand := false
var _hose: MeshInstance3D
var _hose_points := PackedVector3Array()
var _render_layer := 1
var _shadows: Array[MeshInstance3D] = []
var _torch_requested := false
const Glove = preload("res://art/characters/glove.gd")
@onready var _rest_glove: Mesh = $Rig/GloveR/GlovePalm.mesh
@onready var torch_glove := Glove.new().build(1,0,true)


func _ready() -> void:
	animator.play("idle")
	# Pose adjustments must run after animation sampling.
	process_priority = animator.process_priority + 1
	var contact := QuadMesh.new()
	contact.size = Vector2(0.40,0.49)
	var material := Palette.decal("wear_atlas",Color(1,1,1,0.86))
	material.uv1_scale = Vector3(248.0/1024,248.0/512,1)
	material.uv1_offset = Vector3(4.0/1024,4.0/512,0)
	for side in ["L","R"]:
		var shadow := MeshInstance3D.new()
		shadow.name = "BootContact"+side
		shadow.mesh = contact
		shadow.material_override = material
		shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(shadow)
		_shadows.append(shadow)
	_hose = MeshInstance3D.new()
	_hose.name = "FlexibleBreathingHose"
	_hose.material_override = Palette.textured("rubber_worn", Color("#53534e"), 1.2, 0.68, 0.0, 0.13)
	_hose.material_override.uv1_world_triplanar = false
	_hose.layers = _render_layer
	add_child(_hose)


func set_render_layer(layer: int) -> void:
	_render_layer = 1 << (layer - 1)
	for item: MeshInstance3D in find_children("*", "MeshInstance3D", true, false):
		item.layers = _render_layer


func set_look(pitch: float, yaw := 0.0) -> void:
	_beam_aim = Basis.from_euler(Vector3(pitch,yaw,0))
	_look = Vector2(clampf(pitch, -0.87, 0.80), clampf(yaw, -1.05, 1.05))


func set_motion(speed: float, sprinting: bool, crouched: bool, grounded: bool, vertical_speed := 0.0, backward := false) -> void:
	if ragdoll.is_simulating_physics():
		return
	if not grounded:
		_airborne = _airborne or vertical_speed > 0.1 or vertical_speed < -1.8
		if _motion not in [&"jump",&"jump_right"]:
			var right_leads := _motion == &"run" and animator.current_animation_position >= 0.12 and animator.current_animation_position < 0.37
			_motion = &"jump_right" if right_leads else &"jump"
	elif _airborne:
		_airborne = false
		_motion = &"land"
	elif _motion == &"land" and animator.current_animation == &"land" and animator.is_playing() and (speed <= 0.12 or animator.current_animation_position < 0.065):
		return
	elif backward and speed > 0.12:
		_motion = &"crouch_back" if crouched else &"backstep"
	elif crouched:
		_motion = &"crouch_walk" if speed > 0.12 else &"crouch"
	elif _carrying:
		_motion = &"carry_walk" if speed > 0.12 else &"carry"
	elif speed > 0.12:
		_motion = &"run" if sprinting or speed > WALK_SPEED+0.1 else &"walk"
	else:
		_motion = &"idle"
	if Time.get_ticks_msec() >= _action_until and animator.current_animation != _motion and not (_motion in [&"jump",&"jump_right"] and animator.assigned_animation == _motion):
		var blend := 0.035 if _motion == &"land" else 0.12
		animator.play(_motion,blend)
		if _motion in [&"jump",&"jump_right"] and vertical_speed < -0.1:
			animator.seek(0.52,true)
	if animator.current_animation == &"run":
		# The source clip was authored at 5.2 m/s. Match travel after weight penalties.
		animator.speed_scale = clampf(speed/5.2,0.28,1.0)
	elif animator.current_animation in [&"backstep",&"crouch_back"]:
		var reference := CROUCH_SPEED if animator.current_animation == &"crouch_back" else BACK_SPEED
		animator.speed_scale = clampf(speed/reference,0.1,1.0)
	elif animator.current_animation in [&"walk",&"carry_walk",&"crouch_walk"]:
		# Crouch clip was authored at 1.6 m/s. Scale playback to actual travel.
		var nominal := 1.6 if animator.current_animation == &"crouch_walk" else WALK_SPEED
		animator.speed_scale = clampf(speed/nominal,0.32,1.0)
	else:
		animator.speed_scale = 1.0


func play_action(action: StringName) -> void:
	if not animator.has_animation(action) or ragdoll.is_simulating_physics():
		return
	_action_until = Time.get_ticks_msec() + roundi(animator.get_animation(action).length * 1000.0)
	animator.speed_scale = 1.0
	animator.play(action, 0.08)


func set_tool_visible(enabled: bool) -> void:
	_torch_requested = enabled
	_torch.visible = enabled and not _carrying
	$Rig/GloveR/GlovePalm.mesh = torch_glove if _torch.visible else _rest_glove


func set_carrying(enabled: bool, both := true) -> void:
	_carrying = enabled and both
	_single_hand = enabled and not both
	_case.visible = enabled
	set_tool_visible(_torch_requested)
	set_motion(0, false, false, true)


func set_cargo_mesh(mesh: Mesh, material: Material, scale: Vector3) -> void:
	var cargo := _case.get_node("CargoMesh") as MeshInstance3D
	cargo.mesh = mesh
	cargo.material_override = material
	cargo.scale = scale * 0.82
	cargo.position = -mesh.get_aabb().get_center()*cargo.scale


func install_equipment(module: String, equipment: PackedScene) -> bool:
	if module not in MODULES:
		return false
	var socket := rig.get_node_or_null(module)
	if socket == null or equipment == null:
		return false
	var replacement := equipment.instantiate() as Node3D
	if replacement == null:
		return false
	var previous := socket.get_node_or_null("Replacement")
	if previous != null:
		socket.remove_child(previous)
		previous.queue_free()
	for child in socket.get_children():
		if child is Node3D and not child is Marker3D and child != _torch:
			child.hide()
	if replacement is MeshInstance3D:
		replacement.layers = _render_layer
	replacement.name = "Replacement"
	socket.add_child(replacement)
	for geometry: MeshInstance3D in replacement.find_children("*","MeshInstance3D",true,false):
		geometry.layers = _render_layer
	return true


func start_ragdoll(impulse := Vector3.ZERO) -> void:
	if ragdoll.is_simulating_physics():
		return
	animator.pause()
	_torch.hide()
	_case.hide()
	ragdoll.active = true
	for bone: PhysicalBone3D in ragdoll.get_children():
		bone.collision_layer = 2
		bone.linear_velocity = Vector3.ZERO
		bone.angular_velocity = Vector3.ZERO
	ragdoll.physical_bones_start_simulation()
	var chest := ragdoll.get_node_or_null("PhysicsChest") as PhysicalBone3D
	if chest != null and not impulse.is_zero_approx():
		chest.apply_central_impulse(impulse)


func stop_ragdoll() -> void:
	ragdoll.physical_bones_stop_simulation()
	ragdoll.active = false
	for bone: PhysicalBone3D in ragdoll.get_children():
		bone.collision_layer = 0
	rig.reset_bone_poses()
	_case.visible = _carrying
	set_tool_visible(_torch_requested)
	_action_until = 0
	_airborne = false
	_motion = &"carry" if _carrying else &"idle"
	animator.play(_motion)
	animator.seek(0.0,true)


func _process(delta: float) -> void:
	if not ragdoll.is_simulating_physics():
		_applied_look = _applied_look.lerp(_look, 1.0-exp(-delta*18.0))
		var chest := rig.get_bone_global_pose(rig.find_bone("Chest")).basis
		var aim := Basis.from_euler(Vector3(_applied_look.x,_applied_look.y,0))
		rig.set_bone_pose_rotation(rig.find_bone("Head"),(chest.inverse()*aim).get_rotation_quaternion())
		if _carrying:
			# Set the wrist span from the carried model, including the thickness of each palm.
			var box := _case.get_node("CargoMesh") as MeshInstance3D
			var reach := box.get_aabb().size.x*box.scale.x*0.5+0.027
			var spread := asin(clampf((reach-0.214)/0.255,-0.75,0.75))
			for side in ["L","R"]:
				var sign_x := 1.0 if side=="R" else -1.0
				var upper_id := rig.find_bone("Arm"+side)
				var upper := Basis(Vector3.RIGHT,0.64)
				var forearm := Basis(Vector3.RIGHT,PI/2)*Basis(Vector3.BACK,spread*sign_x)
				rig.set_bone_pose_rotation(upper_id,upper.get_rotation_quaternion())
				rig.set_bone_pose_rotation(rig.find_bone("Forearm"+side),(upper.inverse()*forearm).get_rotation_quaternion())
				var palm := Basis(Vector3.UP*sign_x,Vector3.BACK,Vector3.RIGHT*sign_x)
				rig.set_bone_pose_rotation(rig.find_bone("Hand"+side),(forearm.inverse()*palm).get_rotation_quaternion())
		if _single_hand:
			rig.set_bone_pose_rotation(rig.find_bone("ArmL"),Quaternion.from_euler(Vector3(0.30,0,-0.12)))
			rig.set_bone_pose_rotation(rig.find_bone("ForearmL"),Quaternion(Vector3.RIGHT,1.05))
			rig.set_bone_pose_rotation(rig.find_bone("HandL"),Quaternion(Vector3.UP,-1.35))
		if _torch.visible:
			var upper := Basis.from_euler(Vector3(0.33+_applied_look.x*0.55,_applied_look.y*0.55,0.11))
			rig.set_bone_pose_rotation(rig.find_bone("ArmR"),(chest.inverse()*upper).get_rotation_quaternion())
			rig.set_bone_pose_rotation(rig.find_bone("ForearmR"),(upper.inverse()*_beam_aim*Basis(Vector3.RIGHT,PI/2)).get_rotation_quaternion())
			rig.set_bone_pose_rotation(rig.find_bone("HandR"),Quaternion(Vector3.UP,PI/2))
		if _motion == &"land" and not animator.is_playing():
			_motion = &"carry" if _carrying else &"idle"
		if Time.get_ticks_msec() >= _action_until and animator.current_animation != _motion and not (_motion in [&"jump",&"jump_right"] and animator.assigned_animation == _motion):
			animator.play(_motion,0.13)
	_update_footing()
	_update_hose()
	if _case.visible:
		var cargo := _case.get_node("CargoMesh") as MeshInstance3D
		var half := cargo.get_aabb().size*cargo.scale*0.5
		var left := rig.get_bone_global_pose(rig.find_bone("HandL"))
		var right := rig.get_bone_global_pose(rig.find_bone("HandR"))
		if _single_hand:
			_case.basis = left.basis*Basis(Vector3.DOWN,Vector3.BACK,Vector3.LEFT).inverse()
			_case.position = left.origin+_case.basis*Vector3(half.x+0.027,0.02,-half.z-0.043)
		else:
			_case.basis = rig.get_bone_global_pose(rig.find_bone("Chest")).basis
			_case.position = (left.origin+right.origin)*0.5+_case.basis*Vector3(0,0.024,-half.z-0.043)


# The warehouse floors share a plane. Correct the lowest sole during animation
# blends as well as at the authored keyframes, without moving the collider.
func _update_footing() -> void:
	var grounded := _motion not in [&"jump",&"jump_right"] and not ragdoll.is_simulating_physics()
	var lowest := INF
	for i in 2:
		var stamp := _shadows[i]
		stamp.visible = grounded
		if not grounded:
			continue
		var pose := rig.get_bone_global_pose(rig.find_bone("FootL" if i==0 else "FootR"))
		var sole := pose * Vector3(0,-0.145,-0.043)
		var height := sole.y - absf(pose.basis.z.y)*0.138 - absf(pose.basis.x.y)*0.073
		lowest = minf(lowest,height)
		stamp.position = Vector3(sole.x,0.033,sole.z)
		stamp.rotation = Vector3(-PI/2,pose.basis.get_euler().y,0)
		stamp.transparency = smoothstep(0.02,0.14,height)
	if grounded:
		var pelvis := rig.find_bone("Pelvis")
		rig.set_bone_pose_position(pelvis,rig.get_bone_pose_position(pelvis)+Vector3.UP*(-minf(lowest,0.0) if animator.current_animation == &"run" else -lowest))


func _update_hose() -> void:
	var p0 := to_local($Rig/RespiratorMask/HoseMaskPort.global_position)
	var p3 := to_local($Rig/RespirationPack/HosePackPort.global_position)
	if _hose_points.size() == 2 and _hose_points[0].distance_squared_to(p0) < 0.00004 and _hose_points[1].distance_squared_to(p3) < 0.00004:
		return
	_hose_points = PackedVector3Array([p0,p3])
	var p1 := p0 + Vector3(0.182,-0.142,-0.072)
	var p2 := p3 + Vector3(0.160,0.344,0.045)
	const STEPS := 14
	const SIDES := 10
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var axis := Vector3.UP
	for i in range(STEPS+1):
		var t := float(i)/STEPS
		var center := p0.bezier_interpolate(p1,p2,p3,t)
		var tangent := p0.bezier_derivative(p1,p2,p3,t).normalized()
		# Transport the frame along the bend so it cannot flip at vertical tangents.
		axis = axis.slide(tangent).normalized()
		if axis.is_zero_approx():
			axis = tangent.cross(Vector3.RIGHT).normalized()
		var across := tangent.cross(axis)
		var radius := 0.014 + (0.002 if i%2==0 else 0.0)
		for side in SIDES:
			var angle := TAU*side/SIDES
			var radial := axis*cos(angle)+across*sin(angle)
			surface.set_normal(radial)
			surface.add_vertex(center+radial*radius)
			if i>0:
				var a := (i-1)*SIDES+side
				var b := (i-1)*SIDES+(side+1)%SIDES
				for index in [a,a+SIDES,b+SIDES,a,b+SIDES,b]:
					surface.add_index(index)
	_hose.mesh = surface.commit()
