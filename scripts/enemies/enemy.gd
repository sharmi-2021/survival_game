class_name Enemy
extends Node3D
## An armed bandit with a life: looks for food, sits at the fire, sleeps in a
## tent. Shoots at players after seeing them, or when shot at. Moves on the
## terrain height like the animals.

signal jumped                         # PlayerVisual listens to these on every body
signal landed(speed: float)

enum State { PATROL, SEARCH, FIGHT, DEAD }

## burst = shots in a row, rest = seconds between bursts, spread in degrees,
## near/far = distance they like to fight at.
const KINDS := {
	"scout": {"name": "Scout", "health": 65.0, "gun": "mp40", "damage": 6.0, "burst": 5, "rest": 1.3, "spread": 3.4, "near": 9.0, "far": 18.0, "speed": 4.6, "outfit": Color(0.62, 0.46, 0.36)},
	"soldier": {"name": "Soldier", "health": 100.0, "gun": "ak47", "damage": 9.0, "burst": 4, "rest": 1.6, "spread": 2.5, "near": 14.0, "far": 28.0, "speed": 3.9, "outfit": Color(0.42, 0.44, 0.50)},
	"raider": {"name": "Raider", "health": 115.0, "gun": "shotgun", "damage": 6.0, "pellets": 6, "burst": 1, "rest": 1.1, "spread": 4.4, "near": 4.0, "far": 10.0, "speed": 5.0, "outfit": Color(0.55, 0.28, 0.24)},
	"sniper": {"name": "Sniper", "health": 75.0, "gun": "sniper", "damage": 42.0, "burst": 1, "rest": 3.6, "spread": 0.9, "near": 34.0, "far": 60.0, "speed": 3.2, "outfit": Color(0.44, 0.52, 0.34)},
	"leader": {"name": "Leader", "health": 190.0, "gun": "m4", "damage": 9.0, "burst": 5, "rest": 1.2, "spread": 2.0, "near": 12.0, "far": 26.0, "speed": 4.2, "outfit": Color(0.70, 0.16, 0.13), "helmet": true, "vest": true},
	"commander": {"name": "Commander", "health": 420.0, "gun": "machine_gun", "damage": 8.0, "burst": 12, "rest": 1.9, "spread": 2.6, "near": 9.0, "far": 24.0, "speed": 3.6, "outfit": Color(0.16, 0.15, 0.17), "helmet": true, "vest": true},
}
const THINK_EVERY := 0.22
const DRAW_RANGE := 120.0
const SIGHT := 46.0                   ## Metres on a clear day, straight ahead.
const LOSE_AFTER := 9.0
const EDGE := 124.0
const TENT_DOOR := 1.45               ## Sleepers lie with the head out of the door.

enum Job { WALK, GATHER, SIT, SLEEP }

var kind := "soldier"
var force: EnemyForce
var skill := 1.0
var health := 100.0
var state := State.PATROL
var home := Vector3.ZERO              ## Patrols walk around here.
var roam := 9.0
var is_hunter := false                ## Called by the noise of the gate: knows where the player is.
var is_visitor := false               ## Walks past at night, gone in the morning.
var is_walker := false                ## Lives alone in the forest.
var camp := -1                        ## Which camp is home, or -1.
var job := Job.WALK
var job_at := Vector3.INF             ## Where the job is done.
var key_holder := false
var nid := 0                          ## The same on every device.
var is_puppet := false                ## Shows what the host says, thinks nothing.

# read by PlayerVisual
var velocity := Vector3.ZERO
var air_time := 0.0
var stance: PlayerController.Stance = PlayerController.Stance.STAND
var visual := PlayerVisual.new()

var _info: Dictionary
var _think := 0.0
var _heading := 0.0
var _aim := 0.0
var _pitch := 0.0
var _target: Survivor
var _sees := false
var _at_wall := false                  ## The player hides behind a glow wall: shoot it to pieces.
var _alert := 0.0                     ## 0..1, grows while the player is in view.
var _last_seen := Vector3.ZERO
var _unseen := 0.0
var _goal := Vector3.INF
var _goal_wait := 0.0
var _job_left := 0.0                  ## Seconds at the place of the job.
var _job_turn := 0.0                  ## Where to look meanwhile.
var _gather_wait := 0.0
var _gathers := false                 ## Told to the clients.
var _burst := 0
var _shot_wait := 1.0
var _steady := 0.0                    ## Seconds the target has been in the sights.
var _dodge := 0.0
var _told := Vector3.ZERO              ## Puppet: heading, speed and pitch from the host.
var _skip := 0
var _saved_time := 0.0


