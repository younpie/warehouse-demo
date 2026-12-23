extends SceneTree
const Pickup = preload("res://pickup.gd")
const Game=preload("res://main.tscn")
## Run with --script res://tests/bio_worker_capture.gd -- <output directory>
const Layout=preload("res://warehouse_layout.gd")
const Door=preload("res://warehouse_door.gd")
var vp: SubViewport
var world
var player
var output: String
func _initialize(): call_deferred("_run")
func _run():
	output=OS.get_cmdline_user_args()[0] if not OS.get_cmdline_user_args().is_empty() else "user://worker-preview"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(output))
	vp=SubViewport.new()
	vp.size=Vector2i(1440,810)
	vp.own_world_3d=true
	vp.render_target_update_mode=SubViewport.UPDATE_ALWAYS
	vp.positional_shadow_atlas_size=root.positional_shadow_atlas_size
	vp.positional_shadow_atlas_16_bits=root.positional_shadow_atlas_16_bits
	vp.positional_shadow_atlas_quad_0=root.positional_shadow_atlas_quad_0
	vp.positional_shadow_atlas_quad_1=root.positional_shadow_atlas_quad_1
	vp.positional_shadow_atlas_quad_2=root.positional_shadow_atlas_quad_2
	vp.positional_shadow_atlas_quad_3=root.positional_shadow_atlas_quad_3
	root.add_child(vp)
	var game=Game.instantiate()
	game.generation_seed=17
	game.show_worker_preview=not ("motion" in OS.get_cmdline_user_args())
	vp.add_child(game)
	game.set_physics_process(false)
	world=game.get("_warehouse")
	player=game.get("_player")
	player.set_physics_process(false)
	game.get("_hud").hide()
	for child in world.get_children():
		if child is Door and child.position.z < -8 and child.position.z > -28: child.open()
	var c:=Vector3.ZERO
	for cell:Vector2i in world.layout.rooms:
		if world.layout.code(cell)=="A6": c=Layout.center(cell)
	await create_timer(0.55).timeout
	if "motion" in OS.get_cmdline_user_args():
		game.get("_grade").set_shader_parameter("visor",false)
		await _motion_demo(c)
		quit()
		return
	if "inventory" in OS.get_cmdline_user_args():
		var hud = game.get("_hud")
		hud.show()
		hud.exploration(world.room_name_at(c),true,true,true)
		await _shot("torch_only",c+Vector3(0,0,1.1),c+Vector3(0,0.94,-1.05),true,true)
		for item in world.find_children("*","RigidBody3D",true,false):
			if item is Pickup and item.title == "医疗箱":
				game._pick_up(item)
				break
		await _shot("single",c+Vector3(0,0,1.1),c+Vector3(0,0.94,-1.05),true,true)
		for item in world.objectives:
			game._pick_up(item)
		await _shot("heavy",c+Vector3(0,0,1.1),c+Vector3(0,0.94,-1.05),true,true)
		quit()
		return
	var body=world.preview_workers[0]
	var other=world.preview_workers[1]
	var a=body.get_node("BioRecoveryWorker")
	var b=other.get_node("BioRecoveryWorker")
	if "surfaces" in OS.get_cmdline_user_args():
		body.hide()
		other.hide()
		await _shot("warehouse",c+Vector3(-0.63,0,2.7),c+Vector3(0,0.67,-1.6),true,false)
		for cell:Vector2i in world.layout.rooms:
			if world.layout.code(cell)=="B3": c=Layout.center(cell)
		await _shot("hall",c+Vector3(0,0,3.62),c+Vector3(0,1.46,-1.1),true,true)
		await _shot("cold",c+Vector3(0,0,3.62),c+Vector3(0,1.46,-1.1),true,false)
		await _shot("torch",c+Vector3(0,0,3.62),c+Vector3(0,1.46,-1.1),false,true)
		await _shot("floor",c+Vector3(0.42,0,1.21),c+Vector3(-0.48,0,-0.70),true,false)
		await _shot("glint",c+Vector3(-0.33,0,1.94),c+Vector3(0.12,0,1.04),true,false)
		await _shot("water",c+Vector3(0.80,0,0.99),c+Vector3(0.28,0.0,0.27),true,false)
		await _shot("wall",c+Vector3(-0.35,0,2.75),c+Vector3(1.2,0.87,0.20),true,true)
		quit()
		return
	if "bench" in OS.get_cmdline_user_args():
		a.set_motion(3,false,false,true)
		b.set_motion(2,false,false,true)
		await _shot("benchmark",c+Vector3(0,0,1.6),c+Vector3(0,1,-1.12),true,true)
		var samples: Array[float] = []
		for i in 80:
			var start := Time.get_ticks_usec()
			await process_frame
			samples.append((Time.get_ticks_usec()-start)/1000.0)
		samples.sort()
		print("BENCH frames=80 median_ms=",samples[40]," p95_ms=",samples[75]," draws=",vp.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE,Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME))
		quit()
		return
	for actor in [a,b]:
		actor.animator.seek(0.45,true)
		actor.animator.speed_scale=0
	print("Positions ",body.position,other.position," A6 ",c)
	await _shot("storage",c+Vector3(0,0,1.6),c+Vector3(0,1,-1.12),true,true)
	body.position=c+Vector3(-0.62,0,-0.8)
	other.position=c+Vector3(0.73,0,-1.45)
	body.rotation.y=PI+0.18
	a.set_look(-0.15,0.15)
	other.rotation.y=-0.48
	var extra := preload("res://art/characters/bio_recovery_worker.tscn").instantiate()
	world.add_child(extra)
	extra.position=c+Vector3(0.04,0,-2.52)
	extra.rotation.y=PI-0.42
	extra.set_look(0.06,0.25)
	other.rotation.y=PI-0.59
	await _shot("crew",c+Vector3(0,0,2.29),c+Vector3(0,1.09,-1.15),true,true)
	extra.free()
	other.rotation.y=-0.48
	await _shot("lit",c+Vector3(0,0,1.1),c+Vector3(0,0.94,-1.05),true,true)
	var hud=game.get("_hud")
	hud.show()
	hud.exploration(world.room_name_at(c),true,true,true)
	await _shot("hud",c+Vector3(0,0,1.1),c+Vector3(0,0.94,-1.05),true,true)
	hud.hide()
	await _shot("pair",c+Vector3(0,0,1.15),c+Vector3(0,0.92,-1.05),false,true)
	await _shot("face",body.position+Vector3(0.0,0,1.18),body.position+Vector3.UP*1.32,false,true)
	a.set_tool_visible(false)
	await _shot("idle",body.position+Vector3(0.58,0,1.58),body.position+Vector3.UP*0.95,true,true)
	a.set_tool_visible(true)
	await _shot("back",other.position+Vector3(0,0,1.63),other.position+Vector3.UP*1.02,true,true)
	for cell:Vector2i in world.layout.rooms:
		if world.layout.code(cell)=="B3": c=Layout.center(cell)
	print("B3 ",c)
	body.position=c+Vector3(-0.38,0,-0.35)
	other.position=c+Vector3(0.42,0,-1.43)
	body.rotation.y=PI+0.22
	other.rotation.y=PI-0.5
	await _shot("corridor",c+Vector3(0,0,1.63),c+Vector3(0,0.95,-0.55),true,false)
	game._toggle_preview_falls()
	for frame in 100:
		await physics_frame
	await _shot("fallen",c+Vector3(0,0,1.63),c+Vector3(0,0.22,-0.55),true,true)
	game._toggle_preview_falls()
	await _shot("catwalk",c+Vector3(0,0,3.62),c+Vector3(0,1.46,-1.1),true,true)
	await _shot("angle",c+Vector3(-0.54,0,3.10),c+Vector3(0.12,1.68,-0.18),true,true)
	await _shot("dark",c+Vector3(0,0,1.63),c+Vector3(0,0.95,-0.55),false,false)
	await _shot("far",c+Vector3(0,0,4.6),c+Vector3(0,0.95,-0.55),false,true)
	body.rotation.y=-PI/2
	a.set_look(-0.08,0.0)
	a.animator.speed_scale=1
	b.animator.speed_scale=1
	a.set_motion(3,false,false,true)
	b.set_motion(2,false,false,true)
	await _shot("walk",c+Vector3(0,0,1.65),c+Vector3(0,0.95,-0.55),true,true)
	a.set_motion(0,false,true,true)
	b.set_motion(0,false,true,true)
	await create_timer(0.24).timeout
	await _shot("crouch",c+Vector3(0,0,1.65),c+Vector3(0,0.75,-0.55),false,true)
	game.call("_pick_up",world.objectives[0])
	await _shot("cargo",c+Vector3(0,0,1.65),c+Vector3(0,0.75,-0.55),true,true)
	hud.show()
	game.call("_select_camera",0)
	await _shot("monitor",player.position,player.camera.global_position-player.camera.global_basis.z,true,true)
	game.call("_leave_monitor")
	player.position = c+Vector3(0,0.03,1.32)
	player.rotation.y = 0
	player.set_physics_process(true)
	for frame in 12: await physics_frame
	game._fall_requested = true
	game.set_physics_process(true)
	for frame in 100: await physics_frame
	await process_frame
	vp.get_texture().get_image().save_png(output.path_join("player_fall.png"))
	print("PLAYER_FALL ",player.fallen)
	quit()
