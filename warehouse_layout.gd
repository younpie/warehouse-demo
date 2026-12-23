extends RefCounted

const ROOM_SIZE := 8.0
const MAP_ORIGIN := Vector2i(-5, -7)
const ANNEX_MIN := 30
const ANNEX_MAX := 36
const TARGET_DEPTH := 10
# Reuse existing furnishing recipes independently of the door signs.
const ANNEX_TYPES := ["W3","C2","N2","E3","C5","N3","W1","W4","A3","A5",
	"C1","C7","C3","B1","E1","N4","A2","C6"]
var _recipes: Dictionary[Vector2i,String] = {}
const WIDE_OPENING := 3.9
const CAMERA_COUNT := 6
const NORMAL_WIDTHS := [1.56, 1.65, 1.75, 1.84]
const FREIGHT_WIDTHS := [4.2, 4.8, 5.5]

const DIRECTIONS: Array[Vector2i] = [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]
const ENTRY_ROOMS := {
	Vector2i.ZERO: "S0  交接控制室",
	Vector2i.LEFT: "A0  到货廊",
	Vector2i.RIGHT: "C0  发货廊",
}
const ANCHORS: Array[Vector2i] = [
	Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-2, -4), Vector2i(2, -4),
]

const WEST_ROOMS: Array[String] = [
	"W1  工具库", "W2  维修车间", "W3  管线廊", "W4  叉车维修间",
	"A1  收货月台", "A3  备件库", "A5  旧包装间", "N1  品控留样室",
]
const CENTER_ROOMS: Array[String] = [
	"A2  卸货区", "A4  高架仓南", "A6  高架仓北", "B1  分拣缓冲区",
	"B2  主分拣线", "B3  横向通廊", "N2  北侧回廊", "N3  备用配电廊",
]
const EAST_ROOMS: Array[String] = [
	"C1  空托盘库", "C2  检修通道", "C3  复核台", "C4  冷库前室",
	"C5  低温通道", "C6  冷藏货架区", "C7  退货暂存区", "E1  电气间",
	"E2  制冷机房", "E3  保温走廊", "N4  北侧缓冲间", "N5  冷藏库",
]
const HALL_CODES := ["A1", "A2", "A4", "A6", "B1", "B2", "C3", "C6"]
const CORRIDOR_CODES := ["A0", "C0", "W3", "B3", "N2", "N3", "C2", "C5", "E3"]
const CORNERS: Array[Vector2i] = [Vector2i(-1, -1), Vector2i(1, -1), Vector2i(1, 1), Vector2i(-1, 1)]

enum Profile { ROOM, HALL, CORRIDOR, CHAMFERED }

var seed_value: int
var rooms: Dictionary[Vector2i, String] = {}
# Canonical edges are addressed from the western or northern cell.
var east_doors: Dictionary[Vector2i, float] = {}
var south_doors: Dictionary[Vector2i, float] = {}
var profiles: Dictionary[Vector2i, int] = {}
var corner_cuts: Dictionary[Vector2i, Array] = {}
var camera_rooms: Array[Vector2i] = []
var camera_offsets: Dictionary[Vector2i, Vector2i] = {}
var objective_rooms: Array[Vector2i] = []
var objective_offsets: Dictionary[Vector2i, Vector3] = {}

var _rng := RandomNumberGenerator.new()


func _init(generation_seed: int = -1) -> void:
	seed_value = randi() if generation_seed < 0 else generation_seed
	_rng.seed = seed_value

	_generate_footprint()
	_assign_rooms()
	_connect_rooms()
	_extend_facility()
	_place_objectives()
	_assign_profiles()
	_place_cameras()


func _generate_footprint() -> void:
	for cell: Vector2i in ENTRY_ROOMS:
		rooms[cell] = ENTRY_ROOMS[cell]
	var removable: Array[Vector2i] = []
	for z in range(-4, 0):
		for x in range(-3, 4):
			var cell := Vector2i(x, z)
			rooms[cell] = ""
			if not ANCHORS.has(cell):
				removable.append(cell)

	_shuffle_in_place(removable)
	var desired_count := _rng.randi_range(26, 29)
	for cell in removable:
		if rooms.size() == desired_count:
			break
		rooms.erase(cell)
		if _available_reachable_count() != rooms.size():
			rooms[cell] = ""


