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
signal helped_up(by: String)           ## A friend ended the emergency.

const BELT_SLOTS := 6

var world: SurvivalWorld
var inventory := Inventory.new()
var belt: Array[String] = ["", "", "", "", "", ""]
var belt_index := 0
var held := ""                        ## Item id in the hand, "" for bare hands.
var crafting: Dictionary = {}         ## The recipe in progress.
var craft_time := 0.0
var done_events: Dictionary[String, int] = {}
var mags: Dictionary[String, int] = {}    ## Shots in the magazine of each gun.
var worn: Dictionary[String, String] = {}  ## Place on the body -> equipment.
var light_on := false                 ## Flashlight.
var hidden_left := 0.0                ## Seconds in which enemies leave this survivor alone.

var _next_wall := 0.0
var _place_next := false              ## Put the campfire down as soon as it is made.
var _cook_all := false                ## Go on until nothing raw is left.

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
	input.quick_pressed.connect(quick)
	input.light_pressed.connect(switch_light)
	vitals.hurt.connect(_on_hurt)
	vitals.collapsed.connect(_on_collapsed)


func _physics_process(delta: float) -> void:
	if world == null:
		return
	hidden_left = maxf(0.0, hidden_left - delta)
	var at := body.global_position
	var warm := held == "torch" or world.fire_distance(at) < Campfire.WARM_RANGE
	vitals.tick(delta, {"running": body.is_running(), "water_depth": body.water_depth, "warm": warm, "air": air_temperature()})
	_tick_craft(delta)


## The air around the player. Clothes and armour keep a little warmth.
func air_temperature() -> float:
	if world.cycle == null:
		return Vitals.NORMAL_TEMPERATURE
	return world.cycle.air_temperature() - float(Campaign.info()["cold"]) + (0.4 if worn.has("body") else 0.0)


## Everything that goes along to the next stage or into a save.
func to_dictionary() -> Dictionary:
	return {"items": inventory.slots.duplicate(true), "belt": belt.duplicate(), "mags": mags.duplicate(), "worn": worn.duplicate(), "vitals": vitals.to_dictionary()}


func from_dictionary(data: Dictionary) -> void:
	for place: String in data.get("worn", {}):
		if ItemDb.ITEMS.has(data["worn"][place]):
			worn[place] = data["worn"][place]
			_apply_worn(place)
	for slot: Dictionary in data.get("items", []):
		if ItemDb.ITEMS.has(slot.get("id", "")):
			inventory.add(slot["id"], int(slot.get("count", 1)))
	for gun: String in data.get("mags", {}):
		mags[gun] = int(data["mags"][gun])
	for i in mini(BELT_SLOTS, (data.get("belt", []) as Array).size()):
		var id: String = data["belt"][i]
		belt[i] = id if id == "" or inventory.count(id) > 0 else ""
	vitals.lives = clampi(int(data.get("vitals", {}).get("lives", 0)), Vitals.START_LIVES, Vitals.MAX_LIVES)
	for i in BELT_SLOTS:
		if belt[i] != "":
			belt_index = i
			hold(belt[i])
			break
	held_changed.emit()


## How far animals notice this player, as a share of their hearing range.
func noise() -> float:
	var speed := body.horizontal_speed()
	var low: float = [1.0, 0.6, 0.4][body.stance]
	if speed < 0.4:
		return 0.45 * low
	return 0.75 * low if speed < 3.0 else 1.25


## How far away enemies can see this player, as a share of their sight.
func visibility() -> float:
	var seen: float = [1.0, 0.62, 0.36][body.stance]
	if body.is_running():
		seen *= 1.2
	if world and world.darkness() > 0.3 and (light_on or held == "torch"):
		seen *= 2.2
	return seen


func switch_light() -> void:
	if vitals.is_down:
		return
	light_on = not light_on
	world.play("click", body.global_position, -8.0)
	note("light")


func note(event: String) -> void:
	done_events[event] = done_events.get(event, 0) + 1
	progress_made.emit(event)


# --- Bag and belt --------------------------------------------------------------------

