class_name SurvivalWorld
extends Node3D
## Everything the survivor can collect, open, build or hunt in a stage.
##
## Spawning only depends on the world seed. Later the multiplayer server runs
## this node and the clients only show the result.

const CELL := 6.0                     ## Size of one lookup cell for interactables.
const REGROW_SECONDS := 260.0
const VIEW_RANGE := 60.0
## kind: [count near the start, count in the whole forest, smallest and largest amount]
const SPAWNS := {
	"wood": [12, 150, 1, 3],
	"stone": [12, 140, 1, 3],
	"leaves": [10, 120, 2, 5],
	"apple": [6, 70, 1, 2],
	"berries": [4, 46, 3, 6],
	"herb": [3, 44, 1, 2],
}
## [chance, items]. Guns lie next to their ammo.
const LOOT: Array[Array] = [
	[3, {"smg": 1, "light_ammo": 60}],
	[3, {"shotgun": 1, "shell": 12}],
	[2, {"assault_rifle": 1, "medium_ammo": 60}],
	[3, {"ak47": 1, "medium_ammo": 60}],
	[2, {"m4": 1, "medium_ammo": 60}],
	[2, {"mp40": 1, "light_ammo": 64}],
	[1, {"svd": 1, "cartridge": 20}],
	[2, {"double_barrel": 1, "shell": 12}],
	[2, {"matches": 8, "canned_food": 1}],
	[2, {"revolver": 1, "light_ammo": 24}],
	[2, {"rifle": 1, "cartridge": 15}],
	[1, {"sniper": 1, "cartridge": 10}],
	[1, {"machine_gun": 1, "medium_ammo": 80}],
	[2, {"helmet": 1, "bandage": 2}],
	[2, {"vest": 1, "light_ammo": 30}],
	[2, {"big_pack": 1, "canned_food": 1}],
	[3, {"medkit": 1, "energy_drink": 1}],
	[3, {"canned_food": 2, "energy_drink": 1}],
	[3, {"medium_ammo": 60, "shell": 10}],
	[2, {"light_ammo": 60, "cartridge": 10}],
	[4, {"glow_wall": 2, "bandage": 1}],
]
const LOOT_SPOTS := 46
## Always close to the start: [items, distance]
const FIRST_LOOT: Array[Array] = [
	[{"ak47": 1, "medium_ammo": 90}, 11.0],
	[{"helmet": 1, "bandage": 1}, 17.0],
	[{"tent": 1, "canned_food": 1}, 20.0],
	[{"vest": 1, "medkit": 1}, 24.0],
	[{"svd": 1, "cartridge": 20}, 32.0],
	[{"mp40": 1, "light_ammo": 64}, 38.0],
	[{"glow_wall": 3, "matches": 6}, 14.0],
]
const FIRST_DROP := 75.0              ## Seconds until the first supply drop.
const DROP_EVERY := 210.0
const MAX_DROPS := 12
const TREE_WOOD := 8                  ## Wood in one tree before it is stripped.
const HITS_PER_YIELD := 2

var terrain: ForestTerrain
var vegetation: Vegetation
var wildlife: Wildlife
var campfires: Array[Campfire] = []
var walls: Array[GlowWall] = []
var chests: Array[SupplyChest] = []
var enemies: EnemyForce
var cycle: SkyCycle                   ## Time of day and weather. Null in small tests.
var gate: Gate
var outposts: Array[Vector3] = []
var home: Node3D                      ## The newest tent: survivors wake up there.

var _cells: Dictionary[Vector2i, Array] = {}
var _loot: Array[Interactable] = []
var _rng := RandomNumberGenerator.new()
var _regrow: Array[Dictionary] = []      ## {"at": seconds, "do": Callable}
var _clock := 0.0
var _drop_wait := FIRST_DROP
var _drops := 0
var _falling: Array[SupplyDrop] = []
var _harvest: Dictionary[String, int] = {}  ## Hits per tree or rock.
# for playing together: what has the same id on every device
var _things: Dictionary[String, Interactable] = {}
var _boxes: Dictionary[String, SupplyChest] = {}
var _fires: Dictionary[String, Campfire] = {}
var _walls: Dictionary[String, GlowWall] = {}
var _waiting: Dictionary[String, Dictionary] = {}    ## Contents of chests that have not landed yet.
var _seeding := true                  ## While the stage is laid out, ids count up.
var _seeded := 0
var _nid := 0


