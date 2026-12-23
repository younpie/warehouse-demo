extends SceneTree

## Bake the modular rigged character with: Godot --headless --path . --script res://art/characters/build_bio_worker.gd
const Animations = preload("res://art/characters/bio_animation.gd")
const WorkerScript = preload("res://art/characters/bio_worker.gd")
const Library = preload("res://art/assets/industrial_library.gd")
const Palette = preload("res://warehouse_palette.gd")
const ATLAS = preload("res://art/characters/bio_recovery_atlas.png")
const OUTPUT := "res://art/characters/bio_recovery_worker.tscn"
const TILES := {
	"suit": Vector4(0,0,128,128), "pants": Vector4(128,0,128,128),
	"rubber": Vector4(0,128,64,64), "boot": Vector4(64,128,64,64),
	"metal": Vector4(0,192,64,64), "reflective": Vector4(64,192,64,64),
	"hazard": Vector4(128,128,64,64), "number": Vector4(192,128,64,64),
	"belt": Vector4(128,192,64,64), "ochre": Vector4(192,192,64,64),
}
var _cut := preload("res://art/characters/reclaimer.glb").instantiate()
var _chest_faces := PackedVector3Array()
var _root: Node3D
var _rig: Skeleton3D
var _materials: Dictionary = {}
var _mesh_cache: Dictionary = {}
var _atlas_glass: StandardMaterial3D
var _amber: StandardMaterial3D
var _green: StandardMaterial3D
var _asset_library := Library.new()


func _initialize() -> void:
	_root = Node3D.new()
	_root.name = "BioRecoveryWorker"
	_root.set_meta("height_m", 1.759)
	_root.set_meta("forward_axis", "-Z")
	_create_materials()
	_rig = Skeleton3D.new()
	_rig.name = "Rig"
	_root.add_child(_rig)
	_rig.owner = _root
	_build_bones()
	_build_torso()
	_build_head()
	for side: float in [-1,1]:
		_build_arm(side)
		_build_leg(side)
	_build_equipment()
	_build_ragdoll()
	var animator := AnimationPlayer.new()
	animator.name = "Animator"
	_root.add_child(animator)
	animator.owner = _root
	animator.root_node = NodePath("..")
	animator.add_animation_library("", Animations.build(_rig))
	_rig.reset_bone_poses()
	_root.set_script(WorkerScript)
	var packed := PackedScene.new()
	var result := packed.pack(_root)
	if result == OK:
		result = ResourceSaver.save(packed, OUTPUT)
	var triangles := 0
	for part: MeshInstance3D in _root.find_children("*", "MeshInstance3D", true, false):
		triangles += part.mesh.get_faces().size() / 3
	print("BIO_WORKER_BAKED: ", _rig.get_bone_count(), " bones, ", triangles, " triangles including optional equipment, ", animator.get_animation_list().size(), " clips")
	_cut.free()
	_root.free()
	quit(0 if result == OK else 1)


func _create_materials() -> void:
	for name: String in TILES:
		var material := StandardMaterial3D.new()
		material.resource_name = "BioAtlas_" + name
		material.albedo_texture = ATLAS
		material.vertex_color_use_as_albedo = true
		material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
		material.roughness = 0.94
		material.metallic_specular = 0.23
		if name in ["suit","pants"]:
			material.roughness = 0.61 if name=="suit" else 0.41
			material.metallic_specular = 0.25
			material.albedo_color = Color("#aeb5bd")
		if name == "rubber":
			material.roughness = 0.33
			material.metallic_specular = 0.36
		if name == "metal":
			material.roughness = 0.54
			material.metallic = 0.32
			material.albedo_color = Color("#b8b8b2")
		if name == "reflective":
			material.roughness = 0.76
			material.metallic_specular = 0.32
			material.albedo_color = Color("#a9a69e")
		_materials[name] = material
	_atlas_glass = Palette.flat(Color("#111c1c"))
	_atlas_glass.resource_name = "SmokedGreenVisor"
	_atlas_glass.roughness = 0.22
	_atlas_glass.metallic_specular = 0.21
	_amber = Palette.flat(Color("#c68e36"), 0.36)
	_amber.resource_name = "StatusAmber"
	_green = Palette.flat(Color("#8ca65a"), 0.38)
	_green.resource_name = "StatusGreen"


