extends RefCounted

const Pickup = preload("res://pickup.gd")
const CAPACITY := 5
const LIMIT_KG := 12.0
var slots: Array[Pickup] = []
var selected := 0


func _init() -> void:
	slots.resize(CAPACITY)


func current() -> Pickup:
	return slots[selected]


func add(item: Pickup) -> bool:
	if item == null or item.stowed:
		return false
	var index := selected if current() == null else slots.find(null)
	if index < 0:
		return false
	item.store()
	slots[index] = item
	selected = index
	return true


func total_kg() -> float:
	var kg := 0.0
	for item in slots:
		if item != null:
			kg += item.mass
	return kg


func overload() -> float:
	return clampf(total_kg()/LIMIT_KG-1.0,0.0,1.0)
