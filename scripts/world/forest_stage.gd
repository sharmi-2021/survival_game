class_name ForestStage
extends Node3D
## A stage. Builds the world in steps, then hands over control. Which one it is
## comes from Campaign.

signal built

const PLAYER_SCENE := preload("res://scenes/player/player.tscn")
const SPAWN_Z := -8.0
const VOID_Y := -20.0

var is_built := false
var player: PlayerController
var world: SurvivalWorld
var cycle := SkyCycle.new()
var outposts: Array[Vector3] = []
var gate_at := Vector3.ZERO
var seconds := 0.0                    ## Time played in this stage.

@onready var terrain: ForestTerrain = $Terrain
@onready var water: RiverWater = $Water
@onready var vegetation: Vegetation = $Vegetation
@onready var grass: GrassField = $Grass
@onready var camp: Node3D = $Camp
@onready var ambience: ForestAmbience = $Ambience
@onready var sun: DirectionalLight3D = $Sun
@onready var environment: WorldEnvironment = $WorldEnvironment
@onready var players: Node3D = $Players


func _ready() -> void:
	# Allows running this scene directly from the editor with F6.
	if not SceneLoader.is_busy() and get_tree().current_scene == self:
		build(func(_value: float, _status: String) -> void: pass)


func spawn_point() -> Vector3:
	var x := terrain.river_x(SPAWN_Z) + 13.0
	return Vector3(x, terrain.height_at(x, SPAWN_Z) + 0.1, SPAWN_Z)


## Friends start next to each other, not inside each other.
func own_spawn_point() -> Vector3:
	var seat: int = Net.players.get(Net.my_id(), {}).get("seat", 0)
	var at := spawn_point() + [Vector3.ZERO, Vector3(1.7, 0, 0.3), Vector3(-1.7, 0, 0.3), Vector3(0.4, 0, 1.9)][seat] as Vector3
	at.y = terrain.height_at(at.x, at.z) + 0.1
	return at


func camp_point() -> Vector3:
	var x := terrain.river_x(SPAWN_Z) + 21.0
	var z := SPAWN_Z - 7.0
	return Vector3(x, terrain.height_at(x, z), z)


