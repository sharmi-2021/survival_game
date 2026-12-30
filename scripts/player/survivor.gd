class_name Survivor
extends Node
## What a player owns and does: bag, belt, item in the hand, eating, crafting,
## building, losing and saving lives. Movement stays in PlayerController.
##
## Every action checks its own rules here, so in multiplayer the server can run
## these functions for a client's request and refuse what isn't allowed.

signal notice(text: String, item: String)
signal held_changed
signal open_requested(chest: SupplyChest, cooking: bool)     ## chest may be null
signal progress_made(event: String)
signal hit_taken(from: Vector3)
signal rested

const BELT_SLOTS := 6

var world: SurvivalWorld
var inventory := Inventory.new()
var belt: Array[String] = ["", "", "", "", "", ""]
var belt_index := 0
var held := ""                        ## Item id in the hand, "" for bare hands.
var crafting: Dictionary = {}         ## The recipe in progress.
var craft_time := 0.0
var done_events: Dictionary[String, int] = {}

var _heat_time := 0.0

@onready var body: PlayerController = get_parent()
@onready var vitals: Vitals = $"../Vitals"
@onready var combat: Combat = $"../Combat"


func _ready() -> void:
	add_to_group(&"survivors")
	inventory.changed.connect(_on_inventory_changed)
	body.landed.connect(func(speed: float) -> void: vitals.fall(speed))
	body.jumped.connect(func() -> void: vitals.spend_stamina(Vitals.JUMP_COST))
	var input: PlayerInput = $"../Input"        # the parent is not ready yet
	input.belt_pressed.connect(select_belt)
	input.belt_step.connect(cycle_belt)
	vitals.hurt.connect(_on_hurt)
	vitals.collapsed.connect(_on_collapsed)


func _physics_process(delta: float) -> void:
	if world == null:
		return
	var at := body.global_position
	var warm := held == "torch" or world.fire_distance(at) < Campfire.WARM_RANGE
	vitals.tick(delta, {"running": body.is_running(), "water_depth": body.water_depth, "warm": warm})
	_tick_craft(delta)


## How far animals notice this player, as a share of their hearing range.
func noise() -> float:
	var speed := body.horizontal_speed()
	if speed < 0.4:
		return 0.45
	return 0.75 if speed < 3.0 else 1.25


func note(event: String) -> void:
	done_events[event] = done_events.get(event, 0) + 1
	progress_made.emit(event)


# --- Bag and belt --------------------------------------------------------------------

## Takes items into the bag. Returns how many fitted.
func collect(id: String, amount: int) -> int:
	var added := inventory.add(id, amount)
	if added > 0:
		notice.emit("+%d %s" % [added, ItemDb.title(id)], id)
		world.play("pickup", body.global_position, -8.0)
		_offer_to_belt(id)
		note("got_" + id)
	if added < amount:
		notice.emit("Your bag is full" if inventory.slots.size() >= inventory.max_slots else "Too heavy to carry more", "")
	return added


func _offer_to_belt(id: String) -> void:
	var kind: String = ItemDb.ITEMS[id]["kind"]
	if belt.has(id) or not kind in ["tool", "weapon"]:
		return
	var free := belt.find("")
	if free >= 0:
		set_belt(free, id)


func set_belt(slot: int, id: String) -> void:
	var before := belt.find(id)
	if before >= 0:
		belt[before] = belt[slot]
	belt[slot] = id
	_refresh_held()
	held_changed.emit()


func select_belt(slot: int) -> void:
	if vitals.is_down or combat.is_busy():
		return
	if slot == belt_index and held != "":
		hold("")                       # the same key again puts the item away
		return
	belt_index = slot
	hold(belt[slot])


func cycle_belt(step: int) -> void:
	for i in range(1, BELT_SLOTS + 1):
		var slot := posmod(belt_index + step * i, BELT_SLOTS)
		if belt[slot] != "" and belt[slot] != held:
			belt_index = slot
			hold(belt[slot])
			return


func hold(id: String) -> void:
	if id != "" and (inventory.count(id) == 0 or not ItemDb.is_holdable(id)):
		id = ""
	if id == held:
		return
	combat.cancel()
	held = id
	body.visual.set_held(id)
	held_changed.emit()


func has_blade() -> bool:
	for slot in inventory.slots:
		if ItemDb.ITEMS[slot["id"]].get("blade", false):
			return true
	return false


func _on_inventory_changed() -> void:
	for i in BELT_SLOTS:
		if belt[i] != "" and inventory.count(belt[i]) == 0:
			belt[i] = ""
	_refresh_held()
	held_changed.emit()


func _refresh_held() -> void:
	if held != "" and inventory.count(held) == 0:
		hold("")


