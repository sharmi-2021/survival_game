class_name EnemyForce
extends Node3D
## All enemies of a stage: three guarded camps, patrols, raids at night and the
## waves at the gate.

signal killed(enemy: Enemy)

const MAX_ALIVE := 24
const CAMP_TEAMS: Array[Array] = [
	["leader", "soldier", "scout"],
	["leader", "soldier", "raider", "scout"],
	["leader", "sniper", "soldier", "soldier"],
]
const RESPAWN_PATROL := 150.0

var world: SurvivalWorld
var enemies: Array[Enemy] = []
var amount := 1.0
var skill := 1.0

var kills := 0

var _start := Vector3.ZERO
var _raids_left := 0
var _raid_wait := 0.0


## Coroutine. `camps` are the places of the three outposts.
func populate(start: Vector3, camps: Array[Vector3]) -> void:
	_start = start
	for i in camps.size():
		_build_camp(camps[i], i)
		await Pace.breathe()
		if Net.is_client():
			continue
		var team: Array = CAMP_TEAMS[i % CAMP_TEAMS.size()].duplicate()
		for extra in roundi((amount - 1.0) * 3.0):
			team.append("soldier")
		for kind: String in team:
			var enemy := spawn(kind, free_spot(camps[i], 3.0, 8.0))
			enemy.home = camps[i]
			enemy.key_holder = kind == "leader"
			await Pace.breathe()
	if Net.is_client():
		return
	for i in roundi(3 * amount):
		_spawn_patrol()
		await Pace.breathe()


func _build_camp(at: Vector3, index: int) -> void:
	for i in 2:
		var spot := free_spot(at + Vector3.FORWARD.rotated(Vector3.UP, index + i * 2.4) * 4.6, 0.0, 1.0, world._rng)
		var to := at - spot
		world.scenery("tent", spot, atan2(-to.x, -to.z), Vector3(2.2, 1.3, 2.4), Vector3(0.0, 0.65, 0.0))
	for i in 3:
		var angle := index * 1.3 + i * TAU / 3.0 + 1.0
		var spot := world.ground(at + Vector3(sin(angle), 0.0, cos(angle)) * 7.4)
		world.scenery("sandbags", spot, angle, Vector3(2.4, 0.95, 0.6), Vector3(0.0, 0.47, 0.0))
	var fire: Campfire = world.build("campfire", at, 0.0)
	fire.fuel = INF


func _spawn_patrol() -> void:
	var at := _far_spot(58.0)
	for kind: String in ["soldier", "scout"]:
		var enemy := spawn(kind, free_spot(at, 0.5, 3.0))
		enemy.home = at
		enemy.roam = 26.0


func spawn(kind: String, at: Vector3) -> Enemy:
	var enemy := Enemy.new()
	enemy.kind = kind
	enemy.force = self
	enemy.skill = skill
	enemy.position = world.ground(at)
	enemy.home = enemy.position
	enemy.nid = world.new_nid()
	enemy.is_puppet = Net.is_client()
	add_child(enemy)
	enemies.append(enemy)
	return enemy


## Client: the enemy that the host calls `nid`.
func puppet(nid: int, kind: String, at: Vector3) -> Enemy:
	for enemy in enemies:
		if enemy.nid == nid:
			return enemy
	var enemy := spawn(kind, at)
	enemy.nid = nid
	return enemy


## Enemies that know where the player is and come from the dark.
func raid(kinds: Array, around: Vector3, distance: float) -> Array[Enemy]:
	var made: Array[Enemy] = []
	var angle := randf() * TAU
	for kind: String in kinds:
		if alive() >= MAX_ALIVE:
			break
		var at := around + Vector3(cos(angle), 0.0, sin(angle)) * distance
		var enemy := spawn(kind, free_spot(at.clamp(Vector3(-116, 0, -116), Vector3(116, 0, 116)), 0.0, 9.0))
		enemy.is_hunter = true
		enemy.hear(around)
		made.append(enemy)
	return made


func alive() -> int:
	var count := 0
	for enemy in enemies:
		count += 0 if enemy.is_dead() else 1
	return count


func on_night() -> void:
	if Net.is_client():
		return
	_raids_left = 3
	_raid_wait = 12.0


func on_morning() -> void:
	if Net.is_client():
		return
	_raids_left = 0
	for enemy in enemies.duplicate():
		var player := nearest_survivor(enemy.global_position)
		if enemy.is_hunter and not enemy.is_dead() and (player == null or player.body.global_position.distance_to(enemy.global_position) > 45.0):
			remove(enemy)