## Takes items into the bag. Returns how many fitted.
func collect(id: String, amount: int) -> int:
	if ItemDb.ITEMS[id]["kind"] == "gear" and not worn.has(ItemDb.ITEMS[id]["wear"]):
		_put_on(id)
		if amount > 1:
			return 1 + collect(id, amount - 1)
		return 1
	var added := inventory.add(id, amount)
	if added > 0:
		notice.emit("+%d %s" % [added, ItemDb.title(id)], id)
		world.play("pickup", body.global_position, -8.0)
		_load_new_gun(id)
		_offer_to_belt(id)
		if ItemDb.is_gun(id) and not combat.is_ranged() and not vitals.is_down:
			belt_index = maxi(belt.find(id), 0)
			hold(id)
		note("got_" + id)
		if id == "gate_key":                   # keys are shared by everybody
			Net.sync.event("key", [])
	if added < amount:
		notice.emit("Your bag is full" if inventory.slots.size() >= inventory.max_slots else "Too heavy to carry more", "")
	return added


## A gun found for the first time has a full magazine.
func _load_new_gun(id: String) -> void:
	if ItemDb.is_gun(id) and not mags.has(id):
		mags[id] = ItemDb.ITEMS[id]["mag"]


## What everyone starts with.
func take_start_kit() -> void:
	for entry: Array in [["pistol", 1], ["light_ammo", 24], ["stone_knife", 1], ["matches", 10], ["wood", 2], ["canned_food", 1], ["energy_drink", 1], ["glow_wall", 3]]:
		inventory.add(entry[0], entry[1])
		_load_new_gun(entry[0])
		_offer_to_belt(entry[0])
	belt_index = 0
	hold("pistol")


# --- Equipment ----------------------------------------------------------------------

func _put_on(id: String) -> void:
	var item := ItemDb.get_item(id)
	worn[item["wear"]] = id
	_apply_worn(item["wear"])
	notice.emit("Wearing: %s" % item["name"].to_lower(), id)
	world.play("place", body.global_position, -8.0)
	note("got_" + id)


## Swaps a piece from the bag with the one on the body.
func wear(id: String) -> void:
	var place: String = ItemDb.get_item(id).get("wear", "")
	if place == "" or not inventory.remove(id):
		return
	var before: String = worn.get(place, "")
	_put_on(id)
	if before != "":
		inventory.add(before)


func take_off(place: String) -> bool:
	if not worn.has(place):
		return false
	var id := worn[place]
	var item := ItemDb.get_item(id)
	var fits := inventory.slots.size() < inventory.max_slots - int(item.get("slots", 0)) \
		and inventory.weight() + float(item["weight"]) <= inventory.max_weight - float(item.get("carry", 0.0))
	if not fits:
		notice.emit("Your bag is too full for that", id)
		return false
	worn.erase(place)
	_apply_worn(place)
	inventory.add(id)
	return true


func _apply_worn(place: String) -> void:
	body.visual.set_worn(place, worn.get(place, ""))
	var pack := ItemDb.get_item(worn.get("back", ""))
	inventory.max_slots = Inventory.BAG_SLOTS + int(pack.get("slots", 0))
	inventory.max_weight = Inventory.BAG_WEIGHT + float(pack.get("carry", 0.0))
	held_changed.emit()


## The share of a hit that equipment takes away.
func armor() -> float:
	var through := 1.0
	for id: String in worn.values():
		through *= 1.0 - float(ItemDb.get_item(id).get("armor", 0.0))
	return 1.0 - through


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


# --- Quick buttons -------------------------------------------------------------------

func quick(what: String) -> void:
	if vitals.is_down or not body.input.enabled:
		return
	match what:
		"reload":
			combat.reload()
		"cook":
			quick_cook()
		"wall":
			throw_wall()
		_:
			quick_use(what)


