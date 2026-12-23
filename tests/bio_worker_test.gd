extends SceneTree

const Scene = preload("res://art/characters/bio_recovery_worker.tscn")
const Worker = preload("res://art/characters/bio_worker.gd")
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)


func _check_surface(part: MeshInstance3D) -> void:
	var arrays := part.mesh.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var continuous := 0
	var invalid := 0
	for i in range(0,indices.size(),3):
		var a := indices[i]
		var b := indices[i+1]
		var c := indices[i+2]
		var face := (points[c]-points[a]).cross(points[b]-points[a]).normalized()
		for vertex in [a,b,c]:
			var n := normals[vertex]
			if not n.is_finite() or absf(n.length()-1)>0.002 or n.dot(face)<=0:
				invalid += 1
		if normals[a].dot(normals[b])<0.9999 or normals[a].dot(normals[c])<0.9999:
			continuous += 1
	_check(invalid==0, "%s: %d invalid normals" % [part.name,invalid])
	_check(continuous>indices.size()/7, "%s: interpolated normals" % part.name)
	if part.name in ["HoodCloth","PaddedJacket","Sleeve","BaggyThigh","BaggyShin"]:
		_check(arrays[Mesh.ARRAY_COLOR] != null,part.name+" missing fold shading")
	if part.name=="HoodCloth":
		var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var matches := 0
		for i in points.size():
			for j in range(i):
				if points[i].is_equal_approx(points[j]) and absf(uv[i].x-uv[j].x)>59.0/256.0 and normals[i].dot(normals[j])>0.999:
					matches += 1
		_check(matches>=7,"hood normals match across UV seam")


