class_name Goals
extends RefCounted
## Leads a new player through the first day, one goal at a time.

signal changed
signal finished(text: String)

## text, events that must all have happened ("a|b" = one of them)
const LIST: Array[Array] = [
	["Hunt an animal. The small map shows where they are", ["hunted"]],
	["Stand by the animal and hold E, or tap Cook, to cut the meat", ["got_raw_meat"]],
	["Open the crates at the camp for a shotgun and wood", ["opened"]],
	["Tap Cook: a match and 2 wood light a fire for the meat", ["cooked"]],
	["Eat the cooked meat", ["ate_cooked"]],
	["Drink at the river", ["drank"]],
	["Find a helmet or an armour vest", ["got_helmet|got_vest"]],
	["Find the sniper rifle in the ranger's chest by the lake", ["got_sniper"]],
]

var index := 0
var _survivor: Survivor


func follow(survivor: Survivor) -> void:
	_survivor = survivor
	survivor.progress_made.connect(func(_event: String) -> void: _check())


func text() -> String:
	return LIST[index][0] if index < LIST.size() else "Survive. Hunt, cook and build your camp"


## Where the goal is, for the compass. Vector3.INF = no fixed place.
func place() -> Vector3:
	if _survivor and index < LIST.size():
		var world := _survivor.world
		if index == 2:
			return world.chests[0].global_position
		if index == LIST.size() - 1:
			return world.chests[2].global_position
	return Vector3.INF


func _check() -> void:
	while index < LIST.size() and _is_done(LIST[index][1]):
		var done := text()
		index += 1
		finished.emit(done)
		changed.emit()


func _is_done(events: Array) -> bool:
	for wanted: String in events:
		var any := false
		for option in wanted.split("|"):
			any = any or _survivor.done_events.has(option) or (option.begins_with("got_") and _survivor.inventory.count(option.trim_prefix("got_")) > 0)
		if not any:
			return false
	return true