func setup(terrain_: ForestTerrain, vegetation_: Vegetation, world_seed: int) -> void:
	terrain = terrain_
	vegetation = vegetation_
	_rng.seed = world_seed * 17 + 3
	wildlife = Wildlife.new()
	wildlife.name = "Wildlife"
	wildlife.world = self
	add_child(wildlife)
	enemies = EnemyForce.new()
	enemies.name = "Enemies"
	enemies.world = self
	add_child(enemies)


## Coroutine. `start` is where players begin; the first resources lie around it.
func populate(start: Vector3, camp: Vector3, outposts_: Array[Vector3], gate_at: Vector3) -> void:
	outposts = outposts_
	for kind: String in SPAWNS:
		var plan: Array = SPAWNS[kind]
		for i in int(plan[0]) + int(plan[1]):
			if i % 12 == 0:
				await Pace.breathe()
			var near := i < int(plan[0])
			for attempt in 12:
				var at := Vector3(_rng.randf_range(-125.0, 125.0), 0.0, _rng.randf_range(-125.0, 125.0))
				if near:
					var angle := _rng.randf() * TAU
					var distance := _rng.randf_range(6.0, 30.0)
					at = start + Vector3(cos(angle), 0.0, sin(angle)) * distance
				if is_free(at, 1.2 if kind != "stone" else 0.3) and Vector2(at.x - camp.x, at.z - camp.z).length() > 4.2:
					_place_resource(kind, ground(at), _rng.randi_range(plan[2], plan[3]), true)
					break
	_place_chests(camp)
	await _place_loot(start, camp)
	await wildlife.populate(start)
	gate = Gate.new()
	gate.world = self
	gate.position = ground(gate_at)
	gate.rotation.y = PI                    # looks south, towards the players
	add_child(gate)
	await enemies.populate(start, outposts)
	_seeding = false


## A new id for something that everybody has to know.
func new_id() -> String:
	if _seeding:
		_seeded += 1
		return "s%d" % _seeded
	return Net.sync.new_id()


func new_nid() -> int:
	_nid = _nid % 65000 + 1
	return _nid


# --- What other players did (called by WorldSync) ----------------------------------------

func set_left(id: String, left: int) -> void:
	if _things.has(id):
		_things[id].set_left.call(left)


func place_drop(id: String, item: String, amount: int, at: Vector3, loot: bool) -> void:
	if not _things.has(id):
		_place_resource(item, ground(at) + Vector3.UP * 0.02, clampi(amount, 1, 999), false, loot, id)


func set_chest(id: String, content: Dictionary) -> void:
	if _boxes.has(id):
		_boxes[id].show_content(content)
	else:
		_waiting[id] = content


func set_fuel(id: String, fuel: float) -> void:
	if _fires.has(id):
		_fires[id].set_fuel(fuel)


# --- Night and weather -----------------------------------------------------------------

func is_night() -> bool:
	return cycle != null and cycle.is_night()


func darkness() -> float:
	return cycle.darkness() if cycle else 0.0


func sight() -> float:
	return cycle.sight() if cycle else 1.0


func rain() -> float:
	return cycle.rain if cycle else 0.0


## Everything that gives light at night.
func lamp_places() -> Array[Vector3]:
	var places: Array[Vector3] = []
	for fire in campfires:
		if fire.is_burning():
			places.append(fire.global_position + Vector3.UP * 0.7)
	if gate and gate.state != Gate.State.LOCKED:
		places.append(gate.front() - gate.global_basis.z * 2.0 + Vector3.UP * 3.6)
	return places