func _physics_process(delta: float) -> void:
	if _raids_left > 0:
		_raid_wait -= delta
		if _raid_wait <= 0.0:
			_raids_left -= 1
			_raid_wait = 55.0
			var awake: Array = world.wildlife.survivors().filter(func(s: Survivor) -> bool: return s.world == world and not s.vitals.is_down)
			var player: Survivor = awake.pick_random() if not awake.is_empty() else null
			if player:
				var team: Array = [["scout", "scout"], ["soldier", "raider"], ["soldier", "scout", "raider"]][2 - _raids_left]
				for extra in roundi((amount - 1.0) * 3.0):
					team.append("scout")
				raid(team, player.body.global_position, 58.0)
	# only animate what is near enough to be seen
	var camera := get_viewport().get_camera_3d()
	var zoom := 75.0 / maxf(camera.fov, 5.0) if camera else 1.0          # a scope looks further
	if camera and Engine.get_physics_frames() % 15 == 0:
		for enemy in enemies:
			enemy.visual.set_active(enemy.global_position.distance_to(camera.global_position) < (20.0 + Enemy.DRAW_RANGE * 0.5 * world.sight()) * maxf(1.0, zoom))


func remove(enemy: Enemy) -> void:
	enemies.erase(enemy)
	if is_instance_valid(enemy):
		enemy.queue_free()


func on_killed(enemy: Enemy) -> void:
	var at := enemy.global_position
	var gun: String = Enemy.KINDS[enemy.kind]["gun"]
	world.drop(ItemDb.get_item(gun)["ammo"], randi_range(12, 30) if ItemDb.get_item(gun)["ammo"] != "cartridge" else randi_range(4, 9), at + Vector3(0.5, 0, 0.3), true)
	if enemy.kind in ["sniper", "leader", "commander"] or randf() < 0.22:
		world.drop(gun, 1, at + Vector3(-0.5, 0, 0.4), true)
	if randf() < 0.55:
		world.drop(["bandage", "canned_food", "energy_drink", "matches"].pick_random(), 1, at + Vector3(0.1, 0, -0.6), true)
	if enemy.key_holder:
		world.drop("gate_key", 1, at + Vector3(0.0, 0, 0.8), true)
	kills += 1
	killed.emit(enemy)
	var ref := enemy.get_instance_id()       # the stage may remove it earlier
	world.later(30.0, func() -> void:
		if is_instance_id_valid(ref):
			remove(instance_from_id(ref) as Enemy))
	if enemy.roam > 20.0 and not enemy.is_hunter and enemy.kind == "soldier":
		world.later(RESPAWN_PATROL, _spawn_patrol)


# --- Shared senses -----------------------------------------------------------------------------

## After losing a life the player gets some seconds to find cover.
func give_truce(seconds: float) -> void:
	for survivor: Survivor in world.wildlife.survivors():
		survivor.hidden_left = seconds


func nearest_survivor(at: Vector3) -> Survivor:
	var best: Survivor = null
	var best_distance := INF
	for survivor: Survivor in world.wildlife.survivors():
		var distance := survivor.body.global_position.distance_squared_to(at)
		if distance < best_distance and not survivor.vitals.is_down and survivor.hidden_left <= 0.0 and survivor.world == world:
			best_distance = distance
			best = survivor
	return best


func clear_line(from: Vector3, to: Vector3) -> bool:
	return first_wall(from, to).is_empty()


## What stands between two points, or an empty dictionary.
func first_wall(from: Vector3, to: Vector3) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(from, to, Layers.WORLD)
	return get_world_3d().direct_space_state.intersect_ray(query)


func call_for_help(by: Enemy, about: Vector3) -> void:
	for enemy in enemies:
		if enemy != by and enemy.global_position.distance_to(by.global_position) < 26.0:
			enemy.hear(about)


## A shot or another loud noise: everyone in earshot comes to look.
func loud_noise(at: Vector3, reach: float) -> void:
	for enemy in enemies:
		if enemy.global_position.distance_to(at) < reach * (1.0 - 0.35 * world.rain()):
			enemy.hear(at + Vector3(randf_range(-6.0, 6.0), 0.0, randf_range(-6.0, 6.0)))


func is_anyone_fighting() -> bool:
	for enemy in enemies:
		if enemy.is_fighting():
			return true
	return false


## The first enemy on a ray, in the same form as Wildlife.ray_hit().
func ray_hit(from: Vector3, direction: Vector3, reach: float, thickness := 0.0) -> Dictionary:
	var best := {}
	for enemy in enemies:
		if enemy.is_dead() or enemy.global_position.distance_to(from) > reach + 3.0:
			continue
		var hit := enemy.ray_distance(from, direction, thickness)
		if float(hit["distance"]) < reach:
			reach = hit["distance"]
			best = {"animal": enemy, "distance": reach, "head": hit["head"]}
	return best


