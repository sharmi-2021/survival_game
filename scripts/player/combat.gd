class_name Combat
extends Node
## Using the item in the hand: swinging, aiming, shooting, eating, placing, fishing.

signal fired(id: String)

enum Fishing { NONE, WAITING, BITING }

const AIM_TIME := 0.22                ## Seconds to raise a weapon.
const DRAW_TIME := 0.75               ## Seconds to draw the bow fully.
const BOW_SPEED := 46.0
const ARROW_GRAVITY := 9.8
const RIFLE_RANGE := 220.0
const RIFLE_NOISE := 95.0
const RELOAD_TIME := 1.3              ## The bolt, after every shot.
const SWING_COST := 6.0
const FISTS := {"damage": 6.0, "reach": 1.5, "swing": "stab"}

var aim := 0.0                        ## 0 = relaxed, 1 = weapon fully raised.
var draw := 0.0                       ## 0..1, how far the bow is drawn.
var fishing := Fishing.NONE
var float_at := Vector3.ZERO

var _cooldown := 0.0
var _hit_in := -1.0
var _was_attacking := false
var _wants_shot := false
var _arrows: Array[Dictionary] = []
var _fish_time := 0.0
var _float: MeshInstance3D

@onready var _body: PlayerController = get_parent()
@onready var _survivor: Survivor = $"../Survivor"


func item() -> Dictionary:
	return FISTS if _survivor.held == "" else ItemDb.get_item(_survivor.held)


func is_ranged() -> bool:
	return item().has("ranged")


func is_aiming() -> bool:
	return aim > 0.05


func is_busy() -> bool:
	return _hit_in >= 0.0


func ammo() -> int:
	return _survivor.inventory.count(item()["ammo"]) if is_ranged() else -1


func cancel() -> void:
	draw = 0.0
	_hit_in = -1.0
	_wants_shot = false
	_stop_fishing()


func _physics_process(delta: float) -> void:
	if _survivor.world == null:
		return
	_fly_arrows(delta)
	_cooldown -= delta
	var input := _body.input
	var attack := input.attack_held and not _survivor.vitals.is_down
	var pressed := attack and not _was_attacking
	var released := not attack and _was_attacking
	_was_attacking = attack
	if _hit_in >= 0.0:
		_hit_in -= delta
		if _hit_in < 0.0:
			_strike()
	if is_ranged():
		_update_ranged(delta, attack, pressed, released)
	else:
		aim = move_toward(aim, 0.0, delta / AIM_TIME)
		if pressed:
			_use_held()
	if fishing != Fishing.NONE:
		_update_fishing(delta)
	_body.visual.set_aim(item().get("ranged", ""), aim, _body.camera_rig.pitch, draw)
	_body.camera_rig.aim = aim


# --- Hand tools ----------------------------------------------------------------------

func _use_held() -> void:
	var id := _survivor.held
	if _cooldown > 0.0 or is_busy():
		return
	if id != "" and ItemDb.is_eatable(id):
		_cooldown = 1.2
		_survivor.eat(id)
	elif id != "" and ItemDb.ITEMS[id]["kind"] == "camp":
		_cooldown = 0.6
		_survivor.place(id)
	elif id == "fishing_rod":
		_cooldown = 0.5
		_cast_or_pull()
	else:
		_swing()


func _swing() -> void:
	var tool := item()
	var tired := _survivor.vitals.stamina < SWING_COST
	_survivor.vitals.spend_stamina(SWING_COST)
	var swing: String = tool.get("swing", "chop")
	_body.visual.play_action(swing, 0.7 if tired else 1.0)
	_body.face_camera()
	_survivor.world.play("swing", _body.global_position, -9.0)
	_hit_in = (0.42 if swing == "chop" else 0.34) * (1.4 if tired else 1.0)
	_cooldown = (0.78 if swing == "chop" else 0.68) * (1.5 if tired else 1.0)


func _strike() -> void:
	var tool := item()
	var world := _survivor.world
	var from := _body.global_position + Vector3.UP * 1.05
	var look := aim_direction()
	var direction := Vector3(look.x, clampf(look.y, -0.5, 0.35), look.z).normalized()
	var reach: float = tool.get("reach", 1.6)
	# animals: a wide sweep, because low ones are easy to miss
	for down: float in [0.0, -0.30, -0.6]:
		var ray := Vector3(direction.x, direction.y + down, direction.z).normalized()
		var hit := world.wildlife.ray_hit(from, ray, reach, 0.26)
		if not hit.is_empty():
			_hurt_animal(hit, tool.get("damage", 6.0), from + ray * float(hit["distance"]))
			return
	var space := _body.get_world_3d().direct_space_state
	for down: float in [0.0, -0.45]:
		var ray := Vector3(direction.x, minf(direction.y, 0.2) + down, direction.z).normalized()
		var query := PhysicsRayQueryParameters3D.create(from, from + ray * reach, Layers.WORLD)
		var wall := space.intersect_ray(query)
		if wall.is_empty():
			continue
		var at: Vector3 = wall["position"]
		var solid := wall["collider"] as Node
		if solid.is_in_group(&"ground") and down == 0.0:
			continue
		var stone: bool = solid.is_in_group(&"rock")
		world.play("mine" if stone else ("chop" if solid.is_in_group(&"wood") else "place"), at, -3.0)
		world.puff(at, Color(0.55, 0.53, 0.5, 0.8) if stone else Color(0.45, 0.32, 0.19, 0.9), 9, 2.0, 0.09)
		var gives := world.harvest(solid, wall["shape"], tool)
		if gives == "stripped":
			_survivor.notice.emit("Nothing left here. Try another one", "")
		elif gives != "":
			_survivor.collect(gives, 1)
			_survivor.note("chopped")
		elif solid.name == &"Trunks" and not tool.has("chops"):
			_survivor.notice.emit("You need an axe to chop wood", "stone_axe")
		return


