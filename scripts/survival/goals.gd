class_name Goals
extends RefCounted
## Leads the player through a stage, one goal at a time: first food and gear,
## then the three keys, the gate and the last fight.

signal changed
signal finished(text: String)

## text, events that must all have happened ("a|b" = one of them)
const FIRST_STEPS: Array[Array] = [
	["Hunt an animal. The small map shows where they are", ["hunted"]],
	["Stand by the animal and hold E, or tap Cook, to cut the meat", ["got_raw_meat"]],
	["Open the crates at the camp for a shotgun and wood", ["opened"]],
	["Tap Cook: a match and 2 wood light a fire for the meat", ["cooked"]],
	["Eat the cooked meat", ["ate_cooked"]],
	["Drink at the river", ["drank"]],
	["Find a helmet or an armour vest", ["got_helmet|got_vest"]],
]

var index := 0
var list: Array[Array] = []
var _survivor: Survivor
var _had_keys := 0


func follow(survivor: Survivor) -> void:
	_survivor = survivor
	list = FIRST_STEPS.duplicate() if Campaign.stage == 0 else ([] as Array[Array])
	survivor.progress_made.connect(func(_event: String) -> void: _check())
	survivor.inventory.changed.connect(func() -> void:
		var keys := _keys()
		if keys > _had_keys and keys == Gate.KEYS and _gate() and _gate().state == Gate.State.LOCKED:
			finished.emit("You have all 3 keys. Go to the gate in the north")
		_had_keys = keys
		changed.emit())


func _gate() -> Gate:
	return _survivor.world.gate if _survivor else null


func _keys() -> int:
	return _survivor.inventory.count("gate_key")


func is_learning() -> bool:
	return index < list.size() and _keys() == 0 and (_gate() == null or _gate().state == Gate.State.LOCKED)


func text() -> String:
	if is_learning():
		return list[index][0]
	if _gate() == null:
		return "Survive. Hunt, cook and build your camp"
	if _gate().state == Gate.State.LOCKED and _keys() < Gate.KEYS:
		return "Take the gate keys from the leaders of the enemy camps: %d of %d" % [_keys(), Gate.KEYS]
	return _gate().status()


## Where the goal is, for the compass. Vector3.INF = no fixed place.
func place() -> Vector3:
	if _survivor == null:
		return Vector3.INF
	var world := _survivor.world
	if is_learning():
		return world.chests[0].global_position if index == 2 else Vector3.INF
	if _gate() == null:
		return Vector3.INF
	if _gate().state != Gate.State.LOCKED or _keys() >= Gate.KEYS:
		return _gate().global_position
	return world.nearest_key(_survivor.body.global_position)


func _check() -> void:
	while index < list.size() and _is_done(list[index][1]):
		var done: String = list[index][0]
		index += 1
		finished.emit("Done: " + done)
		changed.emit()


func _is_done(events: Array) -> bool:
	for wanted: String in events:
		var any := false
		for option in wanted.split("|"):
			any = any or _survivor.done_events.has(option) or (option.begins_with("got_") and _survivor.inventory.count(option.trim_prefix("got_")) > 0)
		if not any:
			return false
	return true