# --- Places ----------------------------------------------------------------------------------------

## `rng` for places that must be the same on every device.
func free_spot(around: Vector3, least: float, most: float, rng: RandomNumberGenerator = null) -> Vector3:
	for attempt in 14:
		var turn := rng.randf() if rng else randf()
		var share := rng.randf() if rng else randf()
		var at := around + Vector3.FORWARD.rotated(Vector3.UP, turn * TAU) * lerpf(least, most, share)
		if maxf(absf(at.x), absf(at.z)) < Enemy.EDGE - 2.0 and world.is_free(at, 0.5, 0.78):
			return world.ground(at)
	return world.ground(around)


func _far_spot(away: float) -> Vector3:
	for attempt in 50:
		var at := Vector3(randf_range(-105.0, 105.0), 0.0, randf_range(-60.0, 105.0))
		var player := nearest_survivor(at)
		if at.distance_to(Vector3(_start.x, 0.0, _start.z)) > away and world.is_free(at, 3.0, 0.86) \
				and (player == null or player.body.global_position.distance_to(world.ground(at)) > away):
			return at
	return Vector3(80.0, 0.0, 60.0)


func keep_apart(of: Enemy, at: Vector3) -> Vector3:
	for enemy in enemies:
		if enemy != of and not enemy.is_dead():
			var out := at - enemy.global_position
			out.y = 0.0
			var distance := out.length()
			if distance < 1.0 and distance > 0.01:
				at += out / distance * (1.0 - distance) * 0.5
	return at


# --- Shots ---------------------------------------------------------------------------------------------

## One enemy shot. Trees, rocks and sandbags stop it.
func fire(by: Enemy, from: Vector3, goal: Vector3, spread: float, kind: Dictionary, gun: Dictionary) -> void:
	var line := (goal - from).normalized()
	var end := from + line * 110.0
	var side := line.cross(Vector3.UP).normalized()
	var up := side.cross(line)
	var hurt: Dictionary[Survivor, float] = {}
	for i in int(kind.get("pellets", 1)):
		var stray := Vector2.from_angle(randf() * TAU) * spread * sqrt(randf())
		var path := (line + side * stray.x + up * stray.y).normalized()
		var reach := 110.0
		var query := PhysicsRayQueryParameters3D.create(from, from + path * reach, Layers.WORLD)
		var wall := get_world_3d().direct_space_state.intersect_ray(query)
		if not wall.is_empty():
			reach = from.distance_to(wall["position"])
		for survivor: Survivor in world.wildlife.survivors():
			if survivor.vitals.is_down or survivor.world != world:
				continue
			var body := survivor.body
			var hit := BodyShape.hit(from, path, body.global_position, body.facing(), body.stance)
			if float(hit["distance"]) < reach:
				hurt[survivor] = hurt.get(survivor, 0.0) + float(kind["damage"]) * (1.7 if hit["head"] else 1.0)
				reach = hit["distance"]
				wall = {}
		if GlowWall.from_ray(wall):
			GlowWall.from_ray(wall).take(kind["damage"], wall["position"])
		if i == 0:
			end = from + path * reach
	show_shot(gun, from, end)
	Net.sync.enemy_shot(by.kind, from, end)
	for survivor: Survivor in hurt:
		survivor.take_hit(hurt[survivor], "a %s" % by.title().to_lower(), by.global_position)


## Sound, flash and dust of a shot, on every device.
func show_shot(gun: Dictionary, from: Vector3, to: Vector3) -> void:
	world.play("gunshot", from, float(gun.get("volume", 0.0)), 22.0, gun.get("pitch", 1.0))
	var line := (to - from).normalized()
	var reach := from.distance_to(to)
	world.puff(from + line * 0.5, Color(2.6, 1.7, 0.7, 0.9), 3, 1.2, 0.16)
	if reach < 109.0:
		world.puff(to, Color(0.5, 0.45, 0.38, 0.8), 5, 2.0, 0.11)
	for survivor: Survivor in world.wildlife.survivors():
		if survivor.body.is_remote or survivor.vitals.is_down:
			continue
		var body := survivor.body                  # hear it pass close by
		var off := BodyShape.chest(body.global_position, body.facing(), body.stance) - from
		var along := off.dot(line)
		if along > 0.0 and along < reach + 0.5 and (off - line * along).length() < 1.6:
			world.play("bullet_near", body.global_position + Vector3.UP * 1.4, -4.0)