## Every gate key that nobody took yet: on the ground, or with the leader of an enemy camp.
func key_places() -> Array[Vector3]:
	var places: Array[Vector3] = []
	for thing in _loot:
		if thing.active and thing.item == "gate_key":
			places.append(thing.position)
	for enemy in enemies.enemies:
		if enemy.key_holder and not enemy.is_dead():
			places.append(enemy.home)
	return places


func nearest_key(from: Vector3) -> Vector3:
	var best := Vector3.INF
	for place in key_places():
		if best == Vector3.INF or place.distance_to(from) < best.distance_to(from):
			best = place
	return best


## Everyone sleeps until the morning.
func sleep() -> void:
	if cycle:
		cycle.skip_to(6.7)
		cycle.set_weather(SkyCycle.Weather.CLEAR)


## Shows a line on every player's screen.
func tell(text: String, item: String) -> void:
	if Net.is_active():
		Net.sync.tell_all(text, item)
		return
	for survivor: Survivor in wildlife.survivors():
		survivor.notice.emit(text, item)


## The first animal or enemy on a ray: {"animal", "distance", "head"}, or empty.
func ray_hit(from: Vector3, direction: Vector3, reach: float, thickness := 0.0) -> Dictionary:
	var hit := wildlife.ray_hit(from, direction, reach, thickness)
	var enemy := enemies.ray_hit(from, direction, float(hit["distance"]) if not hit.is_empty() else reach, thickness)
	return hit if enemy.is_empty() else enemy


func loud_noise(at: Vector3, reach: float) -> void:
	if Net.is_client():
		Net.sync.noise(at, reach)
		return
	wildlife.loud_noise(at, reach)
	enemies.loud_noise(at, reach * 0.85)


## Something that only stands there and stops bullets.
func scenery(mesh_name: String, at: Vector3, turn: float, block_size: Vector3, block_center: Vector3) -> void:
	var node := MeshInstance3D.new()
	node.mesh = ItemDb.mesh(mesh_name)
	node.position = ground(at)
	node.rotation.y = turn
	node.visibility_range_end = 130.0
	add_child(node)
	block(node, block_size, block_center)


func ground(at: Vector3) -> Vector3:
	return Vector3(at.x, terrain.height_at(at.x, at.z), at.z)


## Dry, walkable and not inside a trunk.
func is_free(at: Vector3, shore := 1.2, flatness := 0.80) -> bool:
	return terrain.shore_distance(at.x, at.z) > shore and terrain.normal_at(at.x, at.z).y > flatness \
		and vegetation.nearest_tree(at, 0.9) < 0


## Guns, equipment and supplies that lie around, for the small map.
func loot_near(at: Vector3, radius: float) -> Array[Interactable]:
	var found: Array[Interactable] = []
	for thing in _loot:
		if thing.active and thing.position.distance_to(at) < radius:
			found.append(thing)
	return found


# --- Things to use --------------------------------------------------------------

func register(thing: Interactable) -> Interactable:
	var key := _cell(thing.position)
	if not _cells.has(key):
		_cells[key] = []
	_cells[key].append(thing)
	if thing.loot:
		_loot.append(thing)
	if thing.id != "":
		_things[thing.id] = thing
	return thing


func unregister(thing: Interactable) -> void:
	thing.active = false
	_loot.erase(thing)
	_things.erase(thing.id)
	var key := _cell(thing.position)
	if _cells.has(key):
		_cells[key].erase(thing)


## Each thing's functions refer back to it, so let go of them when the stage closes.
func _exit_tree() -> void:
	for cell: Array in _cells.values():
		for thing: Interactable in cell:
			thing.prompt = Callable()
			thing.use = Callable()
			thing.set_left = Callable()
	_cells.clear()
	_loot.clear()
	_things.clear()
	_regrow.clear()


func _cell(at: Vector3) -> Vector2i:
	return Vector2i(floori(at.x / CELL), floori(at.z / CELL))


