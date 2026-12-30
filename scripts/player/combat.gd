class_name Combat
extends Node
## Using the item in the hand: swinging, aiming, shooting, reloading, eating,
## placing, fishing. How a gun behaves is written in ItemDb.

signal fired(id: String)
signal hit(at: Vector3, damage: float, head: bool, down: bool)   ## A shot or swing reached a body.

enum Fishing { NONE, WAITING, BITING }

const AIM_TIME := 0.22                ## Seconds to raise a weapon.
const DRAW_TIME := 0.75               ## Seconds to draw the bow fully.
const BOW_SPEED := 46.0
const ARROW_GRAVITY := 9.8
const BOW_RANGE := 220.0
const BOW_ZOOM := 46.0
const LOWER_AFTER := 0.9              ## Seconds a gun stays raised after a shot.
const TRIGGER_BUFFER := 0.25          ## A press this early still fires the next shot.
const HELP_ANGLE := deg_to_rad(7.0)   ## Touch: how close to an animal the aim gets pulled.
const HELP_SPEED := 0.55
const SWING_COST := 6.0
const FISTS := {"damage": 6.0, "reach": 1.5, "swing": "stab"}

var aim := 0.0                        ## 0 = relaxed, 1 = weapon fully raised.
var ads := 0.0                        ## 0..1, looking along the sights or through a scope.
var reload_left := 0.0                ## Seconds until the magazine is in.
var draw := 0.0                       ## 0..1, how far the bow is drawn.
var fishing := Fishing.NONE
var float_at := Vector3.ZERO

var target_in_sight := 0              ## Under the crosshair: 0 = nothing, 1 = a body, 2 = its head.

var _look_wait := 0
var _cooldown := 0.0
var _hit_in := -1.0
var _was_attacking := false
var _wants_shot := false
var _raised_for := 0.0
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


## Everything left to shoot: in the gun and in the bag. -1 for other items.
func ammo() -> int:
	return loaded() + reserve() if is_ranged() else -1


func reserve() -> int:
	return _survivor.inventory.count(item()["ammo"])


func loaded() -> int:
	return _survivor.mags.get(_survivor.held, 0) if is_gun() else 0


func is_gun() -> bool:
	return item().has("mag")


func is_scoped() -> bool:
	return ads > 0.75 and item().get("scope", false)


func reload_progress() -> float:
	return 0.0 if reload_left <= 0.0 else 1.0 - reload_left / float(item()["reload"])


func cancel() -> void:
	reload_left = 0.0
	_cooldown = minf(_cooldown, 0.2)
	_raised_for = 0.0
	ads = 0.0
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
		if is_gun():
			_update_gun(delta, attack, pressed)
		else:
			_update_bow(delta, attack, pressed, released)
	else:
		ads = 0.0
		aim = move_toward(aim, 0.0, delta / AIM_TIME)
		if pressed:
			_use_held()
	if fishing != Fishing.NONE:
		_update_fishing(delta)
	_look_wait -= 1
	if _look_wait <= 0:
		_look_wait = 3
		target_in_sight = _look_for_target()
	_body.visual.set_aim(item().get("ranged", ""), aim, _body.camera_rig.pitch, draw)
	var rig := _body.camera_rig
	rig.aim = aim
	rig.ads = ads
	rig.sight_fov = item().get("zoom", BOW_ZOOM)
	rig.scoped = is_scoped()
	_body.visual.visible = not rig.scoped