func _build_bones() -> void:
	_bone("Pelvis", "", Vector3(0,0.93,0))
	_bone("Chest", "Pelvis", Vector3(0,0.25,0))
	_bone("Head", "Chest", Vector3(0,0.33,0))
	for side: float in [-1,1]:
		var suffix := "L" if side < 0 else "R"
		_bone("Arm"+suffix, "Chest", Vector3(side*0.214,0.221,0))
		_bone("Forearm"+suffix, "Arm"+suffix, Vector3(0,-0.28,0))
		_bone("Hand"+suffix, "Forearm"+suffix, Vector3(0,-0.255,0))
		_bone("Thigh"+suffix, "Pelvis", Vector3(side*0.094,-0.020,0))
		_bone("Shin"+suffix, "Thigh"+suffix, Vector3(0,-0.40,0))
		_bone("Foot"+suffix, "Shin"+suffix, Vector3(0,-0.365,0))


func _bone(name: String, parent: String, position: Vector3) -> void:
	var index := _rig.add_bone(name)
	if not parent.is_empty():
		_rig.set_bone_parent(index, _rig.find_bone(parent))
	_rig.set_bone_rest(index, Transform3D(Basis.IDENTITY, position))


func _part(socket: Node3D, part: String, tile: String, suffix := "") -> MeshInstance3D:
	var source := _cut.find_child(part+suffix,true,false) as MeshInstance3D
	return _mesh(socket,part,source.mesh,tile)


func _build_torso() -> void:
	var chest := _socket("Chest", "UpperSuit")
	for part in ["PaddedJacket","StormCape","SealedCollar"]:
		_chest_faces.append_array(_part(chest,part,"suit").mesh.get_faces())
	var zip := []
	for i in 19:
		var t := i/18.0
		zip.append(Vector2(lerpf(0.092,-0.085,t),lerpf(0.225,-0.190,t)))
	_ribbon(chest,"CoveredZipper",zip,0.033,"ochre")
	for side in [-1.0,1.0]:
		var strap := []
		for i in 19:
			var t := i/18.0
			strap.append(Vector2(side*(0.112+0.013*sin(PI*t)),lerpf(0.25,-0.19,t)))
		_ribbon(chest,"Harness",strap,0.040,"rubber")
		_ribbon(chest,"BackHarness",strap.slice(0,10),0.040,"rubber",true)
		_box(chest,"ShoulderLoop",Vector3(side*0.112,0.264,0),Vector3(0.046,0.031,0.181),"rubber",0.006)
		_box(chest,"Adjuster",Vector3(side*0.122,0.124,-_front_depth(side*0.122,0.124)-0.015),Vector3(0.044,0.024,0.014),"metal",0).rotation.y = -side*0.55
	var label := _group(chest,"EmployeePlate",Vector3(-0.063,0.106,-_front_depth(-0.063,0.106)-0.006))
	label.rotation.y = 0.22
	_patch(label,"Employee07",Vector3.ZERO,Vector2(0.063,0.050),Vector3.FORWARD,"number")
	var gauge := _group(chest,"AirGauge",Vector3(0.078,-0.027,-_front_depth(0.078,-0.027)-0.006))
	gauge.rotation.y = -0.26
	_cylinder(gauge,"ValveSeat",Vector3.BACK*0.014,Vector3.FORWARD*0.010,0.033,0.031,"rubber",12)
	_cylinder(gauge,"GaugeRing",Vector3.FORWARD*0.011,Vector3.FORWARD*0.018,0.027,0.026,"metal",12)
	_cylinder(gauge,"Dial",Vector3.FORWARD*0.018,Vector3.FORWARD*0.020,0.020,0.020,"reflective",12)
	_box(gauge,"Needle",Vector3(0.004,0.005,-0.022),Vector3(0.003,0.018,0.002),"rubber",0).rotation.z = -0.61
	var waist := _socket("Pelvis","WaistBelt")
	_part(waist,"ToolBelt","belt")
	_box(waist,"Buckle",Vector3(0,0.027,-0.142),Vector3(0.070,0.048,0.018),"rubber",0.004)
	_box(waist,"BuckleInset",Vector3(0,0.027,-0.153),Vector3(0.036,0.022,0.008),"metal",0)
	_box(waist,"ToolPouch",Vector3(-0.15,-0.019,-0.092),Vector3(0.084,0.105,0.052),"belt",0)
	_box(waist,"PouchFlap",Vector3(-0.15,0.006,-0.121),Vector3(0.087,0.038,0.011),"rubber",0)
	_box(waist,"PouchSnap",Vector3(-0.15,-0.006,-0.129),Vector3(0.016,0.021,0.006),"metal",0)
	_box(waist,"ToolRadio",Vector3(0.151,0.012,-0.098),Vector3(0.061,0.109,0.054),"rubber",0)
	_box(waist,"ToolClip",Vector3(0.151,0.035,-0.128),Vector3(0.037,0.022,0.009),"metal",0)
	_part(_socket("Pelvis","LowerSuit"),"HipTrousers","suit")


