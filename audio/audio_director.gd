extends Node
## Cold Hold. One director per viewport. See INTEGRATION.md.
signal noise_event(payload: Dictionary)

const ROOT := "res://audio/"
const TABLE := ROOT + "acoustics/audio_contract.json"
var _c: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(TABLE))
var _seed_value := 0
var _counter := 0
var _listener: Node3D
var _slots: Array[Dictionary] = []
var _owned: Array[String] = []
var _bank := {}
var _beds := {}
var _bed := ""
var _out: String
var _portal := 0.0
var _beacons := false
var _wait := 0.0
var _zone := "small_room"
var _last := {}
var _recent := {}
var _doors := {}
var _cooldown := 0.0
var _previous := ""
var _rare := 0.115
var _air := true
var _clock := 0.0
var _lru: Array = []
@export_range(8, 512) var cache_clips := 64
@export_range(0, 1) var detail_amount := 1.0
@export_range(-30, 0) var trim_db := -3.0

func _bus(label: String, target: String, effects: Array) -> String:
	var key := "Hold%d_" % get_instance_id() + label
	AudioServer.add_bus()
	var idx := AudioServer.bus_count - 1
	AudioServer.set_bus_name(idx, key)
	AudioServer.set_bus_send(idx, target)
	for fx in effects:
		AudioServer.add_bus_effect(idx, fx)
	_owned.append(key)
	return key

func _ready() -> void:
	var limiter := AudioEffectHardLimiter.new()
	limiter.ceiling_db = -2.0
	_out = _bus("Sum", "Master", [limiter])
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index(_out),trim_db)
	var dry := _bus("Dry", _out, [])
	var echo := _bus("Echo", _out, [])
	for i in int(_c.contract.budget_defaults.max_active_echo_instances):
		var lp := AudioEffectLowPassFilter.new()
		var pan := AudioEffectPanner.new()
		var rv := AudioEffectReverb.new()
		var shade := AudioEffectLowPassFilter.new()
		var direct := _bus("Source%d" % i, dry, [lp, pan])
		var wet := _bus("Space%d" % i, echo, [shade, rv])
		var sides := []
		for sign_x in [-1, 1]:
			var side := AudioEffectPanner.new()
			side.pan = sign_x * 0.66
			sides.append(_bus("Side%d_%d" % [i, sign_x], wet, [side]))
		_slots.append({"lp":lp,"pan":pan,"rv":rv,"shade":shade,"direct":direct,"sides":sides,
			"nodes":[],"pending":[],"active":false,"cost":0,"beacon":false,"id":""})

func _exit_tree() -> void:
	_owned.reverse()
	for key in _owned:
		var i := AudioServer.get_bus_index(key)
		if i > 0:
			AudioServer.remove_bus(i)
	_owned.clear()

func configure(seed: int) -> void:
	_seed_value = seed
	_counter = 0
	_portal = 0.0
	_recent.clear()
	_doors.clear()
	_cooldown = 0.0
	_previous = ""
	_clock = 0
	_air = true
	_rare = _c.soundscape.rare_chance
	_beacons = false
	_zone = "small_room"
	for s in _slots:
		_clear(s)
	for p in _beds.values():
		p.stop()
		p.queue_free()
	_beds.clear()
	_bed = ""

func set_listener(listener: Node3D) -> void:
	_listener = listener

func _ear() -> Transform3D:
	var obj := _listener if is_instance_valid(_listener) else get_viewport().get_camera_3d()
	return obj.global_transform.orthonormalized() if obj else Transform3D.IDENTITY

func _load_clip(name_key: String) -> AudioStreamWAV:
	if not _bank.has(name_key):
		var path := ROOT + "sfx/" + name_key
		if ResourceLoader.exists(path):
			_bank[name_key] = load(path)
		elif FileAccess.file_exists(path):
			_bank[name_key] = AudioStreamWAV.load_from_file(ProjectSettings.globalize_path(path))
	if _bank.has(name_key):
		_lru.erase(name_key)
		_lru.append(name_key)
		if _lru.size() > cache_clips:
			_bank.erase(_lru.pop_front())
	return _bank.get(name_key)