## The thing in reach that lies closest to where the player looks.
func best_target(survivor: Survivor, eye_direction: Vector3) -> Interactable:
	var from := survivor.body.global_position
	var flat := Vector3(eye_direction.x, 0.0, eye_direction.z).normalized()
	var best: Interactable = null
	var best_score := INF
	var home := _cell(from)
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			for thing: Interactable in _cells.get(home + Vector2i(dx, dz), []):
				var to := thing.position - from
				if not thing.active or absf(to.y) > 2.2:
					continue
				to.y = 0.0
				var distance := to.length()
				if distance > thing.reach:
					continue
				var score := distance - 1.3 * to.normalized().dot(flat)
				if score < best_score and thing.prompt.call(survivor) != "":
					best_score = score
					best = thing
	return best


## Everything usable within `radius` (at most two cells), for the markers on screen.
func nearby(at: Vector3, radius: float) -> Array[Interactable]:
	var found: Array[Interactable] = []
	var home := _cell(at)
	for dx in range(-2, 3):
		for dz in range(-2, 3):
			for thing: Interactable in _cells.get(home + Vector2i(dx, dz), []):
				if thing.active and thing.position.distance_to(at) < radius:
					found.append(thing)
	return found


## A dead animal that still has meat, or null.
func carcass_near(at: Vector3, radius := 3.6) -> Interactable:
	for thing in nearby(at, radius):
		if thing.item == "raw_meat" and thing.reach > 2.0:
			return thing
	return null


func _place_loot(start: Vector3, camp: Vector3) -> void:
	for i in FIRST_LOOT.size() + LOOT_SPOTS:
		if i % 6 == 0:
			await Pace.breathe()
		var items: Dictionary = {}
		var at := Vector3.ZERO
		for attempt in 30:
			at = Vector3(_rng.randf_range(-118.0, 118.0), 0.0, _rng.randf_range(-118.0, 118.0))
			if i < FIRST_LOOT.size():
				var angle := _rng.randf() * TAU
				at = start + Vector3(cos(angle), 0.0, sin(angle)) * float(FIRST_LOOT[i][1])
			if is_free(at, 2.0, 0.9) and Vector2(at.x - camp.x, at.z - camp.z).length() > 5.0:
				break
		if i < FIRST_LOOT.size():
			items = FIRST_LOOT[i][0]
		else:
			items = LOOT[_rng.rand_weighted(PackedFloat32Array(LOOT.map(func(entry: Array) -> float: return entry[0])))][1]
		var turn := _rng.randf() * TAU
		for id: String in items:
			var spot := ground(at + Vector3(cos(turn), 0.0, sin(turn)) * 0.42)
			turn += TAU / items.size()
			_place_resource(id, spot, items[id], true, true)


# --- Resources ------------------------------------------------------------------