## The item that fits best: enough, without wasting a big one. "" when there is none.
func best_for(need: String) -> String:
	var missing := 100.0 - float(vitals.get(need))
	var best := ""
	var best_score := INF
	for slot in inventory.slots:
		var item: Dictionary = ItemDb.ITEMS[slot["id"]]
		var gain := float(item.get(need, 0.0))
		var right_kind: bool = item["kind"] == ("medicine" if need == "health" else "food")
		if gain <= 0.0 or not right_kind or float(item.get("health", 0.0)) < 0.0:
			continue
		var score := (missing - gain) if gain <= missing else (gain - missing) * 0.7
		if score < best_score:
			best_score = score
			best = slot["id"]
	return best


## `need` is "hunger", "thirst" or "health".
func quick_use(need: String) -> bool:
	if float(vitals.get(need)) > 98.0:
		notice.emit({"hunger": "You are not hungry", "thirst": "You are not thirsty", "health": "You are healthy"}[need], "")
		return false
	var id := best_for(need)
	if id != "":
		return eat(id)
	var at := body.global_position + body.facing() * 0.8
	if need == "thirst" and (body.water_depth > 0.05 or body.terrain.shore_distance(at.x, at.z) < 0.4):
		drink_from_river()
		return true
	notice.emit({"hunger": "No food. Hunt an animal and cook the meat", "thirst": "No water. Go to the river", "health": "Nothing to heal with. Look for medical kits"}[need], "")
	return false


## One button from raw meat to dinner: makes a fire if there is none, then cooks.
func quick_cook() -> void:
	if not crafting.is_empty() or vitals.is_down:
		return
	var carcass := world.carcass_near(body.global_position)
	if carcass and inventory.count("raw_meat") == 0:       # cut the meat first
		if not has_blade():
			notice.emit("You need a knife, axe or spear to cut meat", "stone_knife")
			return
		body.visual.play_action("gather")
		carcass.use.call(self)
	if world.fire_distance(body.global_position) < Campfire.COOK_RANGE:
		_cook_all = true
		if not _cook_next():
			notice.emit("Nothing to cook. Hunt an animal first", "raw_meat")
	elif inventory.count("campfire") > 0:
		_cook_all = place("campfire") and _cook_next()
	else:
		for recipe in Recipes.all_for("campfire"):       # with matches first
			if start_craft(recipe):
				_place_next = true
				return
		if inventory.count("matches") > 0:
			notice.emit("A fire needs 2 wood and a match. You have %d wood" % inventory.count("wood"), "wood")
		else:
			notice.emit("Find matches, or bring 4 wood and 4 stones. You have %d and %d" % [inventory.count("wood"), inventory.count("stone")], "campfire")


func _cook_next() -> bool:
	if _cook_all:
		for id: String in ["cooked_meat", "cooked_fish", "flask_clean"]:
			if start_craft(Recipes.for_item(id)):
				_cook_all = true
				return true
	_cook_all = false
	return false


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
	_place_next = false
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
		_cook_next()
	elif id == "campfire" and _place_next:
		_place_next = false
		_cook_all = place(id)
		_cook_next()


## Cover between you and what you look at, at once and on any ground.
func throw_wall() -> bool:
	if vitals.is_down or inventory.count("glow_wall") == 0:
		notice.emit("No glow walls left. Craft one from 3 stones and 2 leaves", "glow_wall")
		return false
	if world.time() < _next_wall:
		return false
	var look := body.camera_rig.camera.global_basis.z
	var ahead := -Vector3(look.x, 0.0, look.z).normalized()
	var at := body.global_position + ahead * 1.7
	if body.terrain.shore_distance(at.x, at.z) < -0.6:
		notice.emit("The water is too deep here", "")
		return false
	_next_wall = world.time() + 0.6
	inventory.remove("glow_wall")
	body.face_camera()
	world.build("glow_wall", at, atan2(-ahead.x, -ahead.z))
	world.play("place", at, 3.0, 9.0, 1.4)
	note("placed_glow_wall")
	return true


func place(id: String) -> bool:
	if id == "glow_wall":
		return throw_wall()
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
	if body.is_remote:
		Net.sync.hit_friend(self, amount, cause, from)
		return
	hit_taken.emit(from)
	vitals.damage(amount * (1.0 - armor()), cause)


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
