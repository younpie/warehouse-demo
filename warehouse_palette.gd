extends RefCounted

const DUST_MASK := 1 << 16

var concrete := textured("concrete_weathered", Color("#c4c6c2"), 0.68, 0.95, 0.0, 0.31)
var floor := textured("floor_worn", Color("#a9afaf"), 0.48, 0.96, 0.0, 0.38)
var damp_floor := textured("floor_worn", Color("#8c999e"), 0.48, 1.0, 0.0, 0.19)
var damp_wall := textured("concrete_weathered", Color("#b2bbbc"), 0.68, 1.0, 0.0, 0.25)
var sealed_slab: ShaderMaterial
var wet_slab: ShaderMaterial
var ceiling := textured("concrete_weathered", Color("#8d989b"), 0.72, 0.96, 0.0, 0.24)
var enamel := textured("enamel_chipped", Color("#849b9a"), 0.78, 0.89, 0.18, 0.31)
var door := textured("enamel_chipped", Color("#afa083"), 0.68, 0.89, 0.16, 0.28)
var cold := textured("enamel_chipped", Color("#91b1bd"), 0.74, 0.88, 0.20, 0.29)
var steel := textured("steel_brushed", Color("#a5afb1"), 0.90, 0.80, 0.34, 0.24)
var rust := textured("rusted_iron", Color("#c1a08b"), 0.86, 0.98, 0.24, 0.40)
var tread := textured("tread_plate", Color("#a0a8a9"), 0.64, 0.84, 0.32, 0.36)
var wood := textured("timber_used", Color("#c3b29a"), 0.78, 0.97, 0.0, 0.34)
var rubber := textured("rubber_worn", Color("#a0a6a7"), 1.1, 0.99, 0.0, 0.23)
var hazard := textured("safety_stripe", Color("#d6c899"), 0.73, 0.92)
var safety_green := flat(Color("#49aa93"), 0.24)
var screen := flat(Color("#79cfbb"), 0.47)
var dark := flat(Color("#293235"))
var paper := flat(Color("#ae9f84"))
var lamp_cool := flat(Color("#c9d8d8"), 0.95)
var lamp_warm := flat(Color("#e9d0a4"), 0.95)
var lamp_red := flat(Color("#b75648"), 1.18)
var wear := decal("wear_atlas", Color.WHITE)
var mist := decal("mist_soft", Color(0.61, 0.72, 0.70, 0.15), false)


# Blender data maps modulate specular width. Keep the dry mineral surfaces diffuse.
func _init() -> void:
	_finish(floor,preload("res://art/warehouse/slab_sealed.png"),0.0,0.36)
	_finish(damp_floor,preload("res://art/warehouse/slab_damp.png"),0.0,0.55)
	_finish(damp_wall,preload("res://art/warehouse/wall_seepage.png"),0.0,0.38)
	_finish(tread,preload("res://art/warehouse/plate_wear.png"),0.42,0.45)
	_finish(steel,preload("res://art/warehouse/mill_finish.png"),0.53,0.46)
	for paint in [enamel,door,cold]:
		_finish(paint,preload("res://art/warehouse/paint_seal.png"),0.16,0.46)
	sealed_slab = _slab(floor,false)
	wet_slab = _slab(damp_floor,true)
	door.roughness = 0.85
	cold.roughness = 0.90
	hazard.roughness = 0.54
	rust.metallic = 0.12
	rust.metallic_specular = 0.22
	screen.roughness = 0.24
	screen.metallic_specular = 0.48


static func _slab(base: StandardMaterial3D, damp: bool) -> ShaderMaterial:
	var surface := ShaderMaterial.new()
	surface.shader = preload("res://warehouse_slab.gdshader")
	surface.set_shader_parameter("aggregate",base.albedo_texture)
	surface.set_shader_parameter("grain",base.normal_texture)
	surface.set_shader_parameter("finish",base.roughness_texture)
	surface.set_shader_parameter("tint",Vector3(base.albedo_color.r,base.albedo_color.g,base.albedo_color.b))
	surface.set_shader_parameter("frequency",base.uv1_scale.x)
	surface.set_shader_parameter("damp",1.0 if damp else 0.0)
	return surface


static func _finish(surface: StandardMaterial3D, mask: Texture2D, metal: float, specular: float) -> void:
	surface.roughness_texture = mask
	surface.roughness = 1.0
	surface.metallic = metal
	surface.metallic_specular = specular


static func flat(tint: Color, emission: float = 0.0) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = tint
	material.roughness = 0.78
	material.emission_enabled = emission > 0.0
	material.emission = tint
	material.emission_energy_multiplier = emission
	return material


static func textured(name: String, tint: Color, frequency: float, roughness: float, metalness: float = 0.0, normal_strength: float = 0.34) -> StandardMaterial3D:
	var material := flat(tint)
	var path := "res://art/warehouse/" + name
	material.albedo_texture = load(path + ".png") as Texture2D
	material.roughness = roughness
	material.metallic = metalness
	material.metallic_specular = 0.32
	material.uv1_scale = Vector3.ONE * frequency
	material.uv1_triplanar = true
	material.uv1_world_triplanar = true
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	if ResourceLoader.exists(path + "_normal.png"):
		material.normal_enabled = true
		material.normal_texture = load(path + "_normal.png") as Texture2D
		material.normal_scale = normal_strength
	if ResourceLoader.exists(path + "_rough.png"):
		material.roughness_texture = load(path + "_rough.png") as Texture2D
	return material


static func decal(name: String, tint: Color, unlit: bool = true) -> StandardMaterial3D:
	var material := flat(tint)
	material.albedo_texture = load("res://art/warehouse/" + name + ".png") as Texture2D
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED if unlit else BaseMaterial3D.SHADING_MODE_PER_PIXEL
	return material