func _place_resource(kind: String, at: Vector3, amount: int, regrows: bool, loot := false, id := "") -> void:
	var node := MeshInstance3D.new()
	node.position = at
	node.rotation.y = _rng.randf() * TAU
	node.visibility_range_end = VIEW_RANGE
	var fruit: MeshInstance3D = node         # the part that disappears when picked
	if kind == "berries" and regrows:
		node.mesh = ForestKit.mesh("bush")
		fruit = MeshInstance3D.new()
		fruit.mesh = ItemDb.mesh("berry_sprig")
		fruit.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		fruit.visibility_range_end = VIEW_RANGE * 0.6
		node.add_child(fruit)
	else:
		node.mesh = ItemDb.mesh(kind)
		node.basis = _align(terrain.normal_at(at.x, at.z), node.rotation.y)
		if kind == "wood":
			node.scale *= 1.25
		elif ItemDb.ITEMS[kind]["kind"] == "weapon":      # lies on its side
			node.basis *= Basis(Vector3.FORWARD, PI * 0.5)
			node.position.y += 0.05
		elif kind in ["tent", "glow_wall"]:              # packed up small
			node.scale *= 0.26
		elif kind == "helmet":
			node.position.y += 0.06
		elif kind == "vest":
			node.position.y += 0.19
		if loot:
			node.scale *= 1.15
	add_child(node)
	# lambdas copy plain variables, so what changes lives in a dictionary
	var state := {"left": amount}
	var picks := kind in ["berries", "herb"]
	var label := "%s %s" % ["Pick" if picks else "Take", ItemDb.title(kind).to_lower()]
	var thing := Interactable.new(at, func(_s: Survivor) -> String: return label, Callable(), 0.45 if picks else 0.25, 2.1 if kind == "berries" else 1.9)
	thing.id = id if id != "" else new_id()
	thing.set_left = func(left: int) -> void:
		state["left"] = left
		if left > 0 or not thing.active:
			return
		if not regrows:
			unregister(thing)
			node.queue_free()
			return
		thing.active = false
		fruit.hide()
		later(REGROW_SECONDS, func() -> void:
			state["left"] = amount
			Net.sync.grown(thing.id)
			thing.active = true
			fruit.show())
	thing.use = func(s: Survivor) -> void:
		var took := s.collect(kind, state["left"])
		if took > 0:
			var left: int = int(state["left"]) - took
			Net.sync.event("left", [thing.id, left])
			thing.set_left.call(left)
	thing.item = kind
	thing.state = state
	thing.loot = loot
	register(thing)


## Puts an item on the ground, for example when the player drops it.
## `loot` things are marked on the screen and the maps.
func drop(id: String, amount: int, at: Vector3, loot := false) -> void:
	var made := new_id()
	Net.sync.event("drop", [made, id, amount, at, loot])
	_place_resource(id, ground(at) + Vector3.UP * 0.02, amount, false, loot, made)


func later(seconds: float, action: Callable) -> void:
	_regrow.append({"at": _clock + seconds, "do": action})


func _physics_process(delta: float) -> void:
	_clock += delta
	_drop_wait -= delta
	if not Net.is_client() and _drop_wait <= 0.0 and _drops + _falling.size() < MAX_DROPS:
		_drop_wait = DROP_EVERY
		start_drop()
	for i in range(_regrow.size() - 1, -1, -1):
		if _clock >= _regrow[i]["at"]:
			var action: Callable = _regrow[i]["do"]
			_regrow.remove_at(i)
			action.call()


# --- Supply drops -------------------------------------------------------------------

## A place on dry, open ground, not too close and not too far from the players.
func start_drop() -> SupplyDrop:
	var around := Vector3.ZERO
	var players: Array = wildlife.survivors().filter(func(s: Survivor) -> bool: return s.world == self)
	if not players.is_empty():
		around = (players.pick_random() as Survivor).body.global_position
	var at := around
	for attempt in 40:
		var angle := randf() * TAU
		at = around + Vector3(cos(angle), 0.0, sin(angle)) * randf_range(35.0, 80.0)
		if maxf(absf(at.x), absf(at.z)) < 112.0 and why_not_here(at) == "" and vegetation.nearest_tree(at, 2.6) < 0:
			break
	var index := _drops + _falling.size()
	Net.sync.event("supply", ["supply%d" % index, at, index])
	return make_drop(at, index)


func make_drop(at: Vector3, index: int) -> SupplyDrop:
	var drop := SupplyDrop.new()
	drop.world = self
	drop.index = index
	drop.landing = ground(at)
	add_child(drop)
	_falling.append(drop)
	for survivor: Survivor in wildlife.survivors():
		survivor.notice.emit("A supply drop is coming down. Look at the map", "storage_box")
	return drop


func land_drop(drop: SupplyDrop) -> void:
	_falling.erase(drop)
	drop.queue_free()
	_chest(drop.landing, "Supply drop", "storage_box", SupplyDrop.CONTENTS[drop.index % SupplyDrop.CONTENTS.size()], "supply%d" % drop.index)
	chests.back().is_drop = true
	_drops += 1
	play("place", drop.landing, 4.0, 14.0, 0.7)
	puff(drop.landing + Vector3.UP * 0.3, Color(0.85, 0.42, 0.12, 0.7), 22, 3.4, 0.6)