func _ready() -> void:
	_info = KINDS[kind]
	health = _info["health"]
	visual.name = "Visual"
	visual.outfit = _info["outfit"]
	visual.stepped = true
	add_child(visual)
	visual.set_held(_info["gun"])
	if _info.get("helmet", false):
		visual.set_worn("head", "helmet")
	if _info.get("vest", false):
		visual.set_worn("body", "vest")
	_heading = randf() * TAU
	visual.rotation.y = _heading
	_think = randf() * THINK_EVERY
	if home == Vector3.ZERO:
		home = position


# --- What PlayerVisual asks -----------------------------------------------------------

func horizontal_speed() -> float:
	return Vector2(velocity.x, velocity.z).length()


func is_down() -> bool:
	return state == State.DEAD


func grounded() -> bool:
	return true


func arrows() -> int:
	return 0


func ground_normal() -> Vector3:
	return force.world.terrain.normal_at(global_position.x, global_position.z)


func surface_underfoot() -> StringName:
	return &"ground"


# --- Asked by the player's weapons -----------------------------------------------------

func is_dead() -> bool:
	return state == State.DEAD


func info() -> Dictionary:
	return {"height": [1.1, 0.75, 0.22][stance]}


func title() -> String:
	return _info["name"]


func facing() -> Vector3:
	return Vector3(-sin(_heading), 0.0, -cos(_heading))


func ray_distance(from: Vector3, direction: Vector3, thickness := 0.0) -> Dictionary:
	return BodyShape.hit(from, direction, global_position, facing(), stance, thickness)


func after_armor(amount: float, head: bool) -> float:
	return amount * (0.7 if _info.get("vest" if not head else "helmet", false) else 1.0)


func take_damage(amount: float, from: Vector3, head := false) -> void:
	if state == State.DEAD:
		return
	if is_puppet:
		force.world.play("groan", global_position + Vector3.UP, -4.0)
		Net.sync.hurt(true, nid, amount, head, from)
		return
	health -= after_armor(amount, head)
	force.world.play("groan", global_position + Vector3.UP, -4.0)
	if health <= 0.0:
		_die()
		return
	_last_seen = force.world.ground(from)
	_unseen = 0.0
	_dodge = 1.0
	_goal_wait = 0.0
	if state != State.FIGHT:
		_start_fight(true)


# --- Thinking -----------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	_saved_time += delta
	_skip -= 1
	if _skip > 0:
		return
	delta = _saved_time
	_saved_time = 0.0
	_skip = force.world.wildlife.pace_at(global_position)
	if state == State.DEAD:
		velocity = Vector3.ZERO
		visual.step(delta)
		return
	if is_puppet:
		_follow_goal(delta)
		if _gathers:
			_gather(delta)
		visual.step(delta)
		return
	_think -= delta
	if _think <= 0.0:
		_think += THINK_EVERY
		_look()
		_decide()
	_move(delta)
	_shoot(delta)
	var want_aim := 1.0 if state == State.FIGHT and (_sees or _at_wall) and velocity.length() < 3.0 else 0.0
	_aim = move_toward(_aim, want_aim, delta / 0.3)
	visual.set_aim("rifle", _aim, _pitch, 0.0)
	visual.step(delta)


## Client: news from the host.
func follow(at: Vector3, heading: float, speed: float, flags: int, share: float, pitch: float) -> void:
	var next := (flags & 3) as State
	stance = ((flags >> 2) & 3) as PlayerController.Stance
	key_holder = bool(flags & 16)
	_sees = bool(flags & 32)
	_gathers = bool(flags & 64)
	health = share * float(_info["health"])
	home = at
	_goal = at
	_told = Vector3(heading, speed, pitch)
	if next == state:
		return
	if next == State.DEAD:
		global_position = at
		force.world.play("groan", at + Vector3.UP, -2.0)
		visual.set_aim("rifle", 0.0, 0.0, 0.0)
		visual.set_held("")
	elif next == State.FIGHT:
		force.world.play("shout_%d" % randi_range(1, 2), at + Vector3.UP * 1.5, 2.0, 12.0, randf_range(0.85, 1.1))
	state = next