func _available_reachable_count() -> int:
	var visited := {Vector2i.ZERO: true}
	var pending: Array[Vector2i] = [Vector2i.ZERO]
	while not pending.is_empty():
		var cell := pending.pop_back() as Vector2i
		for direction in DIRECTIONS:
			var neighbor := cell + direction
			if rooms.has(neighbor) and not visited.has(neighbor) and not _depot_wall(cell, neighbor):
				visited[neighbor] = true
				pending.append(neighbor)
	return visited.size()


func _assign_rooms() -> void:
	var west: Array[Vector2i] = []
	var middle: Array[Vector2i] = []
	var east: Array[Vector2i] = []
	for cell: Vector2i in rooms:
		if ENTRY_ROOMS.has(cell):
			continue
		if cell.x <= -2:
			west.append(cell)
		elif cell.x >= 1:
			east.append(cell)
		else:
			middle.append(cell)

	_assign_zone(west, WEST_ROOMS, ["A1  收货月台", "N1  品控留样室", "W3  管线廊"])
	_assign_zone(middle, CENTER_ROOMS, ["A4  高架仓南", "B2  主分拣线", "B3  横向通廊"])
	_assign_zone(east, EAST_ROOMS, ["N5  冷藏库", "C6  冷藏货架区", "C5  低温通道"])


func _assign_zone(cells: Array[Vector2i], templates: Array[String], preferred: Array) -> void:
	var names: Array[String] = []
	var remaining := templates.duplicate()
	for name: String in preferred:
		if names.size() >= cells.size():
			break
		names.append(name)
		remaining.erase(name)
	_shuffle_in_place(remaining)
	while names.size() < cells.size():
		names.append(remaining.pop_back())
	_shuffle_in_place(names)
	for index in cells.size():
		rooms[cells[index]] = names[index]


func _connect_rooms() -> void:
	var candidates: Array[Vector4i] = []
	for cell: Vector2i in rooms:
		for direction: Vector2i in [Vector2i.RIGHT, Vector2i.DOWN]:
			var neighbor := cell + direction
			if rooms.has(neighbor) and not _depot_wall(cell, neighbor):
				candidates.append(_edge(cell, neighbor))

	var entrance_edges: Array[Vector4i] = [
		_edge(Vector2i.LEFT, Vector2i.ZERO),
		_edge(Vector2i.ZERO, Vector2i.RIGHT),
		_edge(Vector2i(-1, -1), Vector2i.LEFT),
		_edge(Vector2i(1, -1), Vector2i.RIGHT),
	]
	var reached := {}
	var chosen: Array[Vector4i] = []
	for edge in entrance_edges:
		chosen.append(edge)
		candidates.erase(edge)
		reached[_first(edge)] = true
		reached[_second(edge)] = true

	# Grow a randomly selected spanning tree before adding return routes.
	while reached.size() < rooms.size():
		var frontier: Array[Vector4i] = []
		for edge in candidates:
			if reached.has(_first(edge)) != reached.has(_second(edge)):
				frontier.append(edge)
		var next := frontier[_rng.randi_range(0, frontier.size() - 1)]
		chosen.append(next)
		candidates.erase(next)
		reached[_first(next)] = true
		reached[_second(next)] = true

	_shuffle_in_place(candidates)
	var loop_count := mini(candidates.size(), _rng.randi_range(5, 7))
	for index in loop_count:
		chosen.append(candidates[index])

	for edge in chosen:
		_set_width(edge, NORMAL_WIDTHS[_rng.randi_range(0, NORMAL_WIDTHS.size() - 1)])

	# Wide freight openings are concentrated around real storage halls.
	var freight_edges: Array[Vector4i] = []
	var secondary_edges: Array[Vector4i] = []
	for edge in chosen:
		if entrance_edges.has(edge):
			continue
		var a := _first(edge)
		var b := _second(edge)
		if HALL_CODES.has(code(a)) and HALL_CODES.has(code(b)):
			freight_edges.append(edge)
		elif not CORRIDOR_CODES.has(code(a)) and not CORRIDOR_CODES.has(code(b)):
			secondary_edges.append(edge)
	_shuffle_in_place(freight_edges)
	_shuffle_in_place(secondary_edges)
	freight_edges.append_array(secondary_edges)
	if freight_edges.is_empty():
		for edge in chosen:
			if not entrance_edges.has(edge):
				freight_edges.append(edge)
				break
	for index in mini(5, freight_edges.size()):
		_set_width(freight_edges[index], FREIGHT_WIDTHS[_rng.randi_range(0, FREIGHT_WIDTHS.size() - 1)])


