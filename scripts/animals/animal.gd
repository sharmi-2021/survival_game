class_name Animal
extends Node3D
## One wild animal: senses, moves, attacks and can be hunted.
##
## Movement follows the terrain height directly, without a physics body. That is
## cheap enough for phones and gives the same result on a server.

enum State { IDLE, GRAZE, WANDER, WARN, FLEE, HUNT, DEAD }

const KINDS := {
	"rabbit": {"health": 12.0, "walk": 0.7, "run": 6.2, "radius": 0.16, "height": 0.14, "length": 0.10, "meat": 1, "hears": 9.0,
		"temper": "shy", "call": "", "track": "track_paw", "track_size": 0.7, "stride": 0.55, "walk_clip": 0.5, "run_clip": 2.4},
	"deer": {"health": 60.0, "walk": 1.1, "run": 8.0, "radius": 0.30, "height": 0.95, "length": 0.42, "meat": 4, "hears": 19.0,
		"temper": "shy", "call": "deer_call", "track": "track_hoof", "track_size": 1.4, "stride": 0.8, "walk_clip": 1.3, "run_clip": 6.0},
	"boar": {"health": 85.0, "walk": 0.9, "run": 5.9, "radius": 0.30, "height": 0.56, "length": 0.32, "meat": 4, "hears": 11.0,
		"temper": "angry", "call": "boar_grunt", "damage": 18.0, "track": "track_hoof", "track_size": 1.2, "stride": 0.55, "walk_clip": 0.8, "run_clip": 3.8},
	"wolf": {"health": 55.0, "walk": 1.3, "run": 6.4, "radius": 0.24, "height": 0.62, "length": 0.32, "meat": 2, "hears": 26.0,
		"temper": "hunter", "call": "wolf_growl", "damage": 12.0, "track": "track_paw", "track_size": 1.5, "stride": 0.7, "walk_clip": 1.0, "run_clip": 4.6},
}
const THINK_EVERY := 0.2
const DRAW_RANGE := 110.0
const ATTACK_RANGE := 1.75
const EDGE := 122.0

var kind := "deer"
var wildlife: Wildlife
var health := 1.0
var state := State.IDLE
var herd := 0
var nid := 0                          ## The same on every device.
var is_puppet := false                ## Shows what the host says, thinks nothing.
var carcass: Interactable             ## The meat, once it is dead.

var _info: Dictionary
var _animations: AnimationPlayer
var _goal := Vector3.INF
var _skip := 0
var _saved_time := 0.0
var _heading := 0.0
var _speed := 0.0
var _want_speed := 0.0
var _want_heading := 0.0
var _state_time := 0.0
var _think := 0.0
var _attack_wait := 0.0
var _bite_at := -1.0
var _prey: Survivor
var _fear_from := Vector3.ZERO
var _track_distance := 0.0
var _call_wait := 0.0
var _angry := false


func _ready() -> void:
	_info = KINDS[kind]
	health = _info["health"]
	var model := (load("res://assets/models/%s.glb" % kind) as PackedScene).instantiate()
	add_child(model)
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		mesh.visibility_range_end = DRAW_RANGE
		for i in mesh.mesh.get_surface_count():
			mesh.mesh.surface_set_material(i, Materials.survivor("Fur"))
	_animations = model.find_children("*", "AnimationPlayer", true, false)[0]
	_animations.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	for clip: String in ["idle", "graze", "walk", "run"]:
		_animations.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	_animations.playback_default_blend_time = 0.22
	_heading = randf() * TAU
	_think = randf() * THINK_EVERY
	_set_state(State.GRAZE)


func is_dead() -> bool:
	return state == State.DEAD


func info() -> Dictionary:
	return _info


func _set_state(next: State, seconds := 0.0) -> void:
	state = next
	_state_time = seconds if seconds > 0.0 else randf_range(3.0, 9.0)
	match next:
		State.IDLE, State.GRAZE, State.WARN, State.DEAD:
			_want_speed = 0.0
		State.WANDER:
			_want_speed = _info["walk"]
		State.FLEE, State.HUNT:
			_want_speed = _info["run"]