func falling_drops() -> Array[Vector3]:
	var places: Array[Vector3] = []
	for drop in _falling:
		places.append(drop.landing)
	return places


func _align(normal: Vector3, turn: float) -> Basis:
	var side := normal.cross(Vector3.BACK).normalized()
	return Basis(side, normal, side.cross(normal)).orthonormalized() * Basis(Vector3.UP, turn)


# --- Trees and rocks --------------------------------------------------------------

## A tool hit a trunk or rock. Returns the item it gave, or "".
func harvest(collider: Object, shape: int, tool: Dictionary) -> String:
	var body := collider as Node
	if body == null or not tool.has("chops") or not body.name in [&"Trunks", &"Rocks"]:
		return ""
	var gives := "wood" if body.name == &"Trunks" else "stone"
	var key := "%s%d" % [body.name, shape]
	var hits: int = _harvest.get(key, 0) + 1
	if hits > TREE_WOOD * HITS_PER_YIELD:
		return "stripped"
	_harvest[key] = hits
	if hits == TREE_WOOD * HITS_PER_YIELD:
		later(REGROW_SECONDS * 2.0, func() -> void: _harvest.erase(key))
	return gives if hits % HITS_PER_YIELD == 0 else ""


# --- Building -----------------------------------------------------------------------

## Returns "" when `kind` can stand here, or the reason why not.
func why_not_here(at: Vector3) -> String:
	if terrain.shore_distance(at.x, at.z) < 1.6:
		return "Too close to the water"
	if terrain.normal_at(at.x, at.z).y < 0.90:
		return "The ground is too steep"
	if vegetation.nearest_tree(at, 1.3) >= 0:
		return "A tree is in the way"
	return ""


func build(kind: String, at: Vector3, turn: float, id := "") -> Node3D:
	if id == "":
		id = new_id()
		Net.sync.event("build", [id, kind, at, turn])
	var node: Node3D
	match kind:
		"campfire":
			node = Campfire.new()
			campfires.append(node)
			_fires[id] = node
			(node as Campfire).id = id
			node.tree_exited.connect(func() -> void: campfires.erase(node))
		"shelter":
			node = BuiltShelter.new()
		"tent":
			node = BuiltTent.new()
		"glow_wall":
			var wall := GlowWall.new()
			wall.id = id
			_walls[id] = wall
			wall.tree_exited.connect(func() -> void: _walls.erase(id))
			node = wall
		"storage_box":
			node = SupplyChest.new()
			node.mesh_name = "storage_box"
			node.title = "Storage box"
			_add_box(node as SupplyChest, id)
	node.set("world", self)
	node.position = ground(at)
	node.rotation.y = turn
	add_child(node)
	return node


## Seconds this stage has been running.
func time() -> float:
	return _clock


func set_wall(id: String, left: float) -> void:
	if _walls.has(id):
		_walls[id].show_health(left)


## For animals and bandits, who move without physics.
func keep_out(at: Vector3, radius: float) -> Vector3:
	for wall in walls:
		if wall.global_position.distance_squared_to(at) < 9.0:
			at = wall.keep_out(at, radius)
	return at


func is_walled(at: Vector3, radius: float) -> bool:
	return not walls.is_empty() and not keep_out(at, radius).is_equal_approx(at)


## Distance to the nearest burning fire, or INF.
func fire_distance(at: Vector3) -> float:
	var best := INF
	for fire in campfires:
		if fire.is_burning():
			best = minf(best, fire.global_position.distance_to(at))
	return best