func _shot(title:String,eye:Vector3,target:Vector3,lights:bool,torch:bool):
	world.set_facility_lights(lights)
	player.set_facility_lights(lights)
	player.position=eye
	player.set_flashlight(torch)
	var offset:Vector3=target-player.camera.global_position
	player.rotation.y=atan2(-offset.x,-offset.z)
	player.camera.get_parent().rotation.x=atan2(offset.y,Vector2(offset.x,offset.z).length())
	await physics_frame
	player.call("_update_flashlight_exposure",1.0)
	for i in 9: await process_frame
	RenderingServer.force_draw(false)
	await process_frame
	if vp.get_texture().get_image().save_png(output.path_join(title+".png")) != OK:
		push_error("Could not save "+title)
		quit(1)
		return
	print("RENDER_OK ",title)

# Use --fixed-fps 60 with the "motion" argument to record at 30 fps.
func _motion_demo(center: Vector3) -> void:
	var view := Camera3D.new()
	view.fov = 59
	view.set_cull_mask_value(player.HANDS_LAYER,false)
	view.set_cull_mask_value(player.FLASHLIGHT_HAZE_LAYER,false)
	vp.add_child(view)
	view.make_current()
	world.set_facility_lights(true)
	player.set_facility_lights(true)
	player.set_physics_process(true)
	player.capture_mouse()
	player.position = center + Vector3(-2.8,0.02,-0.36)
	player.rotation.y = -PI/2
	player.velocity = Vector3.ZERO
	player.set_flashlight(false)
	for warmup in 14: await physics_frame
	for frame in 240:
		var local := frame%120
		var facing := -PI/2 if frame<120 else PI/2
		player.rotation.y = facing*(1.0-2.0*smoothstep(83,113,local))
		if local==9:
			Input.action_press("sprint")
			Input.action_press("move_forward")
		if frame==142: Input.action_press("jump")
		if frame==144: Input.action_release("jump")
		if local==69:
			Input.action_release("move_forward")
			Input.action_release("sprint")
		await physics_frame
		var x: float = player.position.x-center.x
		view.position = center + Vector3(0.50*tanh(x*0.6)-0.21,1.19,2.36)
		view.look_at(center+Vector3(x*0.91,1.07+player.position.y*0.34,-0.36))
		await RenderingServer.frame_post_draw
		if local in [8,24,44,68,82]: print(frame," ",player.position," ",player.avatar.animator.current_animation)
		if frame%2==0:
			var path := output.path_join("pose%03d.jpg" % (frame/2))
			if vp.get_texture().get_image().save_jpg(path,0.98)!=OK:
				quit(1)
				return