func _build_head() -> void:
	_part(_socket("Head","Hood"),"HoodCloth","suit")
	var mask := _socket("Head", "RespiratorMask")
	var visor := _socket("Head","VisorModule")
	_part(visor,"VisorRim","rubber")
	_part(visor,"DarkGreenGlass","rubber").material_override = _atlas_glass
	_loft_mesh(mask,"BreathingCup",[Vector4(0.003,0.044,0.036,-0.129),Vector4(0.054,0.070,0.046,-0.143),Vector4(0.126,0.038,0.027,-0.156),Vector4(0.139,0.018,0.011,-0.155)],"rubber",10)
	var valve := _socket("Head","FilterL")
	_cylinder(valve,"Inlet",Vector3(0,0.053,-0.158),Vector3(0,0.038,-0.204),0.048,0.040,"metal",10)
	_cylinder(valve,"Intake",Vector3(0,0.038,-0.204),Vector3(0,0.036,-0.211),0.032,0.032,"rubber",10)
	var grille := Palette.flat(Color("#78382a"))
	grille.roughness = 0.54
	for i in range(-3,4):
		var rib := _box(valve,"Grille",Vector3(i*0.009,0.085,-0.198),Vector3(0.005,0.069-0.005*abs(i),0.008),"metal",0)
		rib.rotation = Vector3(0.41,0,i*0.058)
		rib.material_override = grille
	_cylinder(valve,"OutletCap",Vector3(0,0.036,-0.210),Vector3(0,0.032,-0.218),0.025,0.021,"belt",12)
	var core := _socket("Head","FilterR")
	var base := Vector3(-0.058,0.058,-0.117)
	var axis := Vector3(-0.75,-0.23,-0.62).normalized()
	_cylinder(core,"Ferrule",base,base+axis*0.033,0.035,0.035,"metal",12)
	_cylinder(core,"Canister",base+axis*0.030,base+axis*0.091,0.049,0.049,"rubber",14)
	_cylinder(core,"Lip",base+axis*0.084,base+axis*0.093,0.051,0.051,"metal",14)
	_cylinder(core,"Mesh",base+axis*0.093,base+axis*0.096,0.042,0.042,"rubber",14)
	var filter := mask
	_cylinder(filter,"HoseAdapter",Vector3(0.049,0.046,-0.129),Vector3(0.095,0.042,-0.141),0.029,0.026,"metal",8)
	_marker(mask,"HoseMaskPort",Vector3(0.095,0.042,-0.141))
	var lighting := _socket("Head", "HelmetLight")
	_box(lighting,"LampHousing",Vector3(-0.114,0.143,-0.077),Vector3(0.041,0.077,0.047),"metal",0.006)
	var lens := _box(lighting,"LampLens",Vector3(-0.114,0.143,-0.104),Vector3(0.024,0.050,0.006),"ochre",0.002)
	lens.material_override = Palette.flat(Color("#94662d"))
	var comm := _socket("Head", "CommunicationsSocket")
	_box(comm,"CommsPort",Vector3(0.126,0.094,0.022),Vector3(0.028,0.060,0.052),"rubber",0.006)