## Would a shot reach an enemy or animal now?
func _look_for_target() -> int:
	if not is_ranged() or _survivor.vitals.is_down:
		return 0
	var line := _line_of_fire(float(item().get("range", BOW_RANGE)))
	var from: Vector3 = line[0]
	var path: Vector3 = line[1]
	var reach: float = float(line[2]) + 0.6
	var query := PhysicsRayQueryParameters3D.create(from, from + path * reach, Layers.WORLD)
	var wall := _body.get_world_3d().direct_space_state.intersect_ray(query)
	if not wall.is_empty():
		reach = from.distance_to(wall["position"])
	var found := _survivor.world.ray_hit(from, path, reach, 0.10 if GameSettings.use_touch_controls() else 0.0)
	return 0 if found.is_empty() else 2 if found["head"] else 1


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
	if _body.stance == PlayerController.Stance.PRONE:
		_body.set_stance(PlayerController.Stance.CROUCH)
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
	var from := _body.global_position + Vector3.UP * minf(1.05, _body.eye_height())
	var look := aim_direction()
	var direction := Vector3(look.x, clampf(look.y, -0.5, 0.35), look.z).normalized()
	var reach: float = tool.get("reach", 1.6)
	# animals: a wide sweep, because low ones are easy to miss
	for down: float in [0.0, -0.30, -0.6]:
		var ray := Vector3(direction.x, direction.y + down, direction.z).normalized()
		var hit := world.ray_hit(from, ray, reach, 0.26)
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
		var cover := GlowWall.from_ray(wall)
		if cover:
			cover.take(tool.get("damage", 6.0), at)
			return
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
	var target: Node3D = hit["animal"]
	var world := _survivor.world
	world.play("hit_flesh", at, -1.0)
	world.puff(at, Color(0.45, 0.10, 0.07, 0.7), 8, 1.4, 0.08)
	fired.emit("hit")
	if target is Enemy:
		var enemy := target as Enemy
		damage *= 2.4 if hit["head"] else 1.0
		enemy.take_damage(damage, _body.global_position, hit["head"])
		self.hit.emit(at, enemy.after_armor(damage, hit["head"]), hit["head"], enemy.is_dead())
		if enemy.is_dead():
			credit(enemy.title(), "", hit["head"])
		return
	var animal := target as Animal
	damage *= 1.8 if hit["head"] else 1.0
	animal.take_damage(damage, _body.global_position)
	self.hit.emit(at, damage, hit["head"], animal.is_dead())
	if animal.is_dead():
		credit("", animal.kind, hit["head"])


## This player brought down an enemy or an animal (one of the two is "").
func credit(enemy: String, animal: String, head: bool) -> void:
	if enemy != "":
		_survivor.notice.emit("%s down%s" % [enemy, ". Headshot!" if head else ""], "")
		_survivor.note("enemy_down")
	else:
		_survivor.notice.emit("You hunted a %s" % animal, "raw_meat")
		_survivor.note("hunted")


# --- Bow and guns ----------------------------------------------------------------------

func aim_direction() -> Vector3:
	return -_body.camera_rig.camera.global_basis.z


func _raise(up: bool, delta: float) -> void:
	aim = move_toward(aim, 1.0 if up and not _survivor.vitals.is_down else 0.0, delta / AIM_TIME)
	if is_aiming():
		_body.face_camera()
		_help_aim(delta)


func _update_bow(delta: float, attack: bool, pressed: bool, released: bool) -> void:
	if pressed and ammo() == 0:
		_survivor.notice.emit("No arrows. Craft some", "arrow")
		_survivor.world.play("ui_click", _body.global_position, -6.0)
	if attack and _body.stance == PlayerController.Stance.PRONE:
		_body.set_stance(PlayerController.Stance.CROUCH)      # no room to draw a bow
	_raise(_body.input.aim_held or (attack and ammo() > 0), delta)
	ads = aim
	if attack and ammo() > 0 and _cooldown <= 0.0 and aim > 0.6:
		if draw == 0.0:
			_survivor.world.play("bow_draw", _body.global_position, -10.0)
		draw = minf(1.0, draw + delta / DRAW_TIME)
	elif draw > 0.0:
		if draw > 0.35 and released:
			_shoot_arrow()
		draw = 0.0