func _physics_process(delta: float) -> void:
	_saved_time += delta
	_skip -= 1
	if _skip > 0:
		return
	delta = _saved_time
	_saved_time = 0.0
	_skip = wildlife.pace_at(global_position)
	_animations.advance(delta)
	if state == State.DEAD:
		return
	if is_puppet:
		_follow_goal(delta)
		return
	_state_time -= delta
	_attack_wait -= delta
	_call_wait -= delta
	_think -= delta
	if _think <= 0.0:
		_think = THINK_EVERY
		_decide()
	_bite(delta)
	_move(delta)
	_animate()


## Client: news from the host.
func follow(at: Vector3, heading: float, speed: float, state_: State) -> void:
	_goal = at
	_want_heading = heading
	_speed = speed
	if state_ == State.DEAD and state != State.DEAD:
		global_position = at
		_die()
	elif state != State.DEAD and state_ != state:
		state = state_
		if state_ in [State.FLEE, State.HUNT]:
			_call()


func _follow_goal(delta: float) -> void:
	if _goal == Vector3.INF:
		return
	_heading = lerp_angle(_heading, _want_heading, 1.0 - exp(-9.0 * delta))
	_goal += forward() * _speed * delta
	var at := global_position.lerp(_goal, 1.0 - exp(-9.0 * delta)) if global_position.distance_to(_goal) < 8.0 else _goal
	_stand(at, delta)
	_animate()


# --- Senses and decisions -----------------------------------------------------------

func _decide() -> void:
	var prey := wildlife.nearest_survivor(global_position)
	var distance := INF
	if prey:
		distance = prey.body.global_position.distance_to(global_position)
	if state == State.FLEE:
		if _state_time <= 0.0 and distance > float(_info["hears"]) * 1.3:
			_set_state(State.IDLE)
		elif prey and distance < 40.0:
			_flee_from(prey.body.global_position, _state_time)
		return
	match _info["temper"]:
		"shy":
			if prey and _notices(prey, distance):
				wildlife.alarm(self, prey.body.global_position)
				return
		"angry":
			if prey and _decide_angry(prey, distance):
				return
		"hunter":
			if prey and _decide_hunter(prey, distance):
				return
	if _state_time <= 0.0:
		_calm()


func _calm() -> void:
	_prey = null
	match randi() % 3:
		0:
			_set_state(State.IDLE)
		1:
			_set_state(State.GRAZE)
		_:
			_set_state(State.WANDER, randf_range(4.0, 10.0))
			_want_heading = _heading + randf_range(-1.8, 1.8)
			var home := wildlife.herd_center(self)
			if home.distance_to(global_position) > 13.0:
				_want_heading = _yaw_to(home)


## Animals hear steps all around and see further ahead of them.
func _notices(prey: Survivor, distance: float) -> bool:
	var range_ := float(_info["hears"]) * prey.noise()
	var to := (prey.body.global_position - global_position).normalized()
	if to.dot(forward()) > 0.35:
		range_ *= 1.35
	return distance < range_


func _decide_angry(prey: Survivor, distance: float) -> bool:
	if _angry or state == State.HUNT:
		if distance > 26.0 or prey.vitals.is_down:
			_angry = false
			_set_state(State.IDLE)
			return false
		_chase(prey, distance)
		return true
	if distance < 7.5:
		_want_heading = _yaw_to(prey.body.global_position)
		if state != State.WARN:
			_set_state(State.WARN, 1.6)
			_call()
		elif _state_time <= 0.0 and distance < 5.5:
			_angry = true
		elif _state_time <= 0.0:
			_set_state(State.WANDER, 4.0)
			_want_heading = _yaw_to(prey.body.global_position) + PI
		return true
	return false


