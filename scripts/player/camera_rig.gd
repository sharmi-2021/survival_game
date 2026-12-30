class_name CameraRig
extends Node3D
## Orbit camera behind the player: mouse, gamepad and touch look, zoom,
## collision with the world, and a wider view while running.

const MOUSE_SPEED := 0.0024          ## Radians per pixel.
const TOUCH_SPEED := 0.0052
const STICK_SPEED := 2.8             ## Radians per second.
const PITCH_MIN := deg_to_rad(-68.0)
const PITCH_MAX := deg_to_rad(38.0)
const ZOOM_MIN := 1.7
const ZOOM_MAX := 6.0
const SHOULDER := 0.38
const FOV := 66.0
const RUN_FOV := 73.0
const RAISED_FOV := 60.0             ## Gun raised, but not looking along the sights.
const RAISED_ZOOM := 2.7
const SIGHT_ZOOM := 1.55

var yaw := 0.0
var pitch := deg_to_rad(-9.0)
var zoom := 3.6

# set by Combat
var aim := 0.0                       ## 0..1, weapon raised.
var ads := 0.0                       ## 0..1, looking along the sights.
var sight_fov := 46.0
var scoped := false                  ## Looking through a scope: the camera sits at the eye.

var _target: PlayerController
var _zoom_now := 3.6
var _height := 0.0
var _eye := 1.52

@onready var arm: SpringArm3D = $SpringArm3D
@onready var camera: Camera3D = $SpringArm3D/Camera3D


func _ready() -> void:
	top_level = true
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	arm.collision_mask = Layers.WORLD
	arm.margin = 0.12


func follow(target: PlayerController) -> void:
	_target = target
	arm.add_excluded_object(target.get_rid())


func snap(new_yaw: float) -> void:
	yaw = new_yaw
	_height = _target.global_position.y
	_place(_target.global_position)


## `motion` is in screen pixels.
func add_look(motion: Vector2, speed: float) -> void:
	var scaled := motion * speed * GameSettings.look_sensitivity * lerpf(1.0, 0.8, aim) * clampf(camera.fov / FOV, 0.15, 1.0)
	yaw = wrapf(yaw - scaled.x, -PI, PI)
	var vertical := scaled.y if GameSettings.invert_y else -scaled.y
	pitch = clampf(pitch + vertical, PITCH_MIN, PITCH_MAX)


## Recoil: a short push upwards, in radians. `side` is the sideways share.
func kick(amount: float, side := 0.0) -> void:
	nudge(Vector2(amount * side, amount))


## Turns by a small yaw and pitch, in radians.
func nudge(turn: Vector2) -> void:
	yaw = wrapf(yaw + turn.x, -PI, PI)
	pitch = clampf(pitch + turn.y, PITCH_MIN, PITCH_MAX)


func add_zoom(amount: float) -> void:
	zoom = clampf(zoom + amount, ZOOM_MIN, ZOOM_MAX)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		add_look(event.screen_relative, MOUSE_SPEED)
	elif event.is_action_pressed(&"zoom_in"):
		add_zoom(-0.4)
	elif event.is_action_pressed(&"zoom_out"):
		add_zoom(0.4)


func _process(delta: float) -> void:
	if _target == null:
		return
	var stick := Input.get_vector(&"look_left", &"look_right", &"look_up", &"look_down")
	if stick != Vector2.ZERO:
		add_look(stick * delta, STICK_SPEED)
	var near := lerpf(minf(zoom, RAISED_ZOOM), minf(zoom, SIGHT_ZOOM), ads)
	_zoom_now = 0.0 if scoped else lerpf(_zoom_now, lerpf(zoom, near, aim), 1.0 - exp(-10.0 * delta))
	var at := _target.get_global_transform_interpolated().origin
	# smooth height only, so steps and bumps do not shake the view
	_height = lerpf(_height, at.y, 1.0 - exp(-16.0 * delta))
	if absf(_height - at.y) > 1.2:
		_height = at.y + signf(_height - at.y) * 1.2
	at.y = _height
	_eye = lerpf(_eye, _target.eye_height(), 1.0 - exp(-9.0 * delta))
	_place(at)
	var running := clampf(inverse_lerp(3.0, PlayerController.RUN_SPEED, _target.horizontal_speed()), 0.0, 1.0)
	var sight := RAISED_FOV if sight_fov < 20.0 and not scoped else sight_fov
	var raised := lerpf(RAISED_FOV, sight, ads)
	camera.fov = lerpf(camera.fov, lerpf(lerpf(FOV, RUN_FOV, running), raised, aim), 1.0 - exp((-14.0 if aim > 0.0 else -5.0) * delta))


func _place(at: Vector3) -> void:
	var turn := Basis(Vector3.UP, yaw)
	global_position = at + Vector3.UP * _eye + turn.x * (0.0 if scoped else maxf(SHOULDER * clampf(_zoom_now / 3.0, 0.5, 1.0), lerpf(0.9, 0.7, ads) * aim))
	arm.rotation = Vector3(pitch, yaw, 0.0)
	arm.spring_length = _zoom_now
	# the arm looks for obstacles once per game step, so check the ground every frame
	if _target.terrain and not scoped:
		var eye := camera.global_position
		var ground: float = _target.terrain.height_at(eye.x, eye.z) + 0.15
		if eye.y < ground:
			camera.global_position.y = ground
