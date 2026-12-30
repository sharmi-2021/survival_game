class_name Waypoint
extends RefCounted
## The destination the player chose on the map: a spot, a thing or an animal.
## An animal's destination moves with it.

const ARRIVED := 4.0

var title := ""
var icon := ""                        ## Item id, or "".

var _at := Vector3.ZERO
var _animal: WeakRef
var _thing: Interactable


static func to_spot(at: Vector3, title_ := "Destination") -> Waypoint:
	var made := Waypoint.new()
	made._at = at
	made.title = title_
	return made


static func to_animal(animal: Animal) -> Waypoint:
	var made := to_spot(animal.global_position, animal.kind.capitalize())
	made._animal = weakref(animal)
	return made


static func to_thing(thing: Interactable) -> Waypoint:
	var made := to_spot(thing.position, ItemDb.title(thing.item))
	made._thing = thing
	made.icon = thing.item
	return made


func position() -> Vector3:
	if _animal and _animal.get_ref():
		_at = (_animal.get_ref() as Animal).global_position
	return _at


func is_animal() -> bool:
	return _animal != null


## The animal is dead, or somebody took the thing.
func is_gone() -> bool:
	if _animal:
		var animal := _animal.get_ref() as Animal
		return animal == null or animal.is_dead()
	return _thing != null and not _thing.active


func distance_from(at: Vector3) -> float:
	var there := position()
	return Vector2(there.x - at.x, there.z - at.z).length()


func is_reached(at: Vector3) -> bool:
	return _animal == null and distance_from(at) < ARRIVED


# --- Finding things ------------------------------------------------------------------

## The way to the closest `what`: an animal, an item id, "water", "camp", "drop"
## or "chest". Null when there is none.
static func nearest(what: String, survivor: Survivor, camp: Vector3) -> Waypoint:
	var world := survivor.world
	var here := survivor.body.global_position
	match what:
		"camp":
			return to_spot(camp, "Camp")
		"water":
			return to_spot(_shore(world.terrain, here), "Water")
		"gate":
			return to_spot(world.gate.front(), "Gate") if world.gate else null
		"enemy_camp":
			var closest := Vector3.INF
			for outpost in world.outposts:
				if closest == Vector3.INF or outpost.distance_to(here) < closest.distance_to(here):
					closest = outpost
			return to_spot(closest, "Enemy camp") if closest != Vector3.INF else null
	var best: Waypoint = null
	var best_distance := INF
	if Animal.KINDS.has(what):
		for animal in world.wildlife.animals:
			var distance := animal.global_position.distance_to(here)
			if animal.kind == what and not animal.is_dead() and distance < best_distance:
				best_distance = distance
				best = to_animal(animal)
		return best
	for chest in world.chests:
		var fits: bool = chest.content.count(what) > 0 if ItemDb.ITEMS.has(what) else not chest.content.is_empty() and (what == "chest" or chest.is_drop)
		var distance := chest.global_position.distance_to(here)
		if fits and distance < best_distance:
			best_distance = distance
			best = to_spot(chest.global_position, chest.title if not ItemDb.ITEMS.has(what) else "%s in %s" % [ItemDb.title(what), chest.title.to_lower()])
			best.icon = what if ItemDb.ITEMS.has(what) else "storage_box"
	for thing in world._loot:
		var distance := thing.position.distance_to(here)
		if thing.active and thing.item == what and distance < best_distance:
			best_distance = distance
			best = to_thing(thing)
	return best


static func _shore(terrain: ForestTerrain, from: Vector3) -> Vector3:
	var best := from
	var best_distance := INF
	for step in range(-40, 41):
		var z := clampf(from.z + step * 2.0, ForestTerrain.FALL_Z + 6.0, ForestTerrain.LAKE_Z - 4.0)
		for side: float in [-1.0, 1.0]:
			var x := terrain.river_x(z) + side * (terrain.river_half_width(z) + 0.2)
			var distance := Vector2(x - from.x, z - from.z).length()
			if distance < best_distance:
				best_distance = distance
				best = Vector3(x, terrain.height_at(x, z), z)
	return best