func _extend_facility() -> void:
	# The two guaranteed northern entrances and a connected band keep both
	# wings accessible even when the old warehouse has missing corner cells.
	var annex: Array[Vector2i] = []
	for x in range(-4,5):
		annex.append(Vector2i(x,-6))
	for side in [-1,1]:
		annex.append(Vector2i(side*2,-5))
		annex.append(Vector2i(side*4,-7))
	var count := _rng.randi_range(ANNEX_MIN,ANNEX_MAX)
	while annex.size() < count:
		var frontier: Array[Vector2i] = []
		for cell in annex:
			for direction in DIRECTIONS:
				var next := cell+direction
				if absi(next.x)>5 or next.y < -7 or next.y > -2:
					continue
				if next.y >= -4 and absi(next.x) <= 3:
					continue
				if not annex.has(next) and not frontier.has(next):
					frontier.append(next)
		annex.append(frontier[_rng.randi_range(0,frontier.size()-1)])

	# Assign distinct labels within each sector, even for repeated room types.
	var types := ANNEX_TYPES.duplicate()
	_shuffle_in_place(types)
	var serial := {"D":0,"F":0,"H":0}
	for i in annex.size():
		var cell := annex[i]
		var zone := "D" if cell.x <= -2 else ("F" if cell.x >= 2 else "H")
		var number: int = serial[zone]
		serial[zone] += 1
		var tag := zone + "0123456789ABCDEFGH"[number]
		var recipe: String = types[i%types.size()]
		_recipes[cell] = recipe
		for pool in [WEST_ROOMS,CENTER_ROOMS,EAST_ROOMS]:
			for label: String in pool:
				if label.begins_with(recipe):
					rooms[cell] = tag + label.substr(2)
					break

	# Randomized depth-first runs create winding routes. Reconnect to the
	# warehouse on both sides, then add a limited number of cross passages.
	var stack: Array[Vector2i] = [annex[_rng.randi_range(0,annex.size()-1)]]
	var seen := {stack[0]:true}
	while not stack.is_empty():
		var current: Vector2i = stack.back()
		var options: Array[Vector2i] = []
		for direction in DIRECTIONS:
			var next := current + direction
			if _recipes.has(next) and not seen.has(next):
				options.append(next)
		if options.is_empty():
			stack.pop_back()
			continue
		var destination := options[_rng.randi_range(0,options.size()-1)]
		_open_passage(current,destination)
		seen[destination] = true
		stack.append(destination)
	for side in [-1,1]:
		_open_passage(Vector2i(side*2,-4),Vector2i(side*2,-5))
		var exits: Array[Vector2i] = []
		for y in range(-4,-1):
			var exit_cell := Vector2i(side*4,y)
			if _recipes.has(exit_cell) and rooms.has(Vector2i(side*3,y)):
				exits.append(exit_cell)
		if not exits.is_empty():
			var exit_cell := exits[_rng.randi_range(0,exits.size()-1)]
			_open_passage(exit_cell,exit_cell-Vector2i(side,0))
	var links: Array[Vector4i] = []
	for cell in annex:
		for direction: Vector2i in [Vector2i.RIGHT,Vector2i.DOWN]:
			var next := cell+direction
			if _recipes.has(next) and width_between(cell,next)==0:
				links.append(_edge(cell,next))
	_shuffle_in_place(links)
	for i in mini(links.size(),_rng.randi_range(3,5)):
		_open_passage(_first(links[i]),_second(links[i]))


func _open_passage(a: Vector2i,b: Vector2i) -> void:
	var edge := _edge(a,b) if a.x < b.x or a.y < b.y else _edge(b,a)
	_set_width(edge,NORMAL_WIDTHS[_rng.randi_range(0,NORMAL_WIDTHS.size()-1)])


func recipe(cell: Vector2i) -> String:
	return _recipes[cell] if _recipes.has(cell) else code(cell)


func _place_objectives() -> void:
	var distance := distances_from(Vector2i.ZERO)
	# One target in each wing makes both entrances useful.
	objective_rooms.append(_objective_in_wing(2, distance))
	objective_rooms.append(_objective_in_wing(-2, distance))
	for cell in objective_rooms:
		var quadrant := CORNERS[_rng.randi_range(0, CORNERS.size() - 1)]
		objective_offsets[cell] = Vector3(quadrant.x * 2.05, 0.0, quadrant.y * 2.05)