func _run() -> void:
	var model := Scene.instantiate() as Worker
	root.add_child(model)
	await process_frame
	await process_frame
	# Measure imported parts in bind pose, independent of breathing and camera aim.
	var hood := model.rig.get_node("Hood/HoodCloth") as MeshInstance3D
	var lens := model.rig.get_node("VisorModule/DarkGreenGlass") as MeshInstance3D
	var head_y := model.rig.get_bone_global_rest(model.rig.find_bone("Head")).origin.y
	var height := head_y+hood.get_aabb().end.y
	var eye_y := preload("res://player.gd").STAND_EYE_HEIGHT-head_y
	_check(absf(height-model.get_meta("height_m"))<0.003 and height<2.32,"hood and door clearance")
	_check(lens.get_aabb().position.y<eye_y and lens.get_aabb().end.y>eye_y,"camera within face shield")
	var faces := 0
	for part: MeshInstance3D in model.find_children("*","MeshInstance3D",true,false):
		faces += part.mesh.get_faces().size()/3
	_check(faces <= 12000, "triangle budget")
	for name in ["HoodCloth","DarkGreenGlass","BootShaft","StormCape","SealedCollar","PaddedJacket","Sleeve","GlovePalm","BaggyThigh","BaggyShin","FlexibleBreathingHose"]:
		_check_surface(model.find_child(name,true,false))
	var worst := 0.0
	for clip in ["idle","walk","backstep","crouch_back","run","crouch","crouch_walk","carry","carry_walk","pickup","land"]:
		model.animator.play(clip)
		model._motion = clip
		var duration := model.animator.get_animation(clip).length
		for step in 16:
			model.animator.seek(step*duration/16.0,true)
			model._update_footing()
			var low := INF
			for side in ["L","R"]:
				var pose := model.rig.get_bone_global_pose(model.rig.find_bone("Foot"+side))
				var shoe := model.rig.get_node("Boot"+side+"/RubberSole") as MeshInstance3D
				for point in shoe.mesh.get_faces():
					low = minf(low,(pose*point).y)
			if clip == "run" and step%8 >= 5:
				_check(low >= -0.012,"running foot penetrates floor")
			else:
				worst = maxf(worst,absf(low))
	_check(worst < 0.012,"sole height error")
	# At each contact, the supporting boot travels back as fast as the player advances.
	var slip := 0.0
	for clip in ["walk","carry_walk"]:
		model.animator.play(clip,0.0)
		model.animator.advance(0)
		for side in ["L","R"]:
			var foot := model.rig.find_bone("Foot"+side)
			for f in 22:
				var frame := (f+(18 if side=="R" else 0))%36
				model.animator.seek(frame/48.0,true)
				var heel_or_toe := 0.095 if f<4 else -0.181
				var contact := model.rig.get_bone_global_pose(foot)*Vector3(0,-0.145,heel_or_toe)
				slip = maxf(slip,absf(contact.z+0.35-heel_or_toe-Worker.WALK_SPEED*f/48.0))
	print("WALK_CONTACT_ERROR_M ",slip)
	_check(slip<0.012,"walking support foot slides")
	var reverse_slip := 0.0
	for low in [false,true]:
		var speed := Worker.CROUCH_SPEED if low else Worker.BACK_SPEED
		model.set_motion(speed,false,low,true,0.0,true)
		_check(model.animator.current_animation==("crouch_back" if low else "backstep"),"reverse state")
		model.animator.advance(0.2)
		for side in ["L","R"]:
			var foot := model.rig.find_bone("Foot"+side)
			for f in 25:
				var frame := (f+(20 if side=="R" else 0))%40
				model.animator.seek(frame/48.0,true)
				var pivot := -0.181 if f<=18 else 0.095
				var point := model.rig.get_bone_global_pose(foot)*Vector3(0,-0.145,pivot)
				reverse_slip = maxf(reverse_slip,absf(point.z-pivot+(f-12)*speed/48.0))
	print("BACK_CONTACT_ERROR_M ",reverse_slip)
	_check(reverse_slip<0.012,"backward support foot slides")
	model.set_motion(5.2,true,false,true)
	model.animator.advance(0.15) # Finish the transition from the previous test clip.
	model.animator.seek(0.0,true)
	var left_leg := model.rig.get_bone_pose_rotation(model.rig.find_bone("ThighL"))
	var left_arm := model.rig.get_bone_pose_rotation(model.rig.find_bone("ArmL"))
	_check(left_leg.x > 0.2 and left_arm.x < -0.2,"opposed swing at heel strike")
	model.animator.seek(10.0/48.0,true)
	for side in ["L","R"]:
		var foot := model.rig.find_bone("Foot"+side)
		var boot := model.rig.get_node("Boot"+side+"/RubberSole") as MeshInstance3D
		var pose := model.rig.get_bone_global_pose(foot)
		var gap := INF
		for point in boot.mesh.get_faces():
			gap = minf(gap,(pose*point).y)
		_check(gap>0.04,"sprint suspension "+side)
	var planted := model.rig.find_bone("FootL")
	for f in 8:
		model.animator.seek(f/48.0,true)
		var toe := model.rig.get_bone_global_pose(planted)*Vector3(0,-0.145,-0.181)
		_check(absf(toe.z-5.2*f/48.0+0.496)<0.012,"toe slip at frame "+str(f))
	model.set_motion(5.2,true,false,false,3.6)
	_check(model.animator.current_animation in [&"jump",&"jump_right"],"jump takeoff")
	model.animator.seek(0.60,true)
	model.set_motion(5.2,true,false,false,-2.2)
	_check(model.animator.current_animation_position>0.59,"descent must not rewind the clip")
	model.animator.seek(0.70,true)
	model.set_motion(5.2,true,false,true)
	_check(model.animator.current_animation == &"land","contact triggers landing")
	model.animator.seek(0.08,true)
	model.set_motion(5.2,true,false,true)
	_check(model.animator.current_animation == &"run","sprint resumes after impact")
	model.set_motion(0,false,false,true)
	model.set_tool_visible(true)
	for angles in [Vector2(-1.3,0.5),Vector2(0.55,-0.64),Vector2(1.3,0),Vector2.ZERO]:
		model.set_look(angles.x,angles.y)
		await process_frame
		await process_frame
		var direction := Basis.from_euler(Vector3(angles.x,angles.y,0))*Vector3.FORWARD
		_check((-model._torch.global_basis.y).dot(direction)>0.999,"flashlight axis")
	model.set_carrying(true)
	_check(not model._torch.visible and model._case.visible,"carry hides torch")
	model.set_carrying(false)
	_check(model._torch.visible and not model._case.visible,"restore torch")
	for bone: PhysicalBone3D in model.ragdoll.get_children():
		_check(bone.get_bone_id()>=0,"ragdoll bone mapping")
	model.start_ragdoll()
	var pelvis := model.ragdoll.get_node("PhysicsPelvis") as PhysicalBone3D
	var initial_height := pelvis.global_position.y
	for i in 12:
		await physics_frame
	_check(model.ragdoll.is_simulating_physics() and pelvis.global_position.y < initial_height-0.08,"ragdoll gravity")
	_check(model.rig.get_node("WaistBelt").position.y < initial_height-0.06,"belt follows falling pelvis")
	model.stop_ragdoll()
	_check(not model.ragdoll.is_simulating_physics(),"ragdoll reset")
	print("BIO_TEST faces=",faces," max_sole_error_m=",worst," failures=",failures)
	quit(1 if failures else 0)
