extends RigidBody3D

## Asset ID -> display name, kilograms. Dimensions come from the actual placement.
const SUPPLIES := {
	"psx_gas_can": ["燃料桶", 6.0],
	"psx_medkit": ["医疗箱", 2.0],
	"psx_flashlight": ["备用手电", 0.8],
}
const HAND_SPAN_M := 0.38
const HAND_VOLUME_M3 := 0.025

var title: String
var size: Vector3
var visual: MeshInstance3D
var stowed := false


func configure(id: String, label: String, kg: float, model: MeshInstance3D) -> void:
	assert(kg > 0.0)
	title = label
	mass = kg
	visual = model
	var bounds := visual.get_aabb()
	size = bounds.size*visual.scale
	visual.position = -bounds.get_center()*visual.scale
	add_child(visual)
	var shape := BoxShape3D.new()
	shape.size = size
	var collider := CollisionShape3D.new()
	collider.shape = shape
	add_child(collider)
	physics_material_override = PhysicsMaterial.new()
	physics_material_override.friction = 0.72
	physics_material_override.bounce = 0.09
	angular_damp = 1.4
	continuous_cd = true
	set_meta("title", title)
	set_meta("asset_kind","pickup")
	set_meta("asset_id",id)
	set_meta("asset_mesh",visual.mesh)
	set_meta("asset_scale",visual.scale)


func two_handed() -> bool:
	return size[size.max_axis_index()] > HAND_SPAN_M or size.x*size.y*size.z > HAND_VOLUME_M3


func store() -> void:
	stowed = true
	freeze = true
	collision_layer = 0
	collision_mask = 0
	hide()


func release_at(point: Vector3, momentum: Vector3) -> void:
	global_transform = Transform3D(Basis.IDENTITY,point)
	collision_layer = 1
	collision_mask = 1
	freeze = false
	sleeping = false
	linear_velocity = momentum
	angular_velocity = Vector3(0.18,0.34,0.08)
	stowed = false
	show()