func _resolve(e: Dictionary, f: String, mode: String, rng: RandomNumberGenerator) -> Dictionary:
	var names := []
	var groups: Dictionary = e.get("samples", {})
	var families := [f]
	if not e.get("default_surface","generic_surface") in families:
		families.append(e.get("default_surface","generic_surface"))
	for family in families:
		var group: Dictionary = groups.get(family,{})
		var options: Array = group.get(mode,group.get("walk",group.get("default",[])))
		if not options.is_empty():
			var first := rng.randi_range(0, options.size()-1)
			if options[first] == _recent.get(options[0],""):
				first = (first+1)%options.size()
			_recent[options[0]] = options[first]
			for j in options.size():
				names.append(options[(first+j)%options.size()])
	names.append(_c.surface_families[f].get("fallback_sample",""))
	names.append(_c.surface_families.generic_surface.fallback_sample)
	for file in names:
		if file != "":
			var clip := _load_clip(file)
			if clip:
				return {"clip":clip,"file":file}
	# Last-resort physical click if the bank has been removed.
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = 48000
	var bytes := PackedByteArray()
	bytes.resize(9600)
	for i in 4800:
		bytes.encode_s16(2*i,int(11000*sin(i*0.047)*exp(-i/690.0)))
	wav.data = bytes
	return {"clip":wav,"file":"emergency"}

func _start(clip: AudioStreamWAV, bus: String, db: float, rate: float, loop: bool = false) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	if loop:
		clip = clip.duplicate()
		clip.loop_mode = AudioStreamWAV.LOOP_FORWARD
		clip.loop_begin = 0
		clip.loop_end = clip.data.size() >> 1
	p.stream = clip
	p.bus = bus
	p.volume_db = db
	p.pitch_scale = rate
	add_child(p)
	p.play()
	return p

func _clear(s: Dictionary) -> void:
	for p in s.nodes:
		p.stop()
		p.queue_free()
	s.nodes.clear()
	s.pending.clear()
	s.active = false
	s.cost = 0
	s.id = ""

func _claim(rank: float, beacon: bool) -> Dictionary:
	var best := {}
	var free := {}
	var count := 0
	for s in _slots:
		if not s.active:
			free = s
			continue
		if s.beacon:
			count += 1
		if best.is_empty() or s.rank < best.rank:
			best = s
	if beacon and count >= int(_c.contract.budget_defaults.max_concurrent_ambient_beacons):
		return {}
	if not free.is_empty():
		return free
	if best.is_empty() or best.rank > rank:
		return {}
	_clear(best)
	return best

func _bed_change(key: String, clip: AudioStreamWAV, opts: Dictionary, rng: RandomNumberGenerator) -> void:
	_beacons = opts.get("beacons",_beacons)
	_wait = rng.randf_range(7,18)
	_rare = clampf(opts.get("rare_chance",_rare),0,1)
	_air = opts.get("airflow",_air)
	_bed = key
	if _air and key != "airflow_ambience" and not _beds.has("airflow_ambience"):
		var flow := _resolve(_c.events.airflow_ambience,"generic_surface","default",rng)
		_beds["airflow_ambience"] = _start(flow.clip,_out,-70,0.985,true)
	if not _beds.has(key):
		_beds[key] = _start(clip,_out,-70,1,true)

