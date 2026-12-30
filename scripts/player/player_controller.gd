class_name PlayerController
extends CharacterBody3D
## Third-person movement: walk, run, jump, slopes and wading.

signal landed(fall_speed: float)
signal jumped

const WALK_SPEED := 2.3
const RUN_SPEED := 5.6
const ACCELERATION := 11.0
const BRAKING := 14.0
const AIR_CONTROL := 3.0
const AIM_SPEED := 1.5
const TURN_SPEED := 11.0
const JUMP_HEIGHT := 1.15
const RISE_GRAVITY := 17.0
const FALL_GRAVITY := 24.0
const TERMINAL_SPEED := 40.0
const COYOTE_TIME := 0.12      ## You can still jump this long after leaving an edge.
const JUMP_BUFFER := 0.14      ## A jump pressed this early still counts on landing.
const WADE_DEPTH := 1.1        ## Water this deep slows the player the most.

var terrain: ForestTerrain
var water_depth := 0.0
var air_time := 0.0

var _coyote := 0.0
var _buffer := 0.0
var _was_on_floor := true
var _last_fall_speed := 0.0
var _face_time := 0.0

@onready var input: PlayerInput = $Input
@onready var camera_rig: CameraRig = $CameraRig
@onready var visual: PlayerVisual = $Visual
@onready var vitals: Vitals = $Vitals
@onready var survivor: Survivor = $Survivor
@onready var combat: Combat = $Combat
@onready var interactor: Interactor = $Interactor


func _ready() -> void:
	collision_layer = Layers.PLAYERS
	collision_mask = Layers.WORLD | Layers.WALLS
	floor_max_angle = deg_to_rad(47.0)
	floor_snap_length = 0.35
	camera_rig.follow(self)


func teleport(to: Vector3, look_at_point: Vector3) -> void:
	global_position = to
	velocity = Vector3.ZERO
	var direction := look_at_point - to
	var yaw := atan2(-direction.x, -direction.z)
	visual.rotation.y = yaw
	camera_rig.snap(yaw)
	reset_physics_interpolation()


func horizontal_speed() -> float:
	return Vector2(velocity.x, velocity.z).length()


## The way the body looks, level with the ground.
func facing() -> Vector3:
	return -visual.global_basis.z


## Turns the body to where the camera looks, for aiming and striking.
func face_camera() -> void:
	_face_time = 0.35


func is_running() -> bool:
	return input.run and horizontal_speed() > WALK_SPEED * 1.25 and is_on_floor()


func _physics_process(delta: float) -> void:
	input.sample()
	_update_water()
	_update_jump(delta)
	_update_gravity(delta)
	_update_walk(delta)
	_last_fall_speed = -velocity.y
	move_and_slide()
	_check_landing(delta)


func _update_water() -> void:
	water_depth = 0.0
	if terrain == null:
		return
	var surface := terrain.water_surface_at(global_position.x, global_position.z)
	if surface != ForestTerrain.NO_WATER:
		water_depth = maxf(0.0, surface - global_position.y)


func _update_jump(delta: float) -> void:
	_coyote = COYOTE_TIME if is_on_floor() else _coyote - delta
	_buffer = JUMP_BUFFER if input.jump_pressed else _buffer - delta
	if _buffer > 0.0 and _coyote > 0.0 and vitals.stamina >= Vitals.JUMP_COST:
		_buffer = 0.0
		_coyote = 0.0
		var height := JUMP_HEIGHT * (1.0 - 0.6 * _wade_factor())
		velocity.y = sqrt(2.0 * RISE_GRAVITY * height)
		jumped.emit()


func _update_gravity(delta: float) -> void:
	if is_on_floor():
		return
	var gravity := RISE_GRAVITY if velocity.y > 0.0 else FALL_GRAVITY
	velocity.y = maxf(velocity.y - gravity * delta, -TERMINAL_SPEED)


func _update_walk(delta: float) -> void:
	var yaw := camera_rig.yaw
	var direction := Vector3(input.move.x, 0.0, input.move.y).rotated(Vector3.UP, yaw)
	var top_speed := RUN_SPEED if input.run and not vitals.is_winded else WALK_SPEED
	if combat.is_aiming():
		top_speed = AIM_SPEED
	top_speed *= 1.0 - 0.62 * _wade_factor()
	if is_on_floor():   # slower uphill
		var climb := -direction.dot(get_floor_normal())
		top_speed *= clampf(1.0 - climb * 0.7, 0.55, 1.05)
	var target := direction * top_speed
	var flat := Vector3(velocity.x, 0.0, velocity.z)
	var rate := AIR_CONTROL
	if is_on_floor():
		rate = ACCELERATION if direction.length() > 0.05 else BRAKING
	flat = flat.lerp(target, 1.0 - exp(-rate * delta))
	if target == Vector3.ZERO and flat.length() < 0.05:
		flat = Vector3.ZERO
	velocity.x = flat.x
	velocity.z = flat.z
	_face_time -= delta
	if _face_time > 0.0:
		visual.rotation.y = lerp_angle(visual.rotation.y, yaw, 1.0 - exp(-18.0 * delta))
	elif direction.length() > 0.05:
		var facing := atan2(-direction.x, -direction.z)
		visual.rotation.y = lerp_angle(visual.rotation.y, facing, 1.0 - exp(-TURN_SPEED * delta))


func _wade_factor() -> float:
	return clampf(water_depth / WADE_DEPTH, 0.0, 1.0)


func _check_landing(delta: float) -> void:
	var on_floor := is_on_floor()
	if on_floor and not _was_on_floor and air_time > 0.12:
		landed.emit(_last_fall_speed)
	air_time = 0.0 if on_floor else air_time + delta
	_was_on_floor = on_floor


## "water", "rock", "wood" or "ground". Chooses the footstep sound.
func surface_underfoot() -> StringName:
	if water_depth > 0.06:
		return &"water"
	for i in get_slide_collision_count():
		var collision := get_slide_collision(i)
		var body := collision.get_collider() as Node
		if body == null or collision.get_normal().y < 0.6:
			continue
		if body.is_in_group(&"rock"):
			return &"rock"
		if body.is_in_group(&"wood"):
			return &"wood"
	if is_on_floor() and get_floor_normal().y < 0.76:
		return &"rock"
	return &"ground"
