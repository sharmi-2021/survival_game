class_name Wildlife
extends Node3D
## Places the animals, spreads alarm through a herd, leaves footprints and brings
## new animals after a hunt.

## [kind, number of groups, smallest and largest group, closest distance to the start]
const GROUPS: Array[Array] = [
	["rabbit", 9, 1, 2, 16.0],
	["deer", 7, 1, 3, 26.0],
	["boar", 5, 1, 1, 42.0],
	["wolf", 2, 2, 2, 78.0],
]
const RESPAWN_SECONDS := 120.0
const MAX_TRACKS := 260
const TRACK_RANGE := 70.0

var world: SurvivalWorld
var animals: Array[Animal] = []

var _start := Vector3.ZERO
var _next_herd := 0
var _tracks: Dictionary[String, MultiMesh] = {}
var _next_track: Dictionary[String, int] = {}
var _howl_wait := 50.0


## Coroutine.
func populate(start: Vector3) -> void:
	_start = start
	for kind: String in ["track_hoof", "track_paw"]:
		_make_tracks(kind)
	if Net.is_client():                    # the host sends the animals
		return
	for group: Array in GROUPS:
		for i in int(group[1]):
			_spawn_group(group[0], randi_range(group[2], group[3]), group[4])
			await Pace.breathe()


func _spawn_group(kind: String, size: int, away: float) -> void:
	_next_herd += 1
	var center := _find_spot(away)
	for i in size:
		var at := center
		for attempt in 10:
			var try := center + Vector3(randf_range(-6.0, 6.0), 0.0, randf_range(-6.0, 6.0))
			if world.is_free(try, 2.0):
				at = try
				break
		spawn(kind, at, _next_herd)


## A free place far enough from the start and from every player.
func _find_spot(away: float) -> Vector3:
	var at := Vector3(90.0, 0.0, 60.0)
	for attempt in 60:
		at = Vector3(randf_range(-115.0, 115.0), 0.0, randf_range(-115.0, 115.0))
		var player := nearest_survivor(at)
		var far := player == null or player.body.global_position.distance_to(world.ground(at)) > 48.0
		if far and at.distance_to(Vector3(_start.x, 0.0, _start.z)) > away and world.is_free(at, 3.0, 0.88):
			break
	return at


func spawn(kind: String, at: Vector3, herd := 0) -> Animal:
	var animal := Animal.new()
	animal.kind = kind
	animal.wildlife = self
	animal.herd = herd
	animal.position = world.ground(at)
	animal.nid = world.new_nid()
	add_child(animal)
	animals.append(animal)
	return animal


## Client: the animal that the host calls `nid`.
func puppet(nid: int, kind: String, at: Vector3) -> Animal:
	for animal in animals:
		if animal.nid == nid:
			return animal
	var animal := spawn(kind, at)
	animal.nid = nid
	animal.is_puppet = true
	return animal


func survivors() -> Array[Node]:
	return get_tree().get_nodes_in_group(&"survivors")


## How many game steps a body at `at` may skip: what is far away moves in coarser
## steps, which saves most of the work on a phone.
func pace_at(at: Vector3) -> int:
	var nearest_sq := INF
	for survivor: Survivor in survivors():
		nearest_sq = minf(nearest_sq, survivor.body.global_position.distance_squared_to(at))
	if nearest_sq < 32.0 * 32.0:
		return 1
	var skip := 2 if nearest_sq < 55.0 * 55.0 else 4
	return maxi(1, skip * Engine.physics_ticks_per_second / 60)


func nearest_survivor(at: Vector3) -> Survivor:
	var best: Survivor = null
	var best_distance := INF
	for survivor: Survivor in survivors():
		if survivor.vitals.is_down or survivor.world != world:
			continue
		var distance := survivor.body.global_position.distance_to(at)
		if distance < best_distance:
			best_distance = distance
			best = survivor
	return best


func herd_center(of: Animal) -> Vector3:
	var sum := Vector3.ZERO
	var count := 0
	for animal in animals:
		if animal.herd == of.herd and not animal.is_dead():
			sum += animal.global_position
			count += 1
	return sum / maxi(count, 1)


## One animal noticed danger: it and its herd run.
func alarm(by: Animal, danger: Vector3) -> void:
	for animal in animals:
		if animal == by or (animal.herd == by.herd and animal.global_position.distance_to(by.global_position) < 22.0):
			animal.scare(danger)