func _decide_hunter(prey: Survivor, distance: float) -> bool:
	if health < float(_info["health"]) * 0.35:
		_flee_from(prey.body.global_position, 9.0)
		return true
	if prey.vitals.is_down or distance > (34.0 if state == State.HUNT else float(_info["hears"]) * prey.noise()):
		if state == State.HUNT:
			_calm()
		return false
	if state != State.HUNT:
		_call()
	var fire := wildlife.world.fire_distance(prey.body.global_position)
	if fire < 7.0 or prey.held == "torch":
		# circles just outside the light
		_prey = prey
		state = State.HUNT
		_state_time = 2.0
		var out := global_position - prey.body.global_position
		out.y = 0.0
		var goal := prey.body.global_position + out.normalized().rotated(Vector3.UP, 0.5) * 10.0
		_want_heading = _yaw_to(goal)
		_want_speed = _info["run"] if distance < 7.0 else _info["walk"]
		return true
	_chase(prey, distance)
	return true


func _chase(prey: Survivor, distance: float) -> void:
	_prey = prey
	state = State.HUNT
	_state_time = 2.0
	_want_heading = _yaw_to(prey.body.global_position)
	_want_speed = 0.0 if distance < ATTACK_RANGE * 0.72 else float(_info["run"])
	if distance < ATTACK_RANGE and _attack_wait <= 0.0:
		_attack_wait = randf_range(1.3, 1.9)
		_bite_at = 0.30
		_animations.play("attack", 0.08)
		if _info["call"] != "":
			_call()


func _bite(delta: float) -> void:
	if _bite_at < 0.0:
		return
	_bite_at -= delta
	if _bite_at < 0.0 and is_instance_valid(_prey) and not _prey.vitals.is_down:
		var to := _prey.body.global_position - global_position
		var wall := wildlife.world.enemies.first_wall(global_position + Vector3.UP * 0.6, _prey.body.global_position + Vector3.UP * 0.6)
		if GlowWall.from_ray(wall):               # bites the wall instead
			GlowWall.from_ray(wall).take(float(_info["damage"]) * 2.0, wall["position"])
		elif to.length() < ATTACK_RANGE * 1.25 and absf(to.y) < 1.5:
			wildlife.world.play("bite", global_position, -2.0)
			_prey.take_hit(_info["damage"], "a " + kind, global_position)


func _flee_from(danger: Vector3, seconds: float) -> void:
	_fear_from = danger
	_set_state(State.FLEE, maxf(seconds, 0.5))
	_want_heading = _yaw_to(danger) + PI + sin(Time.get_ticks_msec() * 0.001 + herd) * 0.4


func scare(danger: Vector3, seconds := 6.0) -> void:
	if state != State.DEAD and not _angry:
		if state != State.FLEE and randf() < 0.5:
			_call()
		_flee_from(danger, seconds)


func _call() -> void:
	if _call_wait <= 0.0 and _info["call"] != "":
		_call_wait = 2.5
		wildlife.world.play(_info["call"], global_position, 0.0, 9.0)


# --- Movement ---------------------------------------------------------------------

func forward() -> Vector3:
	return Vector3(-sin(_heading), 0.0, -cos(_heading))


func _yaw_to(point: Vector3) -> float:
	return atan2(-(point.x - global_position.x), -(point.z - global_position.z))


func _open(yaw: float, ahead: float) -> bool:
	var at := global_position + Vector3(-sin(yaw), 0.0, -cos(yaw)) * ahead
	if absf(at.x) > EDGE or absf(at.z) > EDGE:
		return false
	var terrain := wildlife.world.terrain
	if wildlife.world.is_walled(at, float(_info["radius"]) + 0.2):
		return false
	return terrain.shore_distance(at.x, at.z) > 0.7 and terrain.normal_at(at.x, at.z).y > 0.70