func play_event(event_id: String, surface_family: String = "", room_acoustics: String = "",
		intensity: float = -1.0, position: Vector3 = Vector3.ZERO, tags: Array = [],
		overrides: Dictionary = {}) -> void:
	var key: String = _c.get("aliases",{}).get(event_id,event_id)
	var source_id := str(overrides.get("source_id",""))
	if key == "push_object" or (key.ends_with("_ambience") and "stop" in tags):
		for slot in _slots:
			if slot.id == key and slot.get("source_id","") == source_id:
				_clear(slot)
		if "stop" in tags:
			if key == _bed:
				_bed = ""
				_beacons = false
			return
	var rng := RandomNumberGenerator.new()
	rng.seed = _seed_value + _counter
	_counter += 1
	var e: Dictionary = _c.events.get(key,{})
	e = _c.events.get(e.get("fallback_to",key),e)
	var f: String = surface_family if surface_family != "" else e.get("default_surface","generic_surface")
	if not _c.surface_families.has(f):
		f = "generic_surface"
	var room := room_acoustics if _c.room_acoustics.has(room_acoustics) else "small_room"
	var mode: String = e.get("modes",["default"])[0]
	if key == "probe_ping" and intensity >= 0:
		mode = "light" if intensity < 0.5 else ("medium" if intensity < 0.83 else "strong")
	for token in ["walk","carry","sprint","crouch","light","medium","strong","close","open","roll","facility_off","facility_on"]:
		if token in tags and token in e.get("modes",[]):
			mode = token
	if key == "probe_ping" and overrides.get("tier","") in e.modes:
		mode = overrides.tier
	var suffix := "_by_tier" if key == "probe_ping" else "_by_tag"
	var values := {"intensity":0.5,"noise_level":0.38,"exposure_radius":6.0,"detection_radius":0.0}
	for field in values:
		values[field] = overrides.get(field,e.get(field+suffix,{}).get(mode,e.get(field,values[field])))
	var power := clampf(values.intensity if intensity < 0 else intensity,0,1)
	var cfg: Dictionary = _c.defaults.duplicate(true)
	cfg.merge(_c.room_acoustics[room],true)
	cfg.merge(_c.surface_families[f],true)
	if key == "door_slide":
		_portal = 1.0 if mode == "open" else 0.0
	var portal := str(overrides.get("portal_id",""))
	if portal != "" and key == "door_slide":
		_doors[portal] = _portal
	cfg.openness = _portal if portal == "" else _doors.get(portal,0.0)
	cfg.merge(overrides,true)
	var src := _resolve(e,f,mode,rng)
	var bed: bool = key.ends_with("_ambience") and e.get("loop",false)
	var beacon: bool = e.get("category","") == "ambience" and not bed
	if not beacon and not overrides.get("remote",false):
		_zone = room
	var ear := _ear()
	var offset := ear.inverse() * position
	var dist := offset.length()
	var occ := clampf(cfg.occlusion,0,1)
	var opening := clampf(cfg.openness,0,1)
	if "adjacent" in tags:
		occ = maxf(occ,1-opening)
	var priority := float(overrides.get("priority",e.get("priority",5)))
	var payload := {"event_id":event_id,"position":position,"noise_level":clampf(values.noise_level,0,1),
		"exposure_radius":maxf(0,values.exposure_radius),"timestamp":Time.get_ticks_msec()}
	_last = {"file":src.file,"mode":mode,"family":f,"room":room,"taps":[],"detection_radius":values.detection_radius}
	if bed:
		_bed_change(key,src.clip,overrides,rng)
	else:
		var slot := _claim(priority - dist*0.066 - occ*2,beacon)
		if not slot.is_empty():
			var level := float(overrides.get("gain_db",0)) -15.0 + power*11.0 - linear_to_db(maxf(1,dist/2.4)) - 14*occ
			if beacon:
				level -= 6
			if f == "paper":
				level -= 7
			var rate := rng.randf_range(0.96,1.04)
			if key == "push_object":
				rate *= 0.65 + power
			slot.active = true
			slot.rank = priority - dist*0.066 - occ*2
			slot.id = key
			slot.source_id = source_id
			slot.point = position
			slot.follow = overrides.get("follow",null)
			slot.base = level + linear_to_db(maxf(1,dist/2.4))
			slot.spatial = overrides.get("spatial",key=="push_object" or beacon or key=="door_slide")
			slot.beacon = beacon
			slot.pan.pan = 0.0 if key == "distant_thud" else clampf(offset.x/maxf(1,dist),-0.86,0.86)
			slot.lp.cutoff_hz = lerpf(3500 if mode=="crouch" else 18500,780,occ)
			slot.shade.cutoff_hz = clampf(cfg.lowpass_hz*(0.45+cfg.brightness)*(1-0.86*occ),420,17500)
			var scale := float(e.get("echo_tail_scale_by_tier",{}).get(mode,0.18+power))
			var rt := clampf(cfg.rt60*cfg.rt60_scale*scale*(1+opening*0.33),0.14,3.5)
			slot.rv.room_size = clampf(0.13+rt*0.25,0.15,0.96)
			slot.rv.damping = clampf(1.0-cfg.brightness+occ*0.25,0.16,0.94)
			slot.rv.wet = clampf(0.42*cfg.tail_scale*scale,0.06,0.91)
			slot.rv.dry = 0.81
			slot.rv.spread = 1.0
			var looping: bool = e.get("loop",false)
			slot.nodes.append(_start(src.clip,slot.direct,level,rate,looping))
			slot.life = INF if looping else src.clip.get_length()/rate+rt+0.65
			var budget := int(_c.contract.budget_defaults.max_early_reflection_taps_total)
			for other in _slots:
				budget -= int(other.cost)
			var times: Array = cfg.early_ms.duplicate()
			if power < 0.3:
				times = times.slice(0,2)
			if power > 0.72:
				times.append(67)
				times.append(109)
			if power >= 0.3:
				times.append_array(cfg.mid_ms)
			if opening > 0.1:
				times.append(390+opening*76)
			# Preserve the probe by releasing only the quieter voices' echo copies.
			if priority >= 8:
				for old in _slots:
					if budget >= times.size():
						break
					if old.active and old.rank < slot.rank and old.cost > 0:
						budget += int(old.cost)
						old.cost = 0
						old.pending.clear()
						while old.nodes.size()>1:
							var spare: AudioStreamPlayer = old.nodes.pop_back()
							spare.stop()
							spare.queue_free()
			var side := rng.randi_range(0,1)
			for ms in times:
				if slot.cost >= budget:
					break
				side = 1-side
				var bias := clampf(cfg.wall_bias,-1,1)*(2*side-1)
				var delay := float(ms)*0.001*rng.randf_range(0.92,1.08)*(1-0.19*bias)
				var gain := level-11+power*4-delay*22+2*bias+rng.randf_range(-2,2)
				if mode=="crouch":
					gain -= 12
				if ms >= 390:
					gain += linear_to_db(opening)
				slot.pending.append({"time":delay,"side":side,"db":gain,"rate":rate*rng.randf_range(0.992,1.008)})
				slot.cost += 1
			_last.taps = slot.pending.duplicate(true)
			_last.details = []
			for layer in _c.details.get(key,[]):
				var chance := clampf(overrides.get("details",detail_amount),0,1)*float(layer[1])
				if mode=="crouch":
					chance *= 0.16
				if mode=="carry" and layer[0]=="clip_tick":
					chance *= 3
				if rng.randf() < chance:
					var extra := _resolve(_c.events[layer[0]],"generic_surface","default",rng)
					_last.details.append(extra.file)
					slot.pending.append({"time":float(layer[3])*rng.randf_range(.78,1.27),
						"extra":extra.clip,"db":level+float(layer[2]),"rate":rng.randf_range(.87,1.1)})
	noise_event.emit(payload)
	if key == "light_switch":
		var switch_info := _last
		play_event("facility_ambience" if mode=="facility_on" else "blackout_ambience","",room,-1,position,[],overrides)
		_last = switch_info