func _follow_goal(delta: float) -> void:
	if _goal == Vector3.INF:
		return
	var way := _goal - global_position
	way.y = 0.0
	velocity = velocity.lerp((way * 5.0).limit_length(7.0) if way.length() > 0.12 else Vector3.ZERO, 1.0 - exp(-8.0 * delta))
	var at := global_position.lerp(_goal, 1.0 - exp(-7.0 * delta)) if way.length() < 8.0 else _goal
	at.y = force.world.terrain.height_at(at.x, at.z)
	global_position = at
	_heading = lerp_angle(_heading, _told.x, 1.0 - exp(-9.0 * delta))
	visual.rotation.y = _heading
	_aim = move_toward(_aim, 1.0 if state == State.FIGHT and _sees and _told.y < 3.0 else 0.0, delta / 0.3)
	visual.set_aim("rifle", _aim, _told.z, 0.0)


func _look() -> void:
	_target = force.nearest_survivor(global_position)
	_sees = false
	_at_wall = false
	if _target == null:
		_alert = 0.0
		return
	var body := _target.body
	var eye := global_position + Vector3.UP * (1.55 if stance == PlayerController.Stance.STAND else 1.1)
	var chest := BodyShape.chest(body.global_position, body.facing(), body.stance)
	var to := chest - eye
	var distance := to.length()
	var reach := SIGHT * force.eyes * force.world.sight() * _target.visibility()
	if job == Job.SLEEP and _job_left > 0.0 and state == State.PATROL:
		reach *= 0.12                      # asleep
	if state == State.FIGHT:
		reach = maxf(reach * 1.7, 14.0)
	elif is_hunter:
		reach *= 1.3
	var ahead := facing().dot(to / maxf(distance, 0.01))
	if ahead < 0.25 and state != State.FIGHT:
		reach *= 0.22                      # only what happens right behind them
	if distance < maxf(reach, float(_info["far"]) * (1.2 if state == State.FIGHT else 0.0)):
		var wall := force.first_wall(eye, chest)
		_sees = wall.is_empty()
		_at_wall = state == State.FIGHT and GlowWall.from_ray(wall) != null
	if _sees:
		_last_seen = body.global_position
		_unseen = 0.0
		_alert = minf(1.0, _alert + THINK_EVERY * lerpf(0.75, 1.0, force.eyes - 0.25) * lerpf(2.6, 0.55, clampf(distance / maxf(reach, 1.0), 0.0, 1.0)))
	else:
		_unseen += THINK_EVERY
		_steady = 0.0
		if state == State.PATROL:
			_alert = maxf(0.0, _alert - THINK_EVERY * 0.25)
			if distance < 9.0 * _target.noise() * (1.0 - 0.4 * force.world.rain()):
				hear(body.global_position)


func _decide() -> void:
	match state:
		State.PATROL:
			if is_hunter and _target:
				hear(_target.body.global_position)
			if state != State.PATROL:
				return
			if _alert >= 1.0:
				_start_fight()
			elif _alert > 0.45 and _job_left > 0.0:      # looks up from the work
				stance = PlayerController.Stance.STAND
				_job_left = minf(_job_left, 1.0)
				var to := _last_seen - global_position
				_job_turn = atan2(-to.x, -to.z)
			else:
				_live()
		State.SEARCH:
			stance = PlayerController.Stance.STAND
			if _alert >= 0.7 and _sees:
				_start_fight()
				return
			if is_hunter and _target and _unseen > 3.0:
				_last_seen = _target.body.global_position      # raiders follow the trail
			_goal_wait -= THINK_EVERY
			if _goal_wait <= 0.0:
				_goal_wait = randf_range(3.0, 6.0)
				_goal = _last_seen if global_position.distance_to(_last_seen) > 5.0 else force.free_spot(_last_seen, 5.0, 14.0)
			if _unseen > (26.0 if force.eyes >= 1.0 else 15.0) and not is_hunter:
				state = State.PATROL
				_alert = 0.0
				_goal = Vector3.INF
		State.FIGHT:
			_decide_fight()


## The day of somebody who has not noticed a player.
func _live() -> void:
	_goal_wait -= THINK_EVERY
	if _goal != Vector3.INF and _goal_wait > 0.0:         # on the way
		stance = PlayerController.Stance.STAND
	elif _job_left > 0.0:
		if job_at != Vector3.INF and global_position.distance_to(job_at) > 2.0:
			_job_left = 0.0                                 # never got there
			return
		_job_left -= THINK_EVERY
		stance = [PlayerController.Stance.STAND, PlayerController.Stance.CROUCH, PlayerController.Stance.CROUCH, PlayerController.Stance.PRONE][job] as PlayerController.Stance
		_gathers = job == Job.GATHER
		if _gathers:
			_gather(THINK_EVERY)
	else:
		_find_job()


