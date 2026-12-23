extends RefCounted

## Wrist-local glove, in millimetres. Fingers point down -Y, palm faces -Z.
## Mirror the thumb across X for the opposite hand. Generate only on grip changes.
const STEPS := 8
var surface := SurfaceTool.new()


func build(side: float, depth_mm := 0.0, torch := false) -> ArrayMesh:
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	if torch:
		_flashlight()
	else:
		_palm(side,depth_mm)
	surface.index()
	return surface.commit()


func _palm(side: float, depth: float) -> void:
	_tube([Vector3(0,15,0),Vector3(0,-4,0),Vector3(0,-32,-2),Vector3(0,-58,-3),Vector3(0,-71,-4)],
		[33,38,47,49,42],Vector3.RIGHT,[31,33,29,24,18])
	for i in 4:
		var x := (i-1.5)*22.5*side
		var length: float = [109,122,130,123][i]
		# Fingers wrap a narrow object, but lie along the side of a deep crate.
		var curl := 0.52 if depth==0 else 1.0-smoothstep(36,99,depth)
		var bend := length-26
		_tube([Vector3(x*.91,-58,-4),Vector3(x,-76,-6),Vector3(x,-bend,-8),
			Vector3(x,-length+13*curl,-10-18*curl),Vector3(x,-length-5+19*curl,-12-28*curl),
			Vector3(x,-length-8+22*curl,-13-32*curl)],
			[12,12,11.8,11,9,4],Vector3.RIGHT)
	# Opposing thumb runs across the near face instead of pointing into the box.
	_tube([Vector3(side*23,-19,-4),Vector3(side*39,-23,-15),Vector3(side*49,-27,-32),
		Vector3(side*49,-29,-50),Vector3(side*51,-30,-64),Vector3(side*49,-30,-69)],
		[22,21,17,14,11,5],Vector3.UP)


func _flashlight() -> void:
	_tube([Vector3(0,14,0),Vector3(0,-4,0),Vector3(0,-35,0),Vector3(-4,-76,-3),Vector3(-8,-97,-5)],
		[35,38,42,39,24],Vector3.RIGHT,[32,32,25,24,17])
	for i in 4:
		var y := -26.0-22*i
		_tube([Vector3(-20,y,-2),Vector3(-35,y,-15),Vector3(-39,y,-43),
			Vector3(-30,y,-69),Vector3(-11,y,-82),Vector3(7,y,-81),Vector3(12,y,-78)],
			[13,13,12,11.8,11,9,4],Vector3.UP)
	_tube([Vector3(16,-15,-5),Vector3(30,-27,-15),Vector3(37,-46,-33),
		Vector3(35,-59,-55),Vector3(26,-69,-69),Vector3(21,-73,-72)],
		[22,20,18,16,13,6],Vector3.UP)


# Sweep elliptical sections along each digit with smooth normals at the knuckles.
func _tube(path: Array, widths: Array, across: Vector3, thickness := []) -> void:
	var previous := PackedVector3Array()
	var last_normals := PackedVector3Array()
	for i in path.size():
		var tangent: Vector3 = (path[mini(i+1,path.size()-1)]-path[maxi(i-1,0)]).normalized()
		across = across.slide(tangent).normalized()
		var up := tangent.cross(across)
		var w: float = widths[i]
		var h: float = w if thickness.is_empty() else thickness[i]
		var ring := PackedVector3Array()
		var normals := PackedVector3Array()
		for j in STEPS:
			var angle := j*TAU/STEPS
			var u := across*cos(angle)
			var v := up*sin(angle)
			ring.append((path[i]+u*w+v*h)*0.001)
			var round_end := tangent if i==path.size()-1 else Vector3.ZERO
			normals.append((u*h+v*w+round_end*w).normalized())
		for j in STEPS:
			var k := (j+1)%STEPS
			if i>0:
				_vertex(previous[j],last_normals[j])
				_vertex(ring[j],normals[j])
				_vertex(previous[k],last_normals[k])
				_vertex(previous[k],last_normals[k])
				_vertex(ring[j],normals[j])
				_vertex(ring[k],normals[k])
			if i==0 or i==path.size()-1:
				var normal := -tangent if i==0 else tangent
				_vertex(path[i]*0.001,normal)
				_vertex(ring[j if i==0 else k],normal)
				_vertex(ring[k if i==0 else j],normal)
		previous = ring
		last_normals = normals


func _vertex(point: Vector3, normal: Vector3) -> void:
	surface.set_normal(normal)
	surface.set_uv(Vector2(0.125+point.x*1.3,0.54-point.y*1.2))
	surface.add_vertex(point)