## Coroutine. `progress` is called with (0..1, text) so a loading screen can follow.
func build(progress: Callable) -> void:
	_show_world(false)
	_apply_sun(GameSettings.preset())
	add_child(cycle)
	cycle.setup(sun, environment.environment, Campaign.info()["hour"], Campaign.info()["snow"])
	cycle.running = false
	var warmup := GraphicsWarmup.new()
	add_child(warmup)
	await warmup.run(func(done: float) -> void: progress.call(done * 0.4, "Preparing graphics"))

	progress.call(0.40, "Shaping the land")
	await get_tree().process_frame
	var info := Campaign.info()
	terrain.bends = info["bends"]
	terrain.setup(info["seed"])
	await terrain.compute_heights()

	var chunks := ForestTerrain.CELLS / ForestTerrain.CHUNK
	for cz in chunks:
		progress.call(lerpf(0.45, 0.60, float(cz) / chunks), "Raising the mountains")
		await get_tree().process_frame
		for cx in chunks:
			await Pace.breathe()
			terrain.build_chunk(cx, cz, Materials.terrain())
	terrain.build_walls()

	progress.call(0.60, "Filling the river")
	await get_tree().process_frame
	await water.build(terrain)

	progress.call(0.65, "Growing the forest")
	await get_tree().process_frame
	var spawn := spawn_point()
	var camp_at := camp_point()
	var clearings: Array[Vector3] = [
		Vector3(spawn.x, spawn.z, 7.0),
		Vector3(camp_at.x, camp_at.z, 8.0),
	]
	_find_sites()
	for site in outposts:
		clearings.append(Vector3(site.x, site.z, 10.0))
	for z: float in [-2.0, 5.0, 13.0, 21.0]:
		clearings.append(Vector3(gate_at.x, gate_at.z + z, 9.5))
	for i in 6:   # an open strip along the bank, so the waterfall shows from the start
		var z := lerpf(SPAWN_Z, ForestTerrain.FALL_Z + 8.0, i / 5.0)
		clearings.append(Vector3(terrain.river_x(z) + 6.0, z, 9.0))
	vegetation.setup(terrain, info["seed"])
	await vegetation.place_trees(clearings)
	progress.call(0.73, "Scattering stones and ferns")
	await get_tree().process_frame
	await vegetation.place_undergrowth(clearings)
	await vegetation.place_rocks(clearings)
	await vegetation.commit()
	_build_camp(camp_at)

	progress.call(0.84, "Planting grass")
	await get_tree().process_frame
	grass.setup(terrain)
	_apply_quality()
	await grass.fill(spawn)
	GameSettings.changed.connect(_apply_quality)

	progress.call(0.90, "Waking the animals")
	await get_tree().process_frame
	world = SurvivalWorld.new()
	world.name = "World"
	world.visible = false
	add_child(world)
	move_child(world, players.get_index())
	world.setup(terrain, vegetation, info["seed"])
	world.cycle = cycle
	cycle.world = world
	cycle.night_fell.connect(world.enemies.on_night)
	cycle.morning_came.connect(world.enemies.on_morning)
	world.enemies.amount = float(info["enemies"]) * (1.0 + 0.25 * maxi(0, Net.players.size() - 1))
	world.enemies.skill = info["skill"]
	world.enemies.eyes = info["eyes"]
	world.enemies.fighters = int(info["fighters"]) + maxi(0, Net.players.size() - 1) / 2
	world.enemies.walkers = info["walkers"]
	world.enemies.teams = info["teams"]
	await world.populate(spawn, camp_at, outposts, gate_at)

	progress.call(0.96, "Waking up")
	ambience.setup(terrain)
	ambience.cycle = cycle
	await get_tree().process_frame
	_spawn_player()
	# uncover the world piece by piece, so textures and meshes upload over several frames
	for part: Node3D in _world_parts():
		part.show()
		await get_tree().process_frame
		await get_tree().process_frame
	# let physics settle and shaders compile behind the loading screen
	for i in 4:
		await get_tree().physics_frame
	await get_tree().process_frame
	cycle.player = player
	cycle.running = true
	is_built = true
	Net.sync.open(self)
	built.emit()


func _world_parts() -> Array[Node3D]:
	var parts: Array[Node3D] = [terrain, water, vegetation, grass, camp, players]
	if world:
		parts.insert(4, world)
	return parts


func _show_world(on: bool) -> void:
	for part in _world_parts():
		part.visible = on


func _spawn_player() -> void:
	player = PLAYER_SCENE.instantiate()
	player.name = "Player1"
	player.terrain = terrain
	players.add_child(player)
	player.survivor.world = world
	if Campaign.loadout.is_empty() or Campaign.stage == 0:
		player.survivor.take_start_kit()
	else:
		player.survivor.from_dictionary(Campaign.loadout)
	respawn()


## Wakes the player up in the newest tent, or at the start.
func respawn() -> void:
	player.set_stance(PlayerController.Stance.STAND)
	if world.home and is_instance_valid(world.home):
		var door: Vector3 = (world.home as BuiltTent).door()
		player.teleport(door + Vector3.UP * 0.1, door - world.home.global_basis.z * 5.0)
		return
	var at := own_spawn_point()
	player.teleport(at, Vector3(terrain.river_x(ForestTerrain.FALL_Z), at.y, ForestTerrain.FALL_Z))


func _physics_process(delta: float) -> void:
	if is_built:
		seconds += delta
	if player and player.global_position.y < VOID_Y:
		respawn()


