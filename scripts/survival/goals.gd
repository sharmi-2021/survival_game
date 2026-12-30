class_name Goals
extends RefCounted
## Leads a new player through the first day, one goal at a time.

signal changed
signal finished(text: String)

## text, events that must all have happened ("a|b" = one of them)
const LIST: Array[Array] = [
	["Open a crate at the camp and take what is inside", ["opened"]],
	["Collect wood, stone and leaves from the ground", ["got_wood", "got_stone", "got_leaves"]],
	["Open your bag and craft an axe or a spear", ["made_stone_axe|made_spear"]],
	["Drink at the river, or fill your flask there", ["drank"]],
	["Craft a campfire and place it", ["placed_campfire"]],
	["Hunt an animal. Walk slowly, because running scares them", ["hunted"]],
	["Cut the meat and cook it at your campfire", ["cooked"]],
	["Find the ranger's rifle in a chest by the lake, down the river", ["got_rifle"]],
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
		if index == 0:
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