func _process(delta: float) -> void:
	_clock += delta
	_cooldown = maxf(0,_cooldown-delta)
	var ear := _ear().inverse()
	for s in _slots:
		if not s.active:
			continue
		if s.spatial:
			if is_instance_valid(s.follow) and s.follow is Node3D and s.follow.is_inside_tree():
				s.point = s.follow.global_position
			var v: Vector3 = ear * s.point
			var distance := v.length()
			s.nodes[0].volume_db = s.base - linear_to_db(maxf(1,distance/2.4))
			if s.id != "distant_thud":
				s.pan.pan = clampf(v.x/maxf(1,distance),-.86,.86)
		s.life -= delta
		if s.life <= 0:
			_clear(s)
			continue
		for j in range(s.pending.size()-1,-1,-1):
			var tap: Dictionary = s.pending[j]
			tap.time -= delta
			if tap.time <= 0:
				if tap.has("extra"):
					s.nodes.append(_start(tap.extra,s.direct,tap.db,tap.rate))
				else:
					s.nodes.append(_start(s.nodes[0].stream,s.sides[tap.side],tap.db,tap.rate))
				s.pending.remove_at(j)
	for key in _beds.keys():
		var p: AudioStreamPlayer = _beds[key]
		var target := -28.0 if key=="facility_ambience" else -34.0
		var enabled: bool = key==_bed
		if key=="airflow_ambience":
			enabled = enabled or (_air and _bed!="")
			target = -36.0 + sin(_clock*.17)*2.5 + sin(_clock*.063)*1.8
		p.volume_db = move_toward(p.volume_db,target if enabled else -72.0,delta*28)
		if p.volume_db <= -72:
			p.queue_free()
			_beds.erase(key)
	if _beacons:
		_wait -= delta
		if _wait <= 0:
			var rng := RandomNumberGenerator.new()
			rng.seed = _seed_value + _counter + 8105
			var env: Dictionary = _c.soundscape
			var choices: Array = env.common.duplicate()
			choices.append_array(env.by_room.get(_zone,[]))
			if _bed == "facility_ambience":
				choices.append_array(env.powered)
			if _cooldown<=0 and rng.randf()<_rare:
				choices = env.rare.duplicate()
				_cooldown = env.rare_cooldown
			if choices.size()>1:
				choices = choices.filter(func(id): return id != _previous)
			_wait = rng.randf_range(env.interval[0],env.interval[1])/sqrt(maxf(.05,float(_c.room_acoustics[_zone].get("beacon_density",0.5))))
			var pos := _ear().origin + Vector3(rng.randf_range(-5,5),1,rng.randf_range(-5,5))
			_previous = choices[rng.randi_range(0,choices.size()-1)]
			play_event(_previous,"",_zone,-1,pos)