func _build_arm(side: float) -> void:
	var name := "L" if side<0 else "R"
	var arm := _socket("Arm"+name,"UpperSleeve"+name)
	_part(arm,"Sleeve","suit",name)
	_patch(arm,"BiohazardShoulder",Vector3(side*0.085,-0.073,0),Vector2(0.058,0.058),Vector3(side,0,0),"hazard")
	var forearm := _socket("Forearm"+name,"ArmGuard"+name)
	_part(forearm,"SleeveFold","suit",name)
	_loft_mesh(forearm,"WristSeal",[
		Vector4(-0.264,0.041,0.041,0),Vector4(-0.257,0.048,0.048,0),
		Vector4(-0.244,0.051,0.051,0),Vector4(-0.241,0.062,0.062,0),
		Vector4(-0.234,0.063,0.063,0),Vector4(-0.214,0.071,0.071,0),
		Vector4(-0.209,0.063,0.063,0)],"rubber",16)

	var glove := _socket("Hand"+name,"Glove"+name)
	_mesh(glove,"GlovePalm",preload("res://art/characters/glove.gd").new().build(side),"rubber")
	_marker(glove,"GripPoint",Vector3(0,-0.063,-0.035))
	if side>0:
		var tool := _group(glove,"HandheldFlashlight",Vector3(0,-0.064,-0.047))
		var visual := _asset_library.visual("psx_flashlight",Vector3(0.086,0.248,0.086))
		tool.add_child(visual)
		visual.owner = _root
		visual.rotation.z = PI
		visual.position.y = 0.05
		tool.hide()


func _build_leg(side: float) -> void:
	var name := "L" if side<0 else "R"
	_part(_socket("Thigh"+name,"TrouserThigh"+name),"BaggyThigh","suit",name)
	var shin := _socket("Shin"+name,"TrouserShin"+name)
	_part(shin,"BaggyShin","suit",name)
	_part(shin,"BootShaft","boot",name)
	var foot := _socket("Foot"+name,"Boot"+name)
	_part(foot,"RubberSole","rubber",name)
	_part(foot,"BootBody","boot",name)


func _build_equipment() -> void:
	var backpack := _socket("Chest","RespirationPack")
	_box(backpack,"MountBracket",Vector3(0,-0.022,0.129),Vector3(0.230,0.232,0.044),"belt",0.012)
	_box(backpack,"FilterHousing",Vector3(0,0.028,0.207),Vector3(0.212,0.196,0.109),"metal",0.014)
	_box(backpack,"RecessedVent",Vector3(0,0.026,0.266),Vector3(0.132,0.100,0.010),"rubber",0.006)
	for index in 4:
		_box(backpack,"VentRib",Vector3(0,0.026+(index-1.5)*0.021,0.274),Vector3(0.108,0.006,0.006),"metal",0)
	_patch(backpack,"BackWarning",Vector3(0,0.191,0.146),Vector2(0.113,0.113),Vector3.BACK,"hazard")
	_marker(backpack,"HosePackPort",Vector3(0.096,0.077,0.231))
	var battery := _socket("Chest","EnergyBattery")
	_box(battery,"BatteryHousing",Vector3(0,-0.148,0.206),Vector3(0.203,0.135,0.095),"belt",0.010)
	_box(battery,"BatteryReceptacle",Vector3(0,-0.148,0.258),Vector3(0.119,0.052,0.008),"metal",0.003)
	for index in 3:
		var led := _box(battery,"EnergyCellLight",Vector3((index-1)*0.031,-0.148,0.266),Vector3(0.012,0.032,0.005),"ochre",0.002)
		led.material_override = _green if index<2 else _amber
	# The case is a replaceable display/held prop. The original mission item collider lives in Warehouse.
	var cargo := _group(_root,"CarryCase",Vector3(0,1.05,-0.392))
	var visual := _asset_library.visual("psx_military_ammo_box",Vector3(0.43,0.29,0.31))
	visual.name = "CargoMesh"
	cargo.add_child(visual)
	visual.owner = _root
	visual.position.y = -0.145
	cargo.hide()


