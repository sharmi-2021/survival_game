class_name Inventory
extends RefCounted
## A bag, box or chest: slots of stacked items, with a slot and a weight limit.

signal changed

const BAG_SLOTS := 24
const BAG_WEIGHT := 30.0

var max_slots := BAG_SLOTS
var max_weight := BAG_WEIGHT
var slots: Array[Dictionary] = []      ## Each is {"id": String, "count": int}.


func _init(slot_limit := BAG_SLOTS, weight_limit := BAG_WEIGHT) -> void:
	max_slots = slot_limit
	max_weight = weight_limit


func count(id: String) -> int:
	var total := 0
	for slot in slots:
		if slot["id"] == id:
			total += slot["count"]
	return total


func weight() -> float:
	var total := 0.0
	for slot in slots:
		total += float(ItemDb.ITEMS[slot["id"]]["weight"]) * slot["count"]
	return total


func is_empty() -> bool:
	return slots.is_empty()


## How many of `id` still fit, by weight and by slots.
func room_for(id: String) -> int:
	var item: Dictionary = ItemDb.ITEMS[id]
	var by_weight := floori((max_weight - weight()) / float(item["weight"]) + 0.001)
	var by_slots := (max_slots - slots.size()) * int(item["stack"])
	for slot in slots:
		if slot["id"] == id:
			by_slots += int(item["stack"]) - int(slot["count"])
	return maxi(0, mini(by_weight, by_slots))


## Adds what fits and returns how many were added.
func add(id: String, amount := 1) -> int:
	if not ItemDb.ITEMS.has(id) or amount <= 0:
		return 0
	var added := mini(amount, room_for(id))
	var left := added
	var stack: int = ItemDb.ITEMS[id]["stack"]
	for slot in slots:
		if left > 0 and slot["id"] == id:
			var put := mini(left, stack - int(slot["count"]))
			slot["count"] += put
			left -= put
	while left > 0:
		var put := mini(left, stack)
		slots.append({"id": id, "count": put})
		left -= put
	if added > 0:
		changed.emit()
	return added


## Removes all of `amount`, or nothing. Returns whether it worked.
func remove(id: String, amount := 1) -> bool:
	if amount <= 0 or count(id) < amount:
		return false
	var left := amount
	for i in range(slots.size() - 1, -1, -1):
		if slots[i]["id"] == id and left > 0:
			var take := mini(left, slots[i]["count"])
			slots[i]["count"] -= take
			left -= take
			if slots[i]["count"] == 0:
				slots.remove_at(i)
	changed.emit()
	return true


func has_all(needs: Dictionary) -> bool:
	for id: String in needs:
		if count(id) < needs[id]:
			return false
	return true


## Moves up to `amount` into another inventory and returns how many moved.
func move_to(other: Inventory, id: String, amount: int) -> int:
	var moved := mini(mini(amount, count(id)), other.room_for(id))
	if moved > 0 and remove(id, moved):
		other.add(id, moved)
	return moved


func to_array() -> Array:
	return slots.duplicate(true)


## Ignores unknown items and impossible counts, so a damaged save can't break the bag.
func from_array(data: Array) -> void:
	slots.clear()
	for entry: Variant in data:
		if entry is Dictionary and entry.get("id") is String:
			add(entry["id"], int(entry.get("count", 0)))
	changed.emit()