func _move(delta: float) -> void:
	_speed = move_toward(_speed, _want_speed, 9.0 * delta)
	var yaw := _want_heading
	if _want_speed > 0.0:
		var ahead := 2.0 + _speed * 0.35
		for turn: float in [0.0, 0.5, -0.5, 1.0, -1.0, 1.6, -1.6, 2.4, -2.4, PI]:
			if _open(_want_heading + turn, ahead):
				yaw = _want_heading + turn
				break
	var agility := 6.5 if _speed > 2.0 or state == State.HUNT else 2.6
	_heading = lerp_angle(_heading, yaw, 1.0 - exp(-agility * delta))
	var at := global_position + forward() * _speed * delta
	var world := wildlife.world
	var radius: float = float(_info["radius"]) + 0.35
	var tree := world.vegetation.nearest_tree(at, radius)
	if tree >= 0:                                    # slide around the trunk
		var trunk := world.vegetation.tree_positions[tree]
		var out := Vector3(at.x - trunk.x, 0.0, at.z - trunk.z).normalized()
		at = Vector3(trunk.x, 0.0, trunk.z) + out * radius
	if world.terrain.shore_distance(at.x, at.z) < 0.2:
		at = global_position
		_speed = 0.0
	_stand(world.keep_out(at, float(_info["radius"]) + 0.1), delta)


## Puts the animal on the ground at `at`, leaning with the slope.
func _stand(at: Vector3, delta: float) -> void:
	var world := wildlife.world
	at.y = world.terrain.height_at(at.x, at.z)
	_track_distance += Vector2(at.x - global_position.x, at.z - global_position.z).length()
	if _track_distance > float(_info["stride"]):
		_track_distance = 0.0
		wildlife.leave_track(self)
	global_position = at
	# lean with the slope
	var normal := world.terrain.normal_at(at.x, at.z).lerp(Vector3.UP, 0.35).normalized()
	var ahead_dir := forward().slide(normal).normalized()
	var goal := Basis(ahead_dir.cross(normal), normal, -ahead_dir).orthonormalized()
	global_basis = global_basis.orthonormalized().slerp(goal, 1.0 - exp(-12.0 * delta))


func _animate() -> void:
	if _animations.current_animation == "attack":
		return
	if _speed > float(_info["walk"]) * 1.6:
		_animations.play("run", 0.18, _speed / float(_info["run_clip"]))
	elif _speed > 0.12:
		_animations.play("walk", 0.25, _speed / float(_info["walk_clip"]))
	elif state == State.GRAZE:
		_animations.play("graze", 0.5)
	else:
		_animations.play("idle", 0.3)


# --- Being hunted --------------------------------------------------------------------

## Distance along a ray to this animal, or INF. "head" is set for a head hit.
func ray_distance(from: Vector3, direction: Vector3, thickness := 0.0) -> Dictionary:
	var up := global_basis.y
	var ahead := -global_basis.z
	var height: float = _info["height"]
	var length: float = _info["length"]
	var radius: float = float(_info["radius"]) + thickness
	var best := {"distance": INF, "head": false}
	var head_at := global_position + up * height * 1.32 + ahead * length * 1.85 if state != State.GRAZE else global_position + up * height * 0.45 + ahead * length * 2.1
	for part: Array in [[global_position + up * height + ahead * length * 0.8, radius, false], [global_position + up * height, radius, false],
			[global_position + up * height - ahead * length * 0.8, radius, false], [head_at, radius * 0.55 + thickness * 0.4, true]]:
		var to: Vector3 = part[0] - from
		var along := to.dot(direction)
		var off := to.length_squared() - along * along
		var size: float = part[1]
		if along > 0.0 and off < size * size:
			var hit := along - sqrt(size * size - off)
			if hit < best["distance"]:
				best = {"distance": maxf(hit, 0.0), "head": part[2]}
	return best


func take_damage(amount: float, from: Vector3) -> void:
	if state == State.DEAD:
		return
	if is_puppet:
		Net.sync.hurt(false, nid, amount, false, from)
		return
	health -= amount
	if health <= 0.0:
		_die()
		return
	if _info["temper"] == "angry":
		_angry = true
		_call()
	elif _info["temper"] == "shy":
		wildlife.alarm(self, from)


func _die() -> void:
	_set_state(State.DEAD, 1.0)
	global_position.y = wildlife.world.terrain.height_at(global_position.x, global_position.z)
	_animations.play("die", 0.1)
	if _info["call"] != "":
		_call_wait = 0.0
		_call()
	wildlife.on_killed(self)