func _build_ragdoll() -> void:
	var simulator := PhysicalBoneSimulator3D.new()
	simulator.name = "Ragdoll"
	_rig.add_child(simulator)
	simulator.owner = _root
	simulator.active = false
	var definitions := {"Pelvis":Vector3(0.15,0.26,0.0),"Chest":Vector3(0.17,0.43,0.02),"Head":Vector3(0.105,0.25,0.103),
		"ArmL":Vector3(0.073,0.29,-0.13),"ArmR":Vector3(0.073,0.29,-0.13),"ForearmL":Vector3(0.06,0.34,-0.15),"ForearmR":Vector3(0.06,0.34,-0.15),
		"ThighL":Vector3(0.089,0.38,-0.18),"ThighR":Vector3(0.089,0.38,-0.18),"ShinL":Vector3(0.076,0.35,-0.17),"ShinR":Vector3(0.076,0.35,-0.17)}
	for name: String in definitions:
		var spec: Vector3 = definitions[name]
		var physical := PhysicalBone3D.new()
		physical.name = "Physics"+name
		simulator.add_child(physical)
		physical.owner = _root
		physical.set("bone_name",name)
		physical.body_offset = Transform3D(Basis.IDENTITY,Vector3(0,spec.z,0))
		physical.joint_offset = Transform3D(Basis.IDENTITY,Vector3(0,-spec.z,0))
		# Hinge Z is the flexion axis. Cone X follows the limb.
		if name.begins_with("Shin") or name.begins_with("Forearm"):
			physical.joint_type = PhysicalBone3D.JOINT_TYPE_HINGE
			physical.joint_rotation = Vector3(0,PI/2,0)
			physical.set("joint_constraints/angular_limit_enabled",true)
			physical.set("joint_constraints/angular_limit_lower",-125 if name.begins_with("Shin") else -8)
			physical.set("joint_constraints/angular_limit_upper",8 if name.begins_with("Shin") else 125)
		elif name != "Pelvis":
			physical.joint_type = PhysicalBone3D.JOINT_TYPE_CONE
			physical.joint_rotation = Vector3(0,0,PI/2)
			physical.set("joint_constraints/swing_span",32 if name in ["Chest","Head"] else 72)
			physical.set("joint_constraints/twist_span",38)
		physical.linear_damp = 0.35
		physical.angular_damp = 2.0
		physical.mass = 6.0 if name in ["Chest","Pelvis"] else 2.0
		physical.collision_layer = 0
		physical.collision_mask = 1
		var collider := CollisionShape3D.new()
		var capsule := CapsuleShape3D.new()
		capsule.radius = spec.x
		capsule.height = maxf(spec.y,spec.x*2)
		collider.shape = capsule
		physical.add_child(collider)
		collider.owner = _root
		# Extend the same rigid body over projecting equipment and boot toes.
		if name == "Chest" or name.begins_with("Shin") or name == "Head":
			var extra := CollisionShape3D.new()
			var box := BoxShape3D.new()
			if name == "Chest":
				box.size = Vector3(0.20,0.32,0.124)
				extra.position = Vector3(0,-0.058,0.20)
			elif name == "Head":
				box.size = Vector3(0.165,0.115,0.084)
				extra.position = Vector3(0,0,-0.12)
			else:
				box.size = Vector3(0.14,0.117,0.258)
				extra.position = Vector3(0,-0.279,-0.042)
			extra.shape = box
			physical.add_child(extra)
			extra.owner = _root