func _hurt_animal(hit: Dictionary, damage: float, at: Vector3) -> void:
	var animal: Animal = hit["animal"]
	var world := _survivor.world
	world.play("hit_flesh", at, -1.0)
	world.puff(at, Color(0.45, 0.10, 0.07, 0.7), 8, 1.4, 0.08)
	animal.take_damage(damage * (1.8 if hit["head"] else 1.0), _body.global_position)
	fired.emit("hit")
	if animal.is_dead():
		_survivor.notice.emit("You hunted a %s" % animal.kind, "raw_meat")
		_survivor.note("hunted")


# --- Bow and rifle ----------------------------------------------------------------------

func aim_direction() -> Vector3:
	return -_body.camera_rig.camera.global_basis.z


func _update_ranged(delta: float, attack: bool, pressed: bool, released: bool) -> void:
	var bow: bool = item()["ranged"] == "bow"
	if pressed and ammo() == 0:
		_survivor.notice.emit("No arrows. Craft some" if bow else "No cartridges. Search the chests", item()["ammo"])
		_survivor.world.play("ui_click", _body.global_position, -6.0)
	var can_shoot := ammo() > 0 and _cooldown <= 0.0
	if released and not bow and can_shoot:
		_wants_shot = true                # a quick tap still raises the rifle first
	var raising := _body.input.aim_held or (attack and ammo() > 0) or _wants_shot or _cooldown > 0.35
	aim = move_toward(aim, 1.0 if raising and not _survivor.vitals.is_down else 0.0, delta / AIM_TIME)
	if is_aiming():
		_body.face_camera()
	if bow:
		if attack and can_shoot and aim > 0.6:
			if draw == 0.0:
				_survivor.world.play("bow_draw", _body.global_position, -10.0)
			draw = minf(1.0, draw + delta / DRAW_TIME)
		elif draw > 0.0:
			if draw > 0.35 and released:
				_shoot_arrow()
			draw = 0.0
	elif _wants_shot and aim >= 1.0:
		_wants_shot = false
		_shoot_rifle()


## From the weapon towards the point under the crosshair.
func _line_of_fire() -> Array:
	var camera := _body.camera_rig.camera
	var eye := camera.global_position
	var look := aim_direction()
	var far := eye + look * RIFLE_RANGE
	var query := PhysicsRayQueryParameters3D.create(eye + look * 1.2, far, Layers.WORLD)
	var wall := _body.get_world_3d().direct_space_state.intersect_ray(query)
	if not wall.is_empty():
		far = wall["position"]
	var animal := _survivor.world.wildlife.ray_hit(eye, look, eye.distance_to(far))
	if not animal.is_empty():
		far = eye + look * (float(animal["distance"]) + 0.1)
	var from := _body.global_position + Vector3.UP * 1.48 + _body.facing() * 0.45
	return [from, (far - from).normalized(), from.distance_to(far)]


func _shoot_rifle() -> void:
	if not _survivor.inventory.remove("cartridge"):
		return
	_cooldown = RELOAD_TIME
	var world := _survivor.world
	var line := _line_of_fire()
	var from: Vector3 = line[0]
	var direction: Vector3 = line[1]
	world.play("gunshot", from, 5.0, 26.0)
	world.puff(from + direction * 0.75, Color(2.6, 1.7, 0.7, 0.9), 7, 1.6, 0.16)
	world.puff(from + direction * 0.9, Color(0.7, 0.7, 0.68, 0.35), 6, 0.9, 0.30)
	get_tree().create_timer(0.38).timeout.connect(func() -> void: world.play("reload", from, -8.0))
	_body.camera_rig.kick(0.035)
	_survivor.note("shot")
	fired.emit("rifle")
	var animal := world.wildlife.ray_hit(from, direction, float(line[2]) + 1.0)
	if not animal.is_empty():
		_hurt_animal(animal, item()["damage"], from + direction * float(animal["distance"]))
	else:
		var end := from + direction * float(line[2])
		if line[2] < RIFLE_RANGE * 0.95:
			world.puff(end, Color(0.5, 0.45, 0.38, 0.8), 10, 2.2, 0.12)
	world.wildlife.loud_noise(from, RIFLE_NOISE)


