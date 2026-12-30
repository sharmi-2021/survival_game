class_name Gate
extends Node3D
## The end of a stage. Three keys start the motor; the gate needs time, and the
## noise brings enemies, only as many at once as the stage allows. Hold out,
## then walk through.

signal passed

enum State { LOCKED, OPENING, OPEN }

const KEYS := 3
const OPEN_SECONDS := 80.0
const HOLD_RANGE := 30.0             ## The motor stops when everybody is further away.

var world: SurvivalWorld
var state := State.LOCKED
var progress := 0.0                   ## Seconds the motor has run.
var commander: Enemy

var _doors: Array[MeshInstance3D] = []
var _wave := 0
var _coming: Array[String] = []        ## Called, but waiting until there is room.
var _sent: Array[Enemy] = []
var _waves: Array = Campaign.info()["waves"]
var _siren := AudioStreamPlayer3D.new()
var _blocker: StaticBody3D
var _slide := 0.0


func _ready() -> void:
	var frame := MeshInstance3D.new()
	frame.mesh = ItemDb.mesh("gate_frame")
	add_child(frame)
	for side: float in [-1.0, 1.0]:
		var door := MeshInstance3D.new()
		door.mesh = ItemDb.mesh("gate_door")
		door.position = Vector3(side * 1.25, 0.0, 0.46)
		add_child(door)
		_doors.append(door)
		SurvivalWorld.block(self, Vector3(4.6, 4.6, 0.75), Vector3(side * 4.8, 2.3, 0.0))
	SurvivalWorld.block(self, Vector3(5.0, 4.4, 0.3), Vector3(0.0, 2.2, 0.0))
	_blocker = get_child(get_child_count() - 1)
	_siren.stream = SoundBank.stream("siren", true)
	_siren.unit_size = 14.0
	_siren.max_distance = 170.0
	_siren.volume_db = -5.0
	_siren.bus = &"Effects"
	_siren.position.y = 5.0
	add_child(_siren)
	var box := world.register(Interactable.new(front(), _prompt, func(s: Survivor) -> void: start(s), 1.0, 3.2))
	box.gesture = ""


## In front of the gate, on the side the players come from.
func front() -> Vector3:
	return world.ground(global_position - global_basis.z * 2.2)


func _prompt(s: Survivor) -> String:
	if state != State.LOCKED:
		return ""
	var keys := s.inventory.count("gate_key")
	return "Open the gate" if keys >= KEYS else "The gate needs %d keys. You have %d" % [KEYS, keys]


func start(survivor: Survivor) -> bool:
	if state != State.LOCKED or survivor.inventory.count("gate_key") < KEYS:
		return false
	if Net.is_client():
		Net.sync.ask("gate")
	else:
		begin()
	survivor.note("gate_started")
	return true


## The motor starts. The keys are shared, so everybody's are used up.
func begin() -> void:
	if state == State.LOCKED:
		_start_motor()
		world.tell("The gate is opening. Stay close and hold out", "gate_key")


func _start_motor() -> void:
	state = State.OPENING
	for survivor: Survivor in world.wildlife.survivors():
		survivor.inventory.remove("gate_key", mini(KEYS, survivor.inventory.count("gate_key")))
	_siren.play()
	world.play("gate", global_position, 2.0, 14.0)


## Client: what the host says.
func follow(state_: State, progress_: float) -> void:
	progress = progress_
	if state_ == State.OPENING and state == State.LOCKED:
		_start_motor()
	elif state_ == State.OPEN and state != State.OPEN:
		open()


func seconds_left() -> int:
	return ceili(maxf(0.0, OPEN_SECONDS - progress))


## What to do now, for the goal line.
func status() -> String:
	match state:
		State.OPENING:
			if not _is_guarded():
				return "The motor stopped. Go back to the gate"
			if seconds_left() > 0:
				return "Hold the gate: %d seconds" % seconds_left()
			return "Defeat the commander" if commander else "Beat the last enemies here"
		State.OPEN:
			return "Go through the gate"
	return "Open the gate in the north with the 3 keys"


func _is_guarded() -> bool:
	var survivor := world.wildlife.nearest_survivor(global_position)
	return survivor != null and survivor.body.global_position.distance_to(global_position) < HOLD_RANGE


func _physics_process(delta: float) -> void:
	match state:
		State.OPENING:
			if Net.is_client():
				return
			if _is_guarded():
				progress += delta
			while _wave < _waves.size() and progress >= float(_waves[_wave][0]):
				_coming.assign(_waves[_wave][1] + _coming)
				_wave += 1
			_send_next()
			if progress >= OPEN_SECONDS and not "commander" in _coming and (commander == null or commander.is_dead()):
				open()
		State.OPEN:
			if _slide < 1.0:
				_slide = minf(1.0, _slide + delta / 2.6)
				for i in 2:
					_doors[i].position.x = ([-1.0, 1.0][i] as float) * (1.25 + 2.45 * smoothstep(0.0, 1.0, _slide))
			if Net.is_client():
				return
			for survivor: Survivor in world.wildlife.survivors():
				if survivor.world != world or survivor.vitals.is_down:
					continue
				var local := to_local(survivor.body.global_position)
				if absf(local.x) < 2.6 and local.z > 0.5 and local.z < 6.0:
					set_physics_process(false)
					survivor.note("stage_done")
					passed.emit()
					return


func _send_next() -> void:
	_sent = _sent.filter(func(e: Enemy) -> bool: return is_instance_valid(e) and not e.is_dead())
	if _coming.is_empty() or _sent.size() >= world.enemies.fighters:
		return
	for enemy in world.enemies.raid([_coming.pop_front()], front(), 34.0):
		_sent.append(enemy)
		if enemy.kind == "commander":
			commander = enemy
			world.tell("The commander is here", "")
			world.play("shout_1", front(), 3.0, 20.0)


func open() -> void:
	state = State.OPEN
	_siren.stop()
	_blocker.queue_free()
	world.play("gate", global_position, 4.0, 18.0, 0.9)
	if not Net.is_client():
		world.tell("The gate is open. Go through", "gate_key")
	for survivor: Survivor in world.wildlife.survivors():
		survivor.note("gate_open")