func _socket(bone: String, name: String) -> BoneAttachment3D:
	var attachment := BoneAttachment3D.new()
	attachment.name = name
	_rig.add_child(attachment,true)
	attachment.owner = _root
	attachment.bone_name = bone
	attachment.bone_idx = _rig.find_bone(bone)
	return attachment


func _group(parent: Node3D,name: String,position: Vector3) -> Node3D:
	var node := Node3D.new()
	node.name = name
	node.position = position
	parent.add_child(node,true)
	node.owner = _root
	return node


func _marker(parent: Node3D,name: String,position: Vector3) -> void:
	var marker := Marker3D.new()
	marker.name = name
	marker.position = position
	parent.add_child(marker,true)
	marker.owner = _root


func _mesh(parent: Node3D,name: String,geometry: Mesh,material: String,position := Vector3.ZERO) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	mesh.name = name
	mesh.mesh = geometry
	mesh.material_override = _materials[material]
	mesh.position = position
	parent.add_child(mesh,true)
	mesh.owner = _root
	return mesh


func _uv(tile: String, uv: Vector2) -> Vector2:
	var rect: Vector4 = TILES[tile]
	return (Vector2(rect.x+1.5,rect.y+1.5)+uv*Vector2(rect.z-3,rect.w-3))/256.0


func _patch(parent: Node3D,name: String,point: Vector3,size: Vector2,normal: Vector3,tile: String) -> void:
	var quad := QuadMesh.new()
	quad.size = size
	var instance := _mesh(parent,name,_remap(quad,tile),tile,point)
	instance.basis = Basis(Vector3.UP.cross(normal),Vector3.UP,normal)
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _remap(mesh: Mesh,tile: String) -> ArrayMesh:
	var arrays := mesh.surface_get_arrays(0)
	var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	for i in uv.size():
		uv[i] = _uv(tile,uv[i])
	arrays[Mesh.ARRAY_TEX_UV] = uv
	var converted := ArrayMesh.new()
	converted.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	return converted


func _box(parent: Node3D,name: String,point: Vector3,size: Vector3,tile: String,bevel: float) -> MeshInstance3D:
	# Narrow trims and indicator plates have a subpixel bevel at gameplay distance.
	if size[size.min_axis_index()] <= 0.018 and name != "DarkGreenGlass":
		bevel = 0.0
	var key := str(size)+tile+str(bevel)
	if not _mesh_cache.has(key):
		if bevel>0:
			var h := size*0.5
			var r := minf(bevel,minf(h.x,minf(h.y,h.z))*0.76)
			_mesh_cache[key] = _loft([Vector4(-h.y,h.x-r,h.z-r,0),Vector4(-h.y+r,h.x,h.z,0),Vector4(h.y-r,h.x,h.z,0),Vector4(h.y,h.x-r,h.z-r,0)],tile,8,true)
		else:
			var box := BoxMesh.new()
			box.size = size
			_mesh_cache[key] = _remap(box,tile)
	return _mesh(parent,name,_mesh_cache[key],tile,point)


func _cylinder(parent: Node3D,name: String,start: Vector3,end: Vector3,bottom: float,top: float,tile: String,sides: int) -> MeshInstance3D:
	var length := start.distance_to(end)
	var key := str(Vector4(bottom,top,length,float(sides)))+tile
	if not _mesh_cache.has(key):
		var cylinder := CylinderMesh.new()
		cylinder.bottom_radius = bottom
		cylinder.top_radius = top
		cylinder.height = length
		cylinder.radial_segments = sides
		cylinder.rings = 0
		_mesh_cache[key] = _remap(cylinder,tile)
	var mesh := _mesh(parent,name,_mesh_cache[key],tile,(start+end)*0.5)
	mesh.quaternion = Quaternion(Vector3.UP,(end-start).normalized())
	return mesh


