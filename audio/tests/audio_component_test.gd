extends SceneTree
const Director = preload("res://audio/audio_director.gd")
var d
var log_events := []
var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func _run() -> void:
	var before := AudioServer.bus_count
	d = Director.new()
	root.add_child(d)
	d.noise_event.connect(func(payload): log_events.append(payload))
	var files := {}
	for id in d._c.events:
		var e: Dictionary = d._c.events[id]
		check(e.has_all(["tier","category"]),id)
		if e.tier == "P2":
			continue
		for f in e.samples:
			for k in e.samples[f]:
				for file in e.samples[f][k]:
					var clip: AudioStreamWAV = d._load_clip(file)
					check(clip != null and clip.get_length()>0 and clip.mix_rate==48000 and not clip.stereo,file)
					files[file] = true
				d.configure(42)
				d.play_event(id,f,"hall",-1,Vector3.ZERO,[k])
				check(d._last.file in e.samples[f][k],id+" "+k)
				check(not d._beds.is_empty() or d._slots.back().nodes[0].playing,id)
				check(log_events.back().has_all(d._c.contract.noise_bus.payload),"signal")
	for f in d._c.surface_families:
		d.play_event("future_missing",f,"unknown",-1,Vector3.ZERO,["unknown"])
		check(d._last.file==d._c.surface_families[f].fallback_sample and d._last.room=="small_room","fallback")
	d.play_event("missing","missing")
	check(d._last.family=="generic_surface","generic")
	var saved: String = d._c.surface_families.rust.fallback_sample
	d._c.surface_families.rust.fallback_sample = "missing.wav"
	d.play_event("unknown","rust")
	check(d._last.file==d._c.surface_families.generic_surface.fallback_sample,"missing file")
	d._c.surface_families.rust.fallback_sample = saved
	var a := sequence()
	check(a==sequence(),"determinism")
	d.configure(1)
	d.play_event("footstep","rubber","depot",-1,Vector3.ZERO,["crouch"])
	check(log_events.back().exposure_radius==1.5 and d._last.taps.size()==2,"crouch")
	d.play_event("probe_ping","","hall",-1,Vector3.ZERO,["strong"])
	check(log_events.back().exposure_radius==24 and d._last.taps.size()>=6,"strong")
	d.play_event("door_slide","","corridor",-1,Vector3.ZERO,["open"])
	check(d._portal==1,"open")
	d.play_event("door_slide","","corridor",-1,Vector3.ZERO,["close"])
	check(d._portal==0,"close")
	d.play_event("push_object")
	d.play_event("push_object","","",-1,Vector3.ZERO,["stop"])
	for s in d._slots:
		check(s.id!="push_object","loop stop")
	d.configure(2)
	for i in 36:
		d.play_event("water_drip" if i<5 else "footstep")
	d.play_event("probe_ping","","hall",1)
	var taps := 0
	var beacons := 0
	var probe := false
	for s in d._slots:
		taps+=s.cost
		beacons+=int(s.beacon)
		probe=probe or s.id=="probe_ping"
	check(d._last.taps.size()>=6,"priority echo reserve")
	check(taps<=48 and beacons<=2 and probe and d._slots.size()<=12,"budget")
	d.configure(3)
	var previous := ""
	for i in 20:
		d.play_event("footstep","grate","cargo_bay",-1,Vector3.ZERO,["carry"],{"details":0})
		check(d._last.file!=previous and d._last.details.is_empty(),"variation")
		previous = d._last.file
	d.configure(30)
	for id in ["A","B"]:
		d.play_event("push_object","wood","airlock",-1,Vector3.ZERO,["roll"],{"source_id":id})
	d.play_event("push_object","","",-1,Vector3.ZERO,["stop"],{"source_id":"A"})
	check(d._slots.filter(func(s): return s.id=="push_object").size()==1,"independent loops")
	d.play_event("door_slide","","",-1,Vector3.ZERO,["close"],{"portal_id":"A"})
	d.play_event("door_slide","","",-1,Vector3.ZERO,["open"],{"portal_id":"B"})
	check(d._doors.A==0 and d._doors.B==1,"independent doors")
	d.configure(4)
	d.play_event("blackout_ambience","","damp_chamber",-1,Vector3.ZERO,[],{"beacons":true,"rare_chance":1.0})
	var start := log_events.size()
	var last_rare := -10000
	var rare_count := 0
	for i in 3000:
		var n := log_events.size()
		d._process(0.1)
		if log_events.size()>n and log_events.back().event_id in d._c.soundscape.rare:
			check(i-last_rare>=679,"rare cooldown")
			last_rare = i
			rare_count += 1
	check(rare_count>=2 and rare_count<=5,"rare count")
	check(d._bank.size()<=64,"cache bound")
	print("300 simulated seconds, forced rare count=",rare_count)
	check(log_events.size()>start+5,"300s beacon simulation")
	d.play_event("light_switch","","depot",-1,Vector3.ZERO,["facility_on"])
	check(d._bed=="facility_ambience","on")
	d.play_event("light_switch","","depot",-1,Vector3.ZERO,["facility_off"])
	check(d._bed=="blackout_ambience","off")
	d.configure(5)
	d.play_event("probe_ping","","hall",1)
	await create_timer(0.55).timeout
	check(d._slots.back().nodes.size()>=7,"echo players")
	d.configure(0)
	await create_timer(0.25).timeout
	d.queue_free()
	await process_frame
	await process_frame
	check(before==AudioServer.bus_count,"bus cleanup")
	print("samples=",files.size()," failures=",failures)
	if failures==0:
		print("AUDIO_COMPONENT_OK")
	quit(int(failures>0))

func sequence() -> Array:
	d.configure(151)
	var a := []
	for room in d._c.room_acoustics:
		d.play_event("footstep","grate",room,-1,Vector3.ZERO,["walk","unused"])
		a.append(d._last.duplicate(true))
	return a