func _find_job() -> void:
	stance = PlayerController.Stance.STAND
	_gathers = false
	_goal_wait = 40.0
	_job_turn = randf() * TAU
	var luck := randf()
	if camp >= 0 and luck < 0.40:
		job = Job.SIT
		_job_left = randf_range(12.0, 26.0)
		var turn := randf() * TAU
		job_at = force.world.ground(home + Vector3(sin(turn), 0.0, cos(turn)) * 2.1)
		_job_turn = turn                                  # faces the fire
	elif camp >= 0 and luck < (0.62 if not force.world.is_night() else 0.85) and camp * 2 + 1 < force.tents.size():
		var tent := force.tents[camp * 2 + randi() % 2]
		var door := force.world.ground(tent * Vector3(0.0, 0.0, -TENT_DOOR))
		if not force.is_tent_free(door, self):
			return
		job = Job.SLEEP
		_job_left = randf_range(25.0, 50.0)
		job_at = door
		_job_turn = tent.basis.get_euler().y
	elif luck < 0.90:
		job = Job.GATHER
		_job_left = randf_range(5.0, 9.0)
		job_at = force.free_spot(home, 4.0, roam)
	else:
		job = Job.WALK
		_job_left = randf_range(2.0, 5.0)
		job_at = force.free_spot(home, 4.0, roam)
	_goal = job_at


## Picks things from the ground.
func _gather(delta: float) -> void:
	_gather_wait -= delta
	if _gather_wait <= 0.0 and velocity.length() < 0.4:
		_gather_wait = randf_range(2.0, 3.2)
		visual.play_action("gather")


func _leave_job() -> void:
	_job_left = 0.0
	_gathers = false
	job_at = Vector3.INF
	job = Job.WALK
	stance = PlayerController.Stance.STAND


## Enough others are after the player: go somewhere else.
func step_back() -> void:
	_leave_job()
	state = State.PATROL
	_alert = 0.0
	_burst = 0
	var away := global_position - _last_seen
	away.y = 0.0
	_job_left = 6.0
	job_at = force.free_spot(global_position + away.normalized() * 16.0, 0.0, 5.0)
	_goal = job_at
	_goal_wait = 14.0


func _decide_fight() -> void:
	if _target == null or _unseen > LOSE_AFTER:
		state = State.SEARCH
		_goal_wait = 0.0
		return
	_goal_wait -= THINK_EVERY
	if _goal_wait > 0.0:
		return
	_goal_wait = randf_range(2.2, 4.4)
	var there := _last_seen
	var out := global_position - there
	out.y = 0.0
	var distance := out.length()
	if not _sees and _unseen > 1.2:                      # come and look, from the side
		_goal = force.free_spot(there + out.normalized().rotated(Vector3.UP, randf_range(-1.1, 1.1)) * minf(distance, 9.0), 0.0, 4.0)
		stance = PlayerController.Stance.STAND
		return
	var want := randf_range(_info["near"], _info["far"])
	if distance > float(_info["near"]) and distance < float(_info["far"]) and randf() < 0.45 and _dodge <= 0.0:
		_goal = Vector3.INF                                  # a good place: stay and shoot
		stance = PlayerController.Stance.CROUCH if randf() < 0.6 else PlayerController.Stance.STAND
		return
	_dodge = 0.0
	stance = PlayerController.Stance.STAND
	_goal = force.free_spot(there + out.normalized().rotated(Vector3.UP, randf_range(-0.8, 0.8)) * want, 0.0, 3.0)


func _start_fight(must := false) -> void:
	if state == State.DEAD:
		return
	if state != State.FIGHT and not force.make_room(self, must or kind == "commander"):
		if job_at == Vector3.INF or _goal == Vector3.INF:
			step_back()
		return
	_leave_job()
	if state != State.FIGHT:
		force.world.play("shout_%d" % randi_range(1, 2), global_position + Vector3.UP * 1.5, 2.0, 12.0, randf_range(0.85, 1.1))
	state = State.FIGHT
	_alert = 1.0
	_goal_wait = randf_range(0.2, 0.9)
	_shot_wait = maxf(_shot_wait, randf_range(0.6, 1.1) / skill)
	force.call_for_help(self, _last_seen)


## A noise or a shout: go and look.
func hear(at: Vector3) -> void:
	if state == State.PATROL and not force.make_room(self, kind == "commander"):
		return
	if state == State.PATROL or state == State.SEARCH:
		_last_seen = force.world.ground(at)
		if state == State.PATROL:
			_leave_job()
			_unseen = 0.0
			_goal_wait = randf_range(0.2, 1.0)
			_goal = Vector3.INF
		state = State.SEARCH