func _loft_mesh(parent: Node3D,name: String,profile: Array,tile: String,sides: int,boxy := false) -> MeshInstance3D:
	return _mesh(parent,name,_loft(profile,tile,sides,boxy),tile)


# Offset alternating panels at compressed rings, keeping joint boundaries planar.
func _cloth_point(profile: Array, row: int, i: int, sides: int, boxy: bool, tile: String) -> Vector3:
	var p := _ring(profile[row],i,sides,boxy)
	if boxy or tile not in ["suit","pants"] or row == 0 or row == profile.size()-1:
		return p
	var theta := TAU * float(i)/sides
	var fold := sin(theta*2.0+row*1.9)
	p.y += fold * 0.004
	p.x *= 1.0 + 0.032 * cos(theta*3.0+row*2.1)
	p.z *= 1.0 + 0.024 * fold
	return p


# Resolve normals on ring coordinates before duplicating the UV seam. Average
# adjacent slopes only within the crease limit. End caps stay separate.
const CREASE_COS := cos(deg_to_rad(58.0))


func _smooth_shell(surface: SurfaceTool, profile: Array, tile: String, sides: int) -> void:
	var rings: Array[PackedVector3Array] = []
	for row in profile.size():
		var ring := PackedVector3Array()
		for i in sides:
			ring.append(_cloth_point(profile,row,i,sides,false,tile))
		rings.append(ring)

	for band in range(rings.size()-1):
		var strip: Array = []
		for row: int in [band,band+1]:
			for col in range(sides+1):
				var i := col%sides
				var p := rings[row][i]
				var tangent := rings[row][(i+1)%sides] - rings[row][i-1]
				var normal := tangent.cross(rings[band+1][i]-rings[band][i]).normalized()
				var occlusion := 0.0
				if row > 0 and row < rings.size()-1:
					var other := row-1 if row==band else row
					var adjacent := tangent.cross(rings[other+1][i]-rings[other][i]).normalized()
					# Preserve soft valleys in the cloth without baking triangle edges.
					var bend := (rings[row+1][i]-p).normalized() + (rings[row-1][i]-p).normalized()
					occlusion = clampf(bend.dot((normal+adjacent).normalized())*0.16,0,0.17)
					if normal.dot(adjacent) >= CREASE_COS:
						normal = (normal+adjacent).normalized()
				var shade := 1.0 - occlusion - maxf(0.0,-normal.y)*0.22
				var uv := Vector2(float(col)/sides,1.0-float(row)/(rings.size()-1))
				strip.append([p,normal,_uv(tile,uv),Color(shade,shade,shade)])
		for i in sides:
			var a := i
			var d := a+sides+1
			for index in [a,d+1,a+1,a,d,d+1]:
				var vertex: Array = strip[index]
				surface.set_normal(vertex[1])
				surface.set_uv(vertex[2])
				surface.set_color(vertex[3])
				surface.add_vertex(vertex[0])


