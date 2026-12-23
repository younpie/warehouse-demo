extends RefCounted

## Local bone rotations in degrees; the head stays independent of these clips.
static func build(rig: Skeleton3D) -> AnimationLibrary:
	var library := AnimationLibrary.new()
	_add(library, rig, "idle", 2.6, true, [
		_frame(0, -0.006, _rest(-1.0)),
		_frame(1.3, -0.006, _rest(1.0)),
		_frame(2.6, -0.006, _rest(-1.0))])
	# Blender samples are only read when rebuilding the packed character.
	var clips: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://art/characters/source/motion.json"))
	for title in ["walk","backstep","crouch_back","run","jump","land"]:
		var samples: Array = clips[title]
		_add(library,rig,title,samples.back().time,title in ["walk","backstep","crouch_back","run"],samples)
	# Reflect the takeoff pose across the sagittal plane for the other lead leg.
	var mirrored: Array = clips.jump.duplicate(true)
	for frame: Dictionary in mirrored:
		var source: Dictionary = frame.pose.duplicate()
		for joint: String in source:
			var opposite := joint
			if joint.ends_with("L") or joint.ends_with("R"):
				opposite = joint.left(-1)+("R" if joint.ends_with("L") else "L")
			var q: Array = source[opposite]
			frame.pose[joint] = [q[0],-q[1],-q[2],q[3]]
	_add(library,rig,"jump_right",mirrored.back().time,false,mirrored)
	_add(library, rig, "crouch", 1.4, true, [_frame(0, -0.344, _crouch_pose()), _frame(1.4, -0.344, _crouch_pose())])
	_add(library, rig, "crouch_walk", 1.0, true, _crouch_gait())
	_add(library, rig, "pickup", 0.63, false, [
		_frame(0, 0, {}), _frame(0.30, -0.23, {"Chest": Vector3(-17, 0, 0), "ThighL": Vector3(44, 0, 0), "ThighR": Vector3(44, 0, 0), "ShinL": Vector3(-90, 0, 0), "ShinR": Vector3(-90, 0, 0), "FootL":Vector3(46,0,0), "FootR":Vector3(46,0,0), "ArmL": Vector3(58, 0, -5), "ArmR": Vector3(58, 0, 5), "ForearmL": Vector3(16, 0, 0), "ForearmR": Vector3(16, 0, 0)}),
		_frame(0.63, 0, _carry_pose())])
	_add(library, rig, "carry", 1.5, true, [_frame(0, 0, _carry_pose()), _frame(0.75, 0.0, _carry_pose()), _frame(1.5, 0, _carry_pose())])
	# Keep the planted feet and reduce torso twist under load.
	var loaded: Array = clips.walk.duplicate(true)
	for frame: Dictionary in loaded:
		frame.pose.Chest = Vector3(-5,0,0)
	_add(library,rig,"carry_walk",loaded.back().time,true,loaded)
	_add(library, rig, "throw", 0.60, false, [
		_frame(0, 0, _carry_pose()), _frame(0.15, -0.045, {"Chest": Vector3(8, 0, 0), "ArmR": Vector3(-45, 0, 18), "ForearmR": Vector3(65, 0, 0)}),
		_frame(0.32, 0, {"Chest": Vector3(-10, 0, 0), "ArmR": Vector3(100, 0, 8), "ForearmR": Vector3(8, 0, 0)}), _frame(0.6, 0, {})])
	_add(library, rig, "hurt", 0.45, false, [
		_frame(0, 0, {}), _frame(0.13, -0.025, {"Chest": Vector3(12, 0, 9), "ArmL": Vector3(20, 0, -20), "ArmR": Vector3(20, 0, 20)}), _frame(0.45, 0, {})])
	return library


static func _rest(weight: float) -> Dictionary:
	var pose := {"Chest":Vector3(-5.0+weight,3.0+1.4*weight,-1.5+weight*0.85)}
	for sign_x in [-1,1]:
		var side := "R" if sign_x>0 else "L"
		pose["Thigh"+side] = Vector3(6+sign_x*2,0,sign_x*4)
		pose["Shin"+side] = Vector3(-12,0,0)
		pose["Foot"+side] = Vector3(6-sign_x*2,-sign_x*9,-sign_x*4)
		pose["Arm"+side] = Vector3(-8+sign_x*(4+weight*2),0,sign_x*8)
		pose["Forearm"+side] = Vector3(23+sign_x*5,0,-sign_x*7)
		pose["Hand"+side] = Vector3(0,sign_x*54,0)
	return pose


static func _frame(time: float, hip: float, pose: Dictionary) -> Dictionary:
	return {"time": time, "hip": hip, "pose": pose}


static func _crouch_pose() -> Dictionary:
	return {"Chest": Vector3(-15, 0, 0), "ThighL": Vector3(58, 0, 0), "ThighR": Vector3(58, 0, 0), "ShinL": Vector3(-113, 0, 0), "ShinR": Vector3(-113, 0, 0), "FootL": Vector3(55, 0, 0), "FootR": Vector3(55, 0, 0), "ArmL": Vector3(12, 0, -9), "ArmR": Vector3(12, 0, 9)}


static func _crouch_gait() -> Array:
	var frames: Array = []
	for index in 5:
		var phase := sin(TAU * float(index) / 4.0)
		var pose := _crouch_pose()
		pose.ThighL.x += phase * 10.0
		pose.ThighR.x -= phase * 10.0
		pose.FootL.x -= phase * 5.0
		pose.FootR.x += phase * 5.0
		frames.append(_frame(float(index) * 0.25, -0.344, pose))
	return frames


static func _carry_pose() -> Dictionary:
	var pose := _rest(0.0)
	pose.merge({"ArmL": Vector3(45, 0, 7), "ArmR": Vector3(45, 0, -7), "ForearmL": Vector3(45, 0, 0), "ForearmR": Vector3(45, 0, 0), "HandL": Vector3(-8, -76, 0), "HandR": Vector3(-8, 76, 0)},true)
	return pose


static func _add(library: AnimationLibrary, rig: Skeleton3D, title: String, duration: float, looping: bool, frames: Array) -> void:
	var animation := Animation.new()
	animation.length = duration
	animation.loop_mode = Animation.LOOP_LINEAR if looping else Animation.LOOP_NONE
	for bone in rig.get_bone_count():
		var name := rig.get_bone_name(bone)
		if name == "Head":
			continue
		var track := animation.add_track(Animation.TYPE_ROTATION_3D)
		animation.track_set_path(track, NodePath("Rig:" + name))
		for frame: Dictionary in frames:
			var rest := Vector3.ZERO
			if name == "ArmL": rest = Vector3(0, 0, -8)
			if name == "ArmR": rest = Vector3(0, 0, 8)
			if name in ["ForearmL", "ForearmR"]: rest = Vector3(8, 0, 0)
			var rotation = frame.pose.get(name, rest)
			var q: Quaternion
			if rotation is Array:
				q = Quaternion(rotation[0],rotation[1],rotation[2],rotation[3]).normalized()
			else:
				q = Quaternion.from_euler(rotation * PI / 180.0)
			animation.rotation_track_insert_key(track,frame.time,q)
	var position_track := animation.add_track(Animation.TYPE_POSITION_3D)
	animation.track_set_path(position_track, NodePath("Rig:Pelvis"))
	var rest_position := rig.get_bone_rest(rig.find_bone("Pelvis")).origin
	for frame: Dictionary in frames:
		animation.position_track_insert_key(position_track, frame.time, rest_position + Vector3(frame.get("shift",0.0),float(frame.hip),0))
	library.add_animation(title, animation)
