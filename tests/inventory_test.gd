extends SceneTree

const Game = preload("res://main.tscn")
const Pickup = preload("res://pickup.gd")
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, title: String) -> void:
	if not ok:
		push_error(title)
		failures += 1


# A windowed test uses captured movement input. Headless tests still cover inventory physics.
func measure(player) -> Vector2:
	player.position = Vector3(0,0.02,3.1)
	player.velocity = Vector3.ZERO
	player.rotation = Vector3.ZERO
	for i in 6: await physics_frame
	Input.action_press("sprint")
	Input.action_press("move_forward")
	for i in 16: await physics_frame
	var run: float = player.velocity.length()
	Input.action_release("move_forward")
	Input.action_release("sprint")
	for i in 12: await physics_frame
	var floor_y: float = player.position.y
	var apex := 0.0
	Input.action_press("jump")
	for i in 48:
		await physics_frame
		if i == 2: Input.action_release("jump")
		apex = maxf(apex,player.position.y-floor_y)
	return Vector2(run,apex)


func _run() -> void:
	var game = Game.instantiate()
	game.generation_seed = 17
	game.show_worker_preview = false
	root.add_child(game)
	for i in 15: await physics_frame
	var player = game._player
	var pack = player.inventory
	var world = game._warehouse
	var supplies: Array[Pickup] = []
	for body in world.find_children("*","RigidBody3D",true,false):
		if body is Pickup and body not in world.objectives and not body.two_handed():
			supplies.append(body)
	check(supplies.size() >= 4,"generated small items")
	if supplies.size()<4:
		quit(1)
		return
	var small := supplies[0]
	var first = world.objectives[0]
	var second = world.objectives[1]
	check(first.two_handed() and not small.two_handed(),"size decides grip")
	check(is_equal_approx(player.movement_speed(false,true),4.5) and is_equal_approx(player.jump_speed(),2.85),"unladen movement")
	var graphics := DisplayServer.get_name() != "headless"
	var empty := Vector2.ZERO
	if graphics:
		empty = await measure(player)
		check(absf(empty.x-4.5)<0.05 and absf(empty.y-0.44)<0.03,"measured sprint and jump")
	check(is_equal_approx(player.movement_speed(true,false),1.0),"unladen crouch speed")
	check(is_equal_approx(player.movement_speed(false,true,true),1.4),"no reverse sprint")
	check(is_equal_approx(player.movement_speed(true,false,true),1.0),"reverse crouch")
	player.set_flashlight(true)
	game._pick_up(small)
	check(player._tool.visible and player.avatar._single_hand and not player.avatar._carrying,"small item and torch")
	check(player._hand_fill.visible and player._hand_fill.light_cull_mask==player.held_box.layers,"fill isolated to hands")
	check((player.flashlight.light_cull_mask & player.held_box.layers)==0,"no doubled light on items")
	player.set_flashlight(false)
	check(not player._hand_fill.visible,"no hand light in blackout")
	player.set_flashlight(true)
	var flashlight_mesh = player._palms[1].mesh
	check(player._hands[0].basis.x.is_equal_approx(Vector3.DOWN),"left thumb above grip")
	game._pick_up(first)
	check(player._palms[1].mesh != flashlight_mesh,"switch right glove to carry")
	for i in 2:
		var hand = player._hands[i]
		var elbow: Vector3 = hand.basis*player._guards[i].basis.y
		check(elbow.y < 0 and elbow.z > 0,"sleeve returns below wrist")
		var near_face: float = player.held_box.position.z+player.held_box.get_aabb().end.z*player.held_box.scale.z
		check(absf(hand.position.z-near_face-0.043)<0.001,"thumb rests against near face")
	check(not player._tool.visible and player.avatar._carrying,"both hands")
	game._pick_up(second)
	check(pack.total_kg()>pack.LIMIT_KG and player.jump_speed()<2.85 and player.movement_speed(false,true)<4.5,"total overload")
	game._pick_up(supplies[1])
	game._pick_up(supplies[2])
	var kg: float = pack.total_kg()
	game._pick_up(supplies[3])
	check(not supplies[3].stowed and pack.total_kg()==kg and not pack.slots.has(null),"full inventory rejects sixth item")
	check(not pack.add(first),"reject duplicate")
	pack.selected = 0
	game._refresh_inventory()
	check(game._carried == small and pack.total_kg()==kg and player._tool.visible,"switch preserves burden")
	check(player._palms[1].mesh == flashlight_mesh,"restore flashlight grip")
	if graphics:
		var event := InputEventKey.new()
		event.pressed = true
		event.physical_keycode = KEY_5
		game._unhandled_input(event)
		check(pack.selected==4,"key five")
		event.physical_keycode = KEY_1
		game._unhandled_input(event)
		check(pack.current()==small,"key one")
		var loaded := await measure(player)
		print("SPRINT_MPS_JUMP_M empty=",empty," loaded=",loaded," kg=",kg)
		check(loaded.x>0 and loaded.y>0 and loaded.x<empty.x and loaded.y<empty.y,"measured overload effect")
	# Face the solid side of the monitor desk at arm's length.
	player.global_position = Vector3(1.58,0.04,-0.49)
	player.rotation = Vector3.ZERO
	for i in 4: await physics_frame
	game._drop()
	check(pack.current()==small and small.stowed,"blocked drop preserves slot")
	player.global_position = Vector3(0,0.04,2.7)
	player.rotation = Vector3.ZERO
	for i in 5: await physics_frame
	game._drop()
	var start := small.global_position.y
	check(not small.stowed and not small.freeze and small.visible and pack.current()==null,"released into physics")
	for i in 60: await physics_frame
	check(small.global_position.y<start-0.3 and small.global_position.y>0,"gravity and floor contact")
	game._pick_up(small)
	check(small.freeze and small.collision_layer==0 and not small.visible,"stow again")
	player.global_position = Vector3(-1.68,0.04,-0.9)
	for i in 4: await physics_frame
	check(game._completed and game._delivered.size()==2 and pack.current()==small,"deliver stowed objectives only")
	check(is_equal_approx(pack.total_kg(),kg-first.mass-second.mass),"delivery removes burden")
	print("INVENTORY_TEST supplies=",supplies.size()," kg=",kg," drop=",start," -> ",small.global_position.y," failures=",failures)
	quit(1 if failures else 0)