## A loud noise, such as a rifle shot.
func loud_noise(at: Vector3, reach: float) -> void:
	for animal in animals:
		if animal.info()["temper"] != "angry" and animal.global_position.distance_to(at) < reach:
			animal.scare(at, 8.0)


## The nearest living animal and its distance, or an empty dictionary.
func nearest(at: Vector3) -> Dictionary:
	var best := {}
	for animal in animals:
		var distance := animal.global_position.distance_to(at)
		if not animal.is_dead() and (best.is_empty() or distance < float(best["distance"])):
			best = {"animal": animal, "distance": distance}
	return best


## The first animal on a ray: {"animal", "distance", "head"}, or empty.
func ray_hit(from: Vector3, direction: Vector3, reach: float, thickness := 0.0) -> Dictionary:
	var best := {}
	var best_distance := reach
	for animal in animals:
		if animal.is_dead() or animal.global_position.distance_to(from) > reach + 3.0:
			continue
		var hit := animal.ray_distance(from, direction, thickness)
		if hit["distance"] < best_distance:
			best_distance = hit["distance"]
			best = {"animal": animal, "distance": best_distance, "head": hit["head"]}
	return best


func on_killed(animal: Animal) -> void:
	var state := {"left": int(animal.info()["meat"])}
	var thing := Interactable.new(animal.global_position,
		func(s: Survivor) -> String: return "Cut meat" if s.has_blade() else "You need a knife, axe or spear to cut meat", Callable(), 1.6, 2.3)
	thing.use = func(s: Survivor) -> void:
		if not s.has_blade():
			return
		var left: int = int(state["left"]) - s.collect("raw_meat", state["left"])
		Net.sync.event("left", [thing.id, left])
		thing.set_left.call(left)
	thing.id = "a%d" % animal.nid
	thing.set_left = func(left: int) -> void:
		state["left"] = left
		if left <= 0:
			world.unregister(thing)
			if animal.is_puppet:
				animal.hide()              # the host takes it away
			else:
				remove(animal)
	thing.item = "raw_meat"
	thing.state = state
	thing.loot = true
	world.register(thing)
	animal.carcass = thing
	if animal.is_puppet:
		return
	var kind := animal.kind
	var carcass: WeakRef = weakref(animal)          # the meat may be gone by then
	world.later(RESPAWN_SECONDS, func() -> void:
		if carcass.get_ref():
			remove(carcass.get_ref())
		for group in GROUPS:
			if group[0] == kind:
				_spawn_group(group[0], 1, group[4]))


func remove(animal: Animal) -> void:
	if animal.carcass:
		world.unregister(animal.carcass)
		animal.carcass = null
	animals.erase(animal)
	animal.queue_free()


# --- Footprints --------------------------------------------------------------------

func _make_tracks(kind: String) -> void:
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = ItemDb.mesh(kind)
	multimesh.instance_count = MAX_TRACKS
	for i in MAX_TRACKS:
		multimesh.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * 0.001), Vector3.DOWN * 50.0))
	var node := MultiMeshInstance3D.new()
	node.multimesh = multimesh
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.custom_aabb = AABB(Vector3(-160, -5, -160), Vector3(320, 80, 320))
	add_child(node)
	_tracks[kind] = multimesh
	_next_track[kind] = 0


func leave_track(animal: Animal) -> void:
	var player := nearest_survivor(animal.global_position)
	if player == null or player.body.global_position.distance_to(animal.global_position) > TRACK_RANGE:
		return
	var kind: String = animal.info()["track"]
	var index := _next_track[kind]
	_next_track[kind] = (index + 1) % MAX_TRACKS
	var side := animal.global_basis.x * float(animal.info()["radius"]) * (0.4 if index % 2 else -0.4)
	var at := world.ground(animal.global_position + side)
	var normal := world.terrain.normal_at(at.x, at.z)
	var ahead := animal.forward().slide(normal).normalized()
	var basis_ := Basis(ahead.cross(normal), normal, -ahead).orthonormalized().scaled(Vector3.ONE * float(animal.info()["track_size"]))
	_tracks[kind].set_instance_transform(index, Transform3D(basis_, at + normal * 0.012))


func _physics_process(delta: float) -> void:
	_howl_wait -= delta
	if _howl_wait <= 0.0:
		_howl_wait = randf_range(70.0, 150.0)
		for animal in animals:
			if animal.kind == "wolf" and not animal.is_dead():
				world.play("wolf_howl", animal.global_position + Vector3.UP, 4.0, 30.0)
				break