func drop(id: String, amount: int) -> void:
	amount = mini(amount, inventory.count(id))
	if amount > 0 and inventory.remove(id, amount):
		world.drop(id, amount, body.global_position + body.facing() * 0.9)
		world.play("place", body.global_position, -12.0)


# --- Eating, resting ---------------------------------------------------------------

func eat(id: String) -> bool:
	if vitals.is_down or not ItemDb.is_eatable(id) or not inventory.remove(id):
		return false
	var item := ItemDb.get_item(id)
	vitals.consume(item)
	if item.has("leaves"):
		inventory.add(item["leaves"])
	body.visual.play_action("eat")
	world.play("drink" if float(item.get("thirst", 0.0)) > float(item.get("hunger", 0.0)) else "eat", body.global_position, -4.0)
	var gains: Array[String] = []
	for what: String in ["hunger", "thirst", "health"]:
		if float(item.get(what, 0.0)) != 0.0:
			gains.append("%+d %s" % [int(item[what]), {"hunger": "food", "thirst": "water", "health": "health"}[what]])
	notice.emit("%s: %s" % [item["name"], ", ".join(gains)], id)
	note("ate")
	if id.begins_with("cooked"):
		note("ate_cooked")
	return true


## Straight from the river.
func drink_from_river() -> void:
	vitals.thirst = minf(100.0, vitals.thirst + 22.0)
	world.play("drink", body.global_position, -4.0)
	note("drank")
	if randf() < 0.3:
		vitals.damage(7.0, "bad water")
		notice.emit("The water made you ill. Boil it on a fire first", "")
	else:
		notice.emit("+22 water", "flask_river")


func fill_flask() -> void:
	if inventory.remove("flask_empty"):
		inventory.add("flask_river")
		world.play("splash", body.global_position, -10.0)
		notice.emit("Filled a flask. Boil it on a fire", "flask_river")
		note("drank")


func rest() -> void:
	vitals.rest()
	note("rested")
	rested.emit()


# --- Crafting and building -----------------------------------------------------------

## "" when it can be made now, or the reason why not.
func why_not_craft(recipe: Dictionary) -> String:
	if not inventory.has_all(recipe["needs"]):
		return "Missing materials"
	if Recipes.needs_fire(recipe) and world.fire_distance(body.global_position) > Campfire.COOK_RANGE:
		return "Needs a burning campfire"
	return ""


func start_craft(recipe: Dictionary) -> bool:
	if vitals.is_down or not crafting.is_empty() or why_not_craft(recipe) != "":
		return false
	crafting = recipe
	craft_time = 0.0
	world.play("fire" if Recipes.needs_fire(recipe) else "craft", body.global_position, -5.0)
	return true


func craft_progress() -> float:
	return 0.0 if crafting.is_empty() else clampf(craft_time / float(crafting["seconds"]), 0.0, 1.0)


func _tick_craft(delta: float) -> void:
	if crafting.is_empty():
		return
	craft_time += delta
	if craft_time < float(crafting["seconds"]):
		return
	var recipe := crafting
	crafting = {}
	if why_not_craft(recipe) != "":
		return
	var id: String = recipe["makes"]
	var needs: Dictionary = recipe["needs"]
	for need: String in needs:
		inventory.remove(need, needs[need])
	var added := inventory.add(id, recipe["count"])
	if added < int(recipe["count"]):
		world.drop(id, int(recipe["count"]) - added, body.global_position + body.facing() * 0.9)
	_offer_to_belt(id)
	notice.emit("Made %s" % ItemDb.title(id).to_lower(), id)
	note("made_" + id)
	if Recipes.needs_fire(recipe):
		note("cooked")


func place(id: String) -> bool:
	if vitals.is_down or ItemDb.ITEMS[id]["kind"] != "camp" or inventory.count(id) == 0:
		return false
	var ahead := body.facing()
	var at := body.global_position + ahead * (2.6 if id == "shelter" else 1.5)
	var problem := world.why_not_here(at)
	if problem != "":
		notice.emit(problem, "")
		return false
	inventory.remove(id)
	world.build(id, at, atan2(ahead.x, ahead.z) + (PI if id == "shelter" else 0.0))
	world.play("place", at)
	body.visual.play_action("gather")
	note("placed_" + id)
	return true


# --- Danger ------------------------------------------------------------------------

func take_hit(amount: float, cause: String, from: Vector3) -> void:
	hit_taken.emit(from)
	vitals.damage(amount, cause)


func _on_hurt(amount: float, _cause: String) -> void:
	if amount > 2.0:
		world.play("hurt", body.global_position, -3.0)


func _on_collapsed(_cause: String) -> void:
	combat.cancel()
	crafting = {}
	body.input.enabled = false


func stand_up() -> bool:
	if not vitals.stand_up():
		return false
	body.input.enabled = true
	return true
