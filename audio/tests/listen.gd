extends SceneTree
const Director = preload("res://audio/audio_director.gd")
func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var d := Director.new()
	root.add_child(d)
	d.configure(58)
	var rec := AudioEffectRecord.new()
	AudioServer.add_bus_effect(0,rec)
	rec.set_recording_active(true)
	d.play_event("blackout_ambience")
	for f in ["rubber","concrete","grate","wet","water","wood","painted_metal"]:
		print(f)
		for i in 2:
			d.play_event("footstep",f,"small_room")
			await create_timer(0.46).timeout
	for room in ["small_room","corridor","hall","damp_chamber","depot"]:
		print(room)
		d.play_event("probe_ping","",room,-1,Vector3.ZERO,["strong"])
		await create_timer(2.65).timeout
	d.play_event("door_slide","","corridor",-1,Vector3(-1,0,-1),["open"])
	await create_timer(1.9).timeout
	d.play_event("probe_ping","","corridor",-1,Vector3.ZERO,["medium"])
	await create_timer(1.9).timeout
	d.play_event("light_switch","","depot",-1,Vector3.ZERO,["facility_on"])
	await create_timer(2.0).timeout
	for id in ["item_pickup","item_drop","item_deliver"]:
		d.play_event(id,"","depot")
		await create_timer(1.2).timeout
	for id in ["hull_flex","valve_release","ice_shed","bolt_settle"]:
		print(id)
		d.play_event(id,"","cargo_bay",-1,Vector3(-1.7,0,-2))
		await create_timer(6.8 if id=="hull_flex" else 5.5).timeout
	await create_timer(2.0).timeout
	rec.set_recording_active(false)
	var recording := rec.get_recording()
	if recording:
		print(recording.save_to_wav(OS.get_environment("HOLD_PREVIEW") if OS.has_environment("HOLD_PREVIEW") else "user://hold_preview.wav"))
		print(OS.get_user_data_dir())
	AudioServer.remove_bus_effect(0,AudioServer.get_bus_effect_count(0)-1)
	d.configure(0)
	await create_timer(0.3).timeout
	d.queue_free()
	await process_frame
	quit()