func _update_gun(delta: float, attack: bool, pressed: bool) -> void:
	var gun := item()
	_raised_for -= delta
	if reload_left > 0.0:
		reload_left -= delta
		if reload_left <= 0.0:
			_fill_magazine()
	elif loaded() == 0 and _cooldown <= 0.0:
		if reserve() > 0:
			reload()
		elif pressed:
			_survivor.notice.emit("No ammo. Look for %s" % ItemDb.title(gun["ammo"]).to_lower(), gun["ammo"])
			_survivor.world.play("ui_click", _body.global_position, -6.0)
	var ready := loaded() > 0 and reload_left <= 0.0
	if pressed and ready and _cooldown < TRIGGER_BUFFER:
		_wants_shot = true                # a quick tap still raises the gun first
	var sights := _body.input.aim_held and reload_left <= 0.0
	_raise(sights or (attack and ready) or _wants_shot or (_raised_for > 0.0 and reload_left <= 0.0), delta)
	ads = move_toward(ads, 1.0 if sights and aim > 0.5 else 0.0, delta / AIM_TIME)
	if ready and aim >= 1.0 and _cooldown <= 0.0 and (_wants_shot or (attack and gun.get("auto", false))):
		_wants_shot = false
		_raised_for = LOWER_AFTER
		_shoot_gun(gun)


## Starts filling the magazine from the bag. Returns whether there is anything to do.
func reload() -> bool:
	if not is_gun() or reload_left > 0.0 or loaded() >= int(item()["mag"]) or _survivor.vitals.is_down:
		return false
	if reserve() == 0:
		_survivor.notice.emit("No more %s in the bag" % ItemDb.title(item()["ammo"]).to_lower(), item()["ammo"])
		return false
	reload_left = item()["reload"]
	_wants_shot = false
	_body.visual.play_action("reload", 1.5 / reload_left)
	_survivor.world.play("reload", _body.global_position + Vector3.UP, -4.0)
	return true


func _fill_magazine() -> void:
	var gun := item()
	var take := mini(int(gun["mag"]) - loaded(), reserve())
	if take > 0 and _survivor.inventory.remove(gun["ammo"], take):
		_survivor.mags[_survivor.held] = loaded() + take


## How far shots stray from the crosshair now, in radians.
func spread() -> float:
	if not is_gun():
		return 0.0
	var moving := clampf(_body.horizontal_speed() / PlayerController.WALK_SPEED, 0.0, 1.0)
	var steady := 0.01 if item().has("scope") else 0.75 if item().has("pellets") else 0.18
	var calm: float = [1.0, 0.75, 0.5][_body.stance]
	return deg_to_rad(float(item()["spread"])) * lerpf(1.0, steady, ads) * (1.0 + 0.6 * moving) * calm


## Thumbs are less precise than a mouse, so on touch screens the aim is pulled
## gently towards an animal that is already close to the crosshair.
func _help_aim(delta: float) -> void:
	if not GameSettings.use_touch_controls():
		return
	var rig := _body.camera_rig
	var eye := rig.camera.global_position
	var look := aim_direction()
	var best := HELP_ANGLE * lerpf(1.0, 0.45, ads)
	var turn := Vector2.ZERO
	for animal: Node3D in (_survivor.world.enemies.enemies as Array) + (_survivor.world.wildlife.animals as Array):
		if animal.is_dead():
			continue
		var to := animal.global_position + Vector3.UP * float(animal.info()["height"]) - eye
		if to.length() > float(item().get("range", 60.0)) * 0.6 or to.angle_to(look) > best:
			continue
		best = to.angle_to(look)
		to = to.normalized()
		turn = Vector2(wrapf(atan2(-to.x, -to.z) - atan2(-look.x, -look.z), -PI, PI), asin(to.y) - asin(look.y))
	if turn != Vector2.ZERO:
		rig.nudge(turn.limit_length(HELP_SPEED * delta))


## From the weapon towards the point under the crosshair: [start, direction, distance].
func _line_of_fire(reach: float) -> Array:
	var camera := _body.camera_rig.camera
	var eye := camera.global_position
	var look := aim_direction()
	var far := eye + look * reach
	var query := PhysicsRayQueryParameters3D.create(eye + look * 1.2, far, Layers.WORLD)
	var wall := _body.get_world_3d().direct_space_state.intersect_ray(query)
	if not wall.is_empty():
		far = wall["position"]
	var animal := _survivor.world.ray_hit(eye, look, eye.distance_to(far))
	if not animal.is_empty():
		far = eye + look * (float(animal["distance"]) + 0.1)
	var from := _body.global_position + Vector3.UP * (_body.eye_height() - 0.04) + Vector3(look.x, 0.0, look.z).normalized() * 0.45
	return [from, (far - from).normalized(), from.distance_to(far)]


