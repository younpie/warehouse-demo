extends SceneTree
## Transfer existing Godot equipment in its bind pose to Blender for inspection.
const Worker = preload("res://art/characters/bio_recovery_worker.tscn")


func _initialize() -> void:
	_export.call_deferred()


func _export() -> void:
	var actor = Worker.instantiate()
	root.add_child(actor)
	actor.animator.stop()
	actor.set_process(false)
	actor.rig.reset_bone_poses()
	await process_frame
	await process_frame
	actor._update_hose()
	var fittings := Node3D.new()
	fittings.name = "Equipment"
	for item: MeshInstance3D in actor.find_children("*","MeshInstance3D",true,false):
		if not item.is_visible_in_tree() or item.name.begins_with("BootContact"):
			continue
		if item.name in ["PaddedJacket","StormCape","SealedCollar","HoodCloth","ToolBelt","HipTrousers",
			"Sleeve","SleeveFold","BaggyThigh","BaggyShin","RubberSole","BootBody","BootShaft","VisorRim","DarkGreenGlass"]:
			continue
		var copy := MeshInstance3D.new()
		copy.name = item.name
		copy.transform = item.global_transform
		copy.mesh = item.mesh
		copy.material_override = item.material_override
		fittings.add_child(copy,true)
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err := doc.append_from_scene(fittings,state)
	if err == OK:
		err = doc.write_to_filesystem(state,ProjectSettings.globalize_path("res://.godot/fittings.glb"))
	print("Exported ", fittings.get_child_count(), " fittings: ",error_string(err))
	fittings.free()
	actor.free()
	quit(err)