func _objective_in_wing(wing: int, distance: Dictionary) -> Vector2i:
	var candidates: Array[Vector2i] = []
	var backup: Array[Vector2i] = []
	for cell: Vector2i in rooms:
		var in_wing := cell.x >= wing if wing > 0 else cell.x <= wing
		if in_wing and _recipes.has(cell) and int(distance[cell]) >= TARGET_DEPTH:
			backup.append(cell)
			if not CORRIDOR_CODES.has(recipe(cell)):
				candidates.append(cell)
	if candidates.is_empty():
		candidates = backup
	return candidates[_rng.randi_range(0, candidates.size() - 1)]


func _assign_profiles() -> void:
	for cell: Vector2i in rooms:
		# Full corners keep space for both switchgear and the diesel set.
		if cell == Vector2i.ZERO or objective_rooms.has(cell) or recipe(cell) in ["E1","E2"]:
			profiles[cell] = Profile.ROOM
		elif _has_wide_connection(cell) or HALL_CODES.has(recipe(cell)):
			profiles[cell] = Profile.HALL
		elif CORRIDOR_CODES.has(recipe(cell)):
			profiles[cell] = Profile.CORRIDOR
		else:
			profiles[cell] = Profile.CHAMFERED if _rng.randf() < 0.58 else Profile.ROOM
			if profiles[cell] == Profile.CHAMFERED:
				var cuts: Array[Vector2i] = [CORNERS[_rng.randi_range(0, CORNERS.size() - 1)]]
				if _rng.randf() < 0.50:
					cuts.append(-cuts[0])
				corner_cuts[cell] = cuts


func _place_cameras() -> void:
	camera_rooms.append_array(objective_rooms)
	var candidates: Array[Vector2i] = []
	for cell: Vector2i in rooms:
		if not ENTRY_ROOMS.has(cell) and not camera_rooms.has(cell) \
				and profiles[cell] in [Profile.HALL, Profile.ROOM]:
			candidates.append(cell)
	_shuffle_in_place(candidates)
	# Place at least one camera in the near half and one in the central freight section.
	for sector_index in 2:
		for cell in candidates:
			if (sector_index == 0 and cell.y == -1) or (sector_index == 1 and cell.x in [-1, 0]):
				camera_rooms.append(cell)
				candidates.erase(cell)
				break
	for cell in candidates:
		if camera_rooms.size() == CAMERA_COUNT:
			break
		camera_rooms.append(cell)

	# A very compact footprint can leave too few full-sized camera rooms.
	# Use a chamber with its corners opened so the camera never sits behind a partition.
	if camera_rooms.size() < CAMERA_COUNT:
		var fallback: Array[Vector2i] = []
		for cell: Vector2i in rooms:
			if not ENTRY_ROOMS.has(cell) and not camera_rooms.has(cell):
				fallback.append(cell)
		_shuffle_in_place(fallback)
		for cell in fallback:
			if camera_rooms.size() == CAMERA_COUNT:
				break
			profiles[cell] = Profile.ROOM
			corner_cuts.erase(cell)
			camera_rooms.append(cell)

	# Numbering is shuffled as well, and the floor plan is generated from these same positions.
	_shuffle_in_place(camera_rooms)
	for cell in camera_rooms:
		if objective_offsets.has(cell):
			var offset := objective_offsets[cell]
			camera_offsets[cell] = Vector2i(-signi(offset.x), signi(offset.z))
		else:
			camera_offsets[cell] = CORNERS[_rng.randi_range(0, CORNERS.size() - 1)]


func neighbors(cell: Vector2i) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for direction in DIRECTIONS:
		var neighbor := cell + direction
		if width_between(cell, neighbor) > 0.0:
			result.append(neighbor)
	return result


func distances_from(start: Vector2i) -> Dictionary[Vector2i, int]:
	var distance: Dictionary[Vector2i, int] = {start: 0}
	var pending: Array[Vector2i] = [start]
	var next_index := 0
	while next_index < pending.size():
		var cell := pending[next_index]
		next_index += 1
		for neighbor in neighbors(cell):
			if not distance.has(neighbor):
				distance[neighbor] = distance[cell] + 1
				pending.append(neighbor)
	return distance