func _shoot_gun(gun: Dictionary) -> void:
	if loaded() <= 0:
		return
	_survivor.mags[_survivor.held] = loaded() - 1
	_cooldown = gun["rate"]
	var world := _survivor.world
	var line := _line_of_fire(gun["range"])
	var from: Vector3 = line[0]
	var direction: Vector3 = line[1]
	var muzzle := from + direction * 0.6
	world.play("gunshot", from, 2.0 + float(gun.get("volume", 0.0)), 26.0, gun.get("pitch", 1.0))
	if not _body.camera_rig.scoped:
		world.puff(muzzle, Color(2.6, 1.7, 0.7, 0.9), 4, 1.2, 0.15)
	if gun.has("bolt"):
		get_tree().create_timer(0.38).timeout.connect(func() -> void: world.play("reload", from, -10.0))
	# every pellet flies on its own, but an animal is hurt once per shot
	var hits: Dictionary[Node3D, Dictionary] = {}
	var side := direction.cross(Vector3.UP).normalized()
	var up := side.cross(direction)
	var pellets: int = gun.get("pellets", 1)
	for i in pellets:
		var stray := Vector2.from_angle(randf() * TAU) * spread() * sqrt(randf())
		var path := (direction + side * stray.x + up * stray.y).normalized()
		var reach: float = gun["range"]
		var query := PhysicsRayQueryParameters3D.create(from, from + path * reach, Layers.WORLD)
		var wall := _body.get_world_3d().direct_space_state.intersect_ray(query)
		if not wall.is_empty():
			reach = from.distance_to(wall["position"])
		var hit := world.ray_hit(from, path, reach + 0.05, 0.10 if GameSettings.use_touch_controls() else 0.0)
		if not hit.is_empty():
			var animal: Node3D = hit["animal"]
			var sum: Dictionary = hits.get(animal, {"animal": animal, "head": false, "damage": 0.0, "at": from + path * float(hit["distance"])})
			sum["damage"] += float(gun["damage"])
			sum["head"] = sum["head"] or hit["head"]
			hits[animal] = sum
		elif GlowWall.from_ray(wall):
			GlowWall.from_ray(wall).take(float(gun["damage"]), wall["position"])
		elif not wall.is_empty() and i < 3:
			world.puff(wall["position"], Color(0.5, 0.45, 0.38, 0.8), 6, 2.0, 0.11)
	_survivor.note("shot")
	fired.emit(_survivor.held)
	Net.sync.shot(_survivor.held, from, direction)
	for hit: Dictionary in hits.values():
		_hurt_animal(hit, hit["damage"], hit["at"])
	world.loud_noise(from, gun["noise"])
	_body.camera_rig.kick(float(gun["kick"]) * ([1.0, 0.8, 0.55][_body.stance] as float) * lerpf(1.0, 0.7, ads), randf_range(-0.35, 0.35))


func _shoot_arrow() -> void:
	if not _survivor.inventory.remove("arrow"):
		return
	_cooldown = 0.45
	var world := _survivor.world
	var line := _line_of_fire(BOW_RANGE)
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
		var animal := world.ray_hit(from, direction, step.length(), 0.04)
		var query := PhysicsRayQueryParameters3D.create(from, from + step, Layers.WORLD)
		var wall := _body.get_world_3d().direct_space_state.intersect_ray(query)
		if not animal.is_empty():
			_hurt_animal(animal, arrow["damage"], from + direction * float(animal["distance"]))
			node.queue_free()
			_arrows.remove_at(i)
		elif not wall.is_empty():
			var at: Vector3 = wall["position"]
			world.play("arrow_hit", at, -4.0)
			if GlowWall.from_ray(wall):
				GlowWall.from_ray(wall).take(arrow["damage"], at)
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