func is_fighting() -> bool:
	return state == State.FIGHT


# --- Moving -----------------------------------------------------------------------------------

func _open(yaw: float, ahead: float) -> bool:
	var at := global_position + Vector3(-sin(yaw), 0.0, -cos(yaw)) * ahead
	if maxf(absf(at.x), absf(at.z)) > EDGE:
		return false
	var terrain := force.world.terrain
	if force.world.is_walled(at, 0.45):
		return false
	return terrain.shore_distance(at.x, at.z) > -2.0 and terrain.normal_at(at.x, at.z).y > 0.72


func _move(delta: float) -> void:
	var want := 0.0
	var way := _heading
	if _goal != Vector3.INF:
		var to := _goal - global_position
		to.y = 0.0
		if to.length() < (0.9 if state != State.PATROL else 0.35):
			_goal = Vector3.INF
		else:
			way = atan2(-to.x, -to.z)
			want = 1.35 if state == State.PATROL else float(_info["speed"]) * (0.72 if state == State.SEARCH else 1.0)
			if state == State.FIGHT and _sees:
				want = minf(want, 2.7)                          # slow enough to shoot
			for turn: float in [0.0, 0.5, -0.5, 1.0, -1.0, 1.6, -1.6, 2.4, -2.4]:
				if _open(way + turn, 1.6 + want * 0.3):
					way += turn
					break
	var direction := Vector3(-sin(way), 0.0, -cos(way))
	var world := force.world
	want *= 1.0 - 0.5 * clampf(-world.terrain.shore_distance(global_position.x, global_position.z), 0.0, 1.0)
	velocity = velocity.lerp(direction * want, 1.0 - exp(-8.0 * delta))
	var at := global_position + velocity * delta
	var tree := world.vegetation.nearest_tree(at, 0.62)
	if tree >= 0:
		var trunk := world.vegetation.tree_positions[tree]
		var out := Vector3(at.x - trunk.x, 0.0, at.z - trunk.z).normalized()
		at = Vector3(trunk.x, 0.0, trunk.z) + (out + out.cross(Vector3.UP) * 0.06).normalized() * 0.62
	at = world.keep_out(force.keep_apart(self, at), 0.4)
	at.y = world.terrain.height_at(at.x, at.z)
	global_position = at
	# look at the target in a fight, otherwise where the feet go
	var yaw := way if velocity.length() > 0.3 else _heading
	if state == State.PATROL and _goal == Vector3.INF and _job_left > 0.0:
		yaw = _job_turn
	if state == State.FIGHT:
		var to := _last_seen - at
		if velocity.length() < 3.0:
			yaw = atan2(-to.x, -to.z)
		_pitch = lerpf(_pitch, atan2(to.y, Vector2(to.x, to.z).length()), 1.0 - exp(-6.0 * delta))
	_heading = lerp_angle(_heading, yaw, 1.0 - exp(-7.0 * delta))
	visual.rotation.y = _heading


# --- Shooting -----------------------------------------------------------------------------------

func _shoot(delta: float) -> void:
	_shot_wait -= delta
	if state != State.FIGHT or not (_sees or _at_wall) or _target == null or _aim < 0.95:
		return
	_steady += delta
	if _shot_wait > 0.0:
		return
	var gun := ItemDb.get_item(_info["gun"])
	if _burst <= 0:
		_burst = int(_info["burst"])
	_burst -= 1
	_shot_wait = float(gun["rate"]) * 1.15 if _burst > 0 else float(_info["rest"]) * randf_range(0.8, 1.35) / skill
	var body := _target.body
	var from := global_position + Vector3.UP * (1.42 if stance == PlayerController.Stance.STAND else 1.0) + facing() * 0.45
	var goal := BodyShape.chest(body.global_position, body.facing(), body.stance)
	# the first shots go wide; a moving, dodging target stays hard to hit
	var spread := float(_info["spread"]) / skill * lerpf(1.9, 0.8, clampf(_steady / 3.0, 0.0, 1.0)) * (1.0 + 0.22 * body.horizontal_speed())
	spread *= lerpf(1.25, 1.0, force.world.sight())
	force.fire(self, from, goal, deg_to_rad(spread), _info, gun)


func _die() -> void:
	state = State.DEAD
	stance = PlayerController.Stance.STAND
	visual.set_aim("rifle", 0.0, 0.0, 0.0)
	visual.set_held("")
	force.on_killed(self)