func _shoot_arrow() -> void:
	if not _survivor.inventory.remove("arrow"):
		return
	_cooldown = 0.45
	var world := _survivor.world
	var line := _line_of_fire()
	var from: Vector3 = line[0]
	var speed := BOW_SPEED * lerpf(0.55, 1.0, draw)
	# aim a little high, so the arrow drops onto the crosshair at normal hunting range
	var flight := minf(float(line[2]), 45.0) / speed
	var velocity: Vector3 = line[1] * speed + Vector3.UP * 0.5 * ARROW_GRAVITY * flight
	var node := MeshInstance3D.new()
	node.mesh = ItemDb.mesh("arrow")
	world.add_child(node)
	node.global_position = from
	_arrows.append({"node": node, "velocity": velocity, "damage": float(item()["damage"]) * lerpf(0.5, 1.0, draw), "life": 4.0})
	world.play("bow_release", from, -3.0)
	_survivor.note("shot")
	fired.emit("bow")


func _fly_arrows(delta: float) -> void:
	var world := _survivor.world
	for i in range(_arrows.size() - 1, -1, -1):
		var arrow := _arrows[i]
		var node: MeshInstance3D = arrow["node"]
		var velocity: Vector3 = arrow["velocity"]
		var from := node.global_position
		var step := velocity * delta
		var direction := step.normalized()
		arrow["life"] -= delta
		var animal := world.wildlife.ray_hit(from, direction, step.length(), 0.04)
		var query := PhysicsRayQueryParameters3D.create(from, from + step, Layers.WORLD)
		var wall := _body.get_world_3d().direct_space_state.intersect_ray(query)
		if not animal.is_empty():
			_hurt_animal(animal, arrow["damage"], from + direction * float(animal["distance"]))
			node.queue_free()
			_arrows.remove_at(i)
		elif not wall.is_empty():
			var at: Vector3 = wall["position"]
			world.play("arrow_hit", at, -4.0)
			world.drop("arrow", 1, at) if at.y - world.terrain.height_at(at.x, at.z) < 0.6 else _stick(at, direction)
			node.queue_free()
			_arrows.remove_at(i)
		elif arrow["life"] <= 0.0 or world.terrain.water_surface_at(from.x, from.z) > from.y:
			node.queue_free()
			_arrows.remove_at(i)
		else:
			node.global_position = from + step
			node.look_at(from + step * 2.0, Vector3.UP if absf(direction.y) < 0.98 else Vector3.RIGHT)
			arrow["velocity"] = velocity + Vector3.DOWN * ARROW_GRAVITY * delta


## An arrow in a trunk above the ground falls down where it can be picked up.
func _stick(at: Vector3, direction: Vector3) -> void:
	_survivor.world.drop("arrow", 1, at - Vector3(direction.x, 0.0, direction.z).normalized() * 0.6)


# --- Fishing -----------------------------------------------------------------------------

func _cast_or_pull() -> void:
	match fishing:
		Fishing.NONE:
			var ahead := _body.facing()
			for distance: float in [5.0, 4.0, 3.0, 2.0]:
				var at := _body.global_position + ahead * distance
				if _body.terrain.shore_distance(at.x, at.z) < -0.8:
					float_at = Vector3(at.x, _body.terrain.water_level(at.z), at.z)
					_start_fishing()
					return
			_survivor.notice.emit("Face the water to fish", "fishing_rod")
		Fishing.WAITING:
			_survivor.notice.emit("Too early. Wait until the float goes under", "")
			_stop_fishing()
		Fishing.BITING:
			_stop_fishing()
			_body.visual.play_action("chop")
			_survivor.world.play("splash", float_at)
			_survivor.collect("raw_fish", 1)
			_survivor.note("fished")


func _start_fishing() -> void:
	fishing = Fishing.WAITING
	_fish_time = randf_range(4.0, 9.0)
	_body.visual.play_action("chop")
	_survivor.world.play("splash", float_at, -12.0)
	_float = MeshInstance3D.new()
	_float.mesh = ItemDb.mesh("float")
	_survivor.world.add_child(_float)
	_float.global_position = float_at


func _stop_fishing() -> void:
	fishing = Fishing.NONE
	if is_instance_valid(_float):
		_float.queue_free()
	_float = null


func _update_fishing(delta: float) -> void:
	if _body.global_position.distance_to(float_at) > 8.5:
		_stop_fishing()
		return
	_fish_time -= delta
	var bob := sin(Time.get_ticks_msec() * 0.003) * 0.015
	if fishing == Fishing.WAITING and _fish_time <= 0.0:
		fishing = Fishing.BITING
		_fish_time = 1.6
		_survivor.world.play("splash", float_at, -5.0)
		_survivor.world.puff(float_at, Color(0.9, 0.95, 1.0, 0.7), 10, 1.6, 0.08)
		_survivor.notice.emit("A bite! Pull now", "raw_fish")
	elif fishing == Fishing.BITING:
		bob = -0.07 + sin(Time.get_ticks_msec() * 0.03) * 0.03
		if _fish_time <= 0.0:
			_survivor.notice.emit("The fish got away", "")
			_stop_fishing()
			return
	_float.global_position = float_at + Vector3.UP * bob