func width_between(a: Vector2i, b: Vector2i) -> float:
	if a.y == b.y:
		return east_doors.get(Vector2i(mini(a.x, b.x), a.y), 0.0)
	return south_doors.get(Vector2i(a.x, mini(a.y, b.y)), 0.0)


func _has_wide_connection(cell: Vector2i) -> bool:
	for neighbor in neighbors(cell):
		if width_between(cell, neighbor) >= WIDE_OPENING:
			return true
	return false


func code(cell: Vector2i) -> String:
	return rooms[cell].left(2)


# Actual walkable room footprint in local metres, clockwise around the centre.
func room_outline(cell: Vector2i) -> PackedVector2Array:
	var half := ROOM_SIZE * 0.5
	if profiles[cell] == Profile.CORRIDOR:
		return _corridor_outline(cell)
	if profiles[cell] == Profile.CHAMFERED:
		return _cut_outline(corner_cuts[cell], 1.84)
	return _rectangle(half, half)


# The corridor is the union of a small centre and arms towards its actual doors.
# Bevels at the inside corners avoid abrupt ninety-degree bends.
func _corridor_outline(cell: Vector2i) -> PackedVector2Array:
	const HALF_WIDTH := 1.36
	var half := ROOM_SIZE * 0.5
	var points := PackedVector2Array()
	for direction: Vector2i in [Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT]:
		var normal := Vector2(direction)
		var tangent := Vector2(-normal.y, normal.x)
		var start := (normal - tangent) * HALF_WIDTH
		var end := (normal + tangent) * HALF_WIDTH
		if points.is_empty() or points[-1] != start:
			points.append(start)
		if width_between(cell, cell + direction) > 0.0:
			points.append(normal * half - tangent * HALF_WIDTH)
			points.append(normal * half + tangent * HALF_WIDTH)
		points.append(end)
	if points[-1] == points[0]:
		points.remove_at(points.size() - 1)

	var result := PackedVector2Array()
	for index in points.size():
		var point := points[index]
		var previous := points[(index + points.size() - 1) % points.size()]
		var following := points[(index + 1) % points.size()]
		if (point - previous).cross(following - point) < -0.01:
			result.append(point.move_toward(previous, 0.38))
			result.append(point.move_toward(following, 0.38))
		else:
			result.append(point)
	return result


func _rectangle(half_x: float, half_z: float) -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(-half_x, -half_z), Vector2(half_x, -half_z),
		Vector2(half_x, half_z), Vector2(-half_x, half_z),
	])


func _cut_outline(cuts: Array, depth: float) -> PackedVector2Array:
	var half := ROOM_SIZE * 0.5
	var result := PackedVector2Array()
	for index in CORNERS.size():
		var corner := Vector2(CORNERS[index]) * half
		if cuts.has(CORNERS[index]):
			var previous := Vector2(CORNERS[(index + 3) % 4]) * half
			var following := Vector2(CORNERS[(index + 1) % 4]) * half
			result.append(corner.move_toward(previous, depth))
			result.append(corner.move_toward(following, depth))
		else:
			result.append(corner)
	return result


static func center(cell: Vector2i) -> Vector3:
	return Vector3(cell.x * ROOM_SIZE, 0.0, cell.y * ROOM_SIZE)


static func sector(cell: Vector2i) -> Color:
	if cell == Vector2i.ZERO:
		return Color("#64beb2")
	if cell.x <= -2:
		return Color("#c79c57")
	if cell.x >= 1:
		return Color("#6baacf")
	return Color("#9daea4")


func _set_width(edge: Vector4i, width: float) -> void:
	var first := _first(edge)
	var second := _second(edge)
	if first.y == second.y:
		east_doors[first] = width
	else:
		south_doors[first] = width


static func _edge(a: Vector2i, b: Vector2i) -> Vector4i:
	return Vector4i(a.x, a.y, b.x, b.y)


static func _first(edge: Vector4i) -> Vector2i:
	return Vector2i(edge.x, edge.y)


static func _second(edge: Vector4i) -> Vector2i:
	return Vector2i(edge.z, edge.w)


static func _depot_wall(a: Vector2i, b: Vector2i) -> bool:
	return (a == Vector2i.ZERO and b == Vector2i.UP) or (b == Vector2i.ZERO and a == Vector2i.UP)


func _shuffle_in_place(items: Array) -> void:
	for index in range(items.size() - 1, 0, -1):
		var other := _rng.randi_range(0, index)
		var value: Variant = items[index]
		items[index] = items[other]
		items[other] = value