## Level places for the three outposts and the gate.
func _find_sites() -> void:
	var x := terrain.river_x(ForestTerrain.LAKE_Z)
	outposts = [
		_level_spot(Vector3(76.0, 0.0, -26.0), 16.0, 7.0),
		_level_spot(Vector3(-80.0, 0.0, 30.0), 16.0, 7.0),
		_level_spot(Vector3(x + 38.0, 0.0, ForestTerrain.LAKE_Z - 14.0), 16.0, 7.0),
	]
	gate_at = _level_spot(Vector3(48.0, 0.0, -108.0), 18.0, 7.5)


func _level_spot(near: Vector3, search: float, radius: float) -> Vector3:
	var best := near
	var best_score := INF
	for i in 160:
		var out := Vector2.from_angle(i * 2.39996) * search * sqrt(i / 160.0)
		var at := Vector3(near.x + out.x, 0.0, near.z + out.y)
		if terrain.shore_distance(at.x, at.z) < radius + 3.0:
			continue
		var middle := terrain.height_at(at.x, at.z)
		var score := out.length() * 0.03
		for k in 12:
			var spot := Vector2.from_angle(k * TAU / 12.0) * radius * (0.55 if k % 2 else 1.0)
			score += absf(terrain.height_at(at.x + spot.x, at.z + spot.y) - middle)
		if score < best_score:
			best_score = score
			best = at
	best.y = terrain.height_at(best.x, best.z)
	return best


func _build_camp(at: Vector3) -> void:
	_place_prop("shelter", at, PI * 0.80, [Vector3(3.6, 1.6, 0.25), Vector3(0.0, 0.7, -1.7)])
	_place_prop("crate", at + Vector3(-2.7, 0.0, 0.9), 0.5, [Vector3(0.8, 0.72, 0.8), Vector3(0.0, 0.36, 0.0)])
	_place_prop("crate", at + Vector3(-3.4, 0.0, -0.1), 1.3, [Vector3(0.8, 0.72, 0.8), Vector3(0.0, 0.36, 0.0)])
	var fire := at + Vector3(-1.6, 0.0, 3.6)
	_place_prop("firepit", fire, 0.3, [])
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for i in 11:
		var angle := i * TAU / 11.0
		var stone := MeshInstance3D.new()
		stone.mesh = ForestKit.mesh("rock_c")
		var spot := fire + Vector3(cos(angle), 0.0, sin(angle)) * 0.62
		spot.y = terrain.height_at(spot.x, spot.z) + 0.04
		stone.position = spot
		stone.rotation.y = rng.randf() * TAU
		stone.scale = Vector3.ONE * rng.randf_range(0.13, 0.19)
		camp.add_child(stone)


## `blocker` is [box size, box offset], or empty for a prop without collision.
func _place_prop(kind: String, at: Vector3, turn: float, blocker: Array) -> void:
	at.y = terrain.height_at(at.x, at.z)
	var prop := MeshInstance3D.new()
	prop.name = kind.capitalize()
	prop.mesh = ForestKit.mesh(kind)
	prop.position = at
	prop.rotation.y = turn
	camp.add_child(prop, true)
	if blocker.is_empty():
		return
	var shape := BoxShape3D.new()
	shape.size = blocker[0]
	var collider := CollisionShape3D.new()
	collider.shape = shape
	collider.position = blocker[1]
	var body := StaticBody3D.new()
	body.collision_layer = Layers.WORLD
	body.collision_mask = 0
	body.add_to_group(&"wood")
	body.add_child(collider)
	prop.add_child(body)


func _apply_quality() -> void:
	var preset := GameSettings.preset()
	_apply_sun(preset)
	Materials.set_plant_fade(preset["grass_radius"], preset["plant_distance"])
	vegetation.apply_quality(preset)
	grass.apply_quality(preset)


func _apply_sun(preset: Dictionary) -> void:
	RenderingServer.directional_shadow_atlas_set_size(preset["shadow_size"], true)
	sun.directional_shadow_max_distance = preset["shadow_distance"]
	match int(preset["shadow_splits"]):
		1:
			sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
		2:
			sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
		_:
			sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	environment.environment.glow_enabled = preset["glow"]