func _place_chests(camp: Vector3) -> void:
	_chest(camp + Vector3(-2.7, 0.0, 0.9), "Camp crate", "", {"shotgun": 1, "shell": 18, "medkit": 1, "flask_empty": 1, "berries": 4, "rope": 2})
	_chest(camp + Vector3(-3.4, 0.0, -0.1), "Camp crate", "", {"helmet": 1, "wood": 4, "stone": 4, "leaves": 6, "apple": 3})
	_chest(ranger_spot(), "Ranger's chest", "storage_box", {"sniper": 1, "cartridge": 20, "vest": 1, "bandage": 1, "cooked_meat": 1})
	_chest(_dry_spot(outposts[0] + Vector3(2.6, 0.0, 2.6)), "Bandits' chest", "storage_box", {"machine_gun": 1, "medium_ammo": 120, "rope": 3, "flask_empty": 1})
	_chest(_dry_spot(outposts[1] + Vector3(2.6, 0.0, 2.6)), "Bandits' chest", "storage_box", {"assault_rifle": 1, "medium_ammo": 60, "big_pack": 1, "bandage": 2})
	_chest(_dry_spot(Vector3(34.0, 0.0, -104.0)), "Old chest", "storage_box", {"rifle": 1, "cartridge": 20, "medkit": 1, "energy_drink": 2})


## In the bandits' camp by the lake.
func ranger_spot() -> Vector3:
	return _dry_spot(outposts[2] + Vector3(-2.6, 0.0, 2.6))


func _dry_spot(near: Vector3) -> Vector3:
	for ring in 24:
		for i in 10:
			var angle := i * TAU / 10.0 + ring
			var at := near + Vector3(cos(angle), 0.0, sin(angle)) * ring * 0.9
			if why_not_here(at) == "" and terrain.shore_distance(at.x, at.z) > 3.0:
				return at
	return near


func _chest(at: Vector3, title: String, mesh_name: String, content: Dictionary, id := "") -> void:
	var chest := SupplyChest.new()
	chest.world = self
	chest.title = title
	chest.mesh_name = mesh_name
	chest.position = ground(at)
	chest.rotation.y = _rng.randf() * TAU
	for item: String in content:
		chest.content.add(item, content[item])
	_add_box(chest, id if id != "" else new_id())
	add_child(chest)
	chests.append(chest)


func _add_box(chest: SupplyChest, id: String) -> void:
	chest.id = id
	_boxes[id] = chest
	if _waiting.has(id):
		chest.show_content(_waiting[id])
		_waiting.erase(id)


# --- Small effects ---------------------------------------------------------------

## A short puff of dust, chips or water.
func puff(at: Vector3, color: Color, amount := 10, speed := 1.8, size := 0.10) -> void:
	var dust := CPUParticles3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * size
	quad.material = Materials.soft_particle()
	dust.mesh = quad
	dust.color = color
	dust.amount = amount
	dust.lifetime = 0.7
	dust.explosiveness = 0.95
	dust.one_shot = true
	dust.spread = 70.0
	dust.direction = Vector3.UP
	dust.initial_velocity_min = speed * 0.4
	dust.initial_velocity_max = speed
	dust.scale_amount_min = 0.6
	dust.scale_amount_max = 1.7
	dust.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(dust)
	dust.global_position = at
	dust.emitting = true
	dust.finished.connect(dust.queue_free)


func play(sound: String, at: Vector3, volume := 0.0, unit := 7.0, pitch := 1.0) -> void:
	var player := AudioStreamPlayer3D.new()
	player.stream = SoundBank.stream(sound)
	player.volume_db = volume
	player.unit_size = unit
	player.max_distance = unit * 16.0
	player.pitch_scale = pitch * randf_range(0.95, 1.05)
	player.bus = &"Effects"
	add_child(player)
	player.global_position = at
	player.finished.connect(player.queue_free)
	player.play()


## An upright box that blocks players and the camera.
static func block(parent: Node3D, size: Vector3, center: Vector3) -> void:
	var shape := BoxShape3D.new()
	shape.size = size
	var collider := CollisionShape3D.new()
	collider.shape = shape
	collider.position = center
	var body := StaticBody3D.new()
	body.collision_layer = Layers.WORLD
	body.collision_mask = 0
	body.add_to_group(&"wood")
	body.add_child(collider)
	parent.add_child(body)