func _loft(profile: Array,tile: String,sides: int,boxy := false) -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	if not boxy and tile in ["suit","pants","rubber","ochre"]:
		_smooth_shell(surface,profile,tile,sides)
	else:
		for row in range(profile.size()-1):
			for i in sides:
				var u := float(i)/sides
				var next := float(i+1)/sides
				var v := 1.0-float(row)/(profile.size()-1)
				var vn := 1.0-float(row+1)/(profile.size()-1)
				_quad(surface,_cloth_point(profile,row,i,sides,boxy,tile),_cloth_point(profile,row,i+1,sides,boxy,tile),_cloth_point(profile,row+1,i+1,sides,boxy,tile),_cloth_point(profile,row+1,i,sides,boxy,tile),tile,Vector2(u,v),Vector2(next,v),Vector2(next,vn),Vector2(u,vn))
	for i in sides:
		for row in [0,profile.size()-1]:
			var a := _cloth_point(profile,row,i,sides,boxy,tile)
			var b := _cloth_point(profile,row,i+1,sides,boxy,tile)
			var opposite := _cloth_point(profile,row,i+sides/2,sides,boxy,tile)
			var center := (a+opposite)*0.5 if sides%2==0 else Vector3(0,profile[row].x,profile[row].w)
			_tri(surface,center,b if row==0 else a,a if row==0 else b,tile,Vector2(0.5,0.5),Vector2.ZERO,Vector2.ONE)
	surface.index()
	return surface.commit()


func _ring(row: Vector4,i: int,sides: int,boxy: bool) -> Vector3:
	if boxy:
		var corners := [Vector2(0.72,1),Vector2(1,0.72),Vector2(1,-0.72),Vector2(0.72,-1),Vector2(-0.72,-1),Vector2(-1,-0.72),Vector2(-1,0.72),Vector2(-0.72,1)]
		var corner: Vector2 = corners[i%8]
		return Vector3(corner.x*row.y,row.x,corner.y*row.z+row.w)
	var angle := TAU*float(i)/sides
	return Vector3(sin(angle)*row.y,row.x,cos(angle)*row.z+row.w)


func _quad(surface: SurfaceTool,a: Vector3,b: Vector3,c: Vector3,d: Vector3,tile: String,ua: Vector2,ub: Vector2,uc: Vector2,ud: Vector2) -> void:
	_tri(surface,a,b,c,tile,ua,ub,uc)
	_tri(surface,a,c,d,tile,ua,uc,ud)


func _tri(surface: SurfaceTool,a: Vector3,b: Vector3,c: Vector3,tile: String,ua: Vector2,ub: Vector2,uc: Vector2) -> void:
	var normal := (b-a).cross(c-a).normalized()
	var shade := 1.0
	if tile in ["pants","suit"]:
		shade -= maxf(0.0,-normal.y)*0.38
	surface.set_color(Color(shade,shade,shade))
	for i in [0,2,1]:
		surface.set_normal(normal)
		surface.set_uv(_uv(tile,[ua,ub,uc][i]))
		surface.add_vertex([a,b,c][i])


func _front_depth(x: float,y: float,back := false) -> float:
	var origin := Vector3(x,y,0.4 if back else -0.4)
	var depth := 0.0
	for i in range(0,_chest_faces.size(),3):
		var hit = Geometry3D.segment_intersects_triangle(origin,Vector3(x,y,0),_chest_faces[i],_chest_faces[i+1],_chest_faces[i+2])
		if hit != null: depth = maxf(depth,absf(hit.z))
	return depth


func _ribbon(parent: Node3D,name: String,points: Array,width: float,tile: String,back := false) -> void:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(points.size()-1):
		var a: Vector2 = points[i]
		var b: Vector2 = points[i+1]
		var across: Vector2 = (points[-1]-points[0]).normalized().orthogonal()*width*0.5
		var corners: Array[Vector3]=[]
		for point: Vector2 in [a-across,a+across,b+across,b-across]:
			var depth := _front_depth(point.x,point.y,back)+(0.015 if tile=="rubber" else 0.009)
			corners.append(Vector3(point.x,point.y,depth if back else -depth))
		if back:
			corners.reverse()
		# Reverse the usual front-facing quad because the front of this worker is -Z.
		_quad(surface,corners[0],corners[3],corners[2],corners[1],tile,Vector2.ZERO,Vector2.DOWN,Vector2.ONE,Vector2.RIGHT)
	var instance:=_mesh(parent,name,surface.commit(),tile)
	instance.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
