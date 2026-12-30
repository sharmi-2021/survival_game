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
const EYE_HEIGHT := 1.52
const SHOULDER := 0.38
const FOV := 66.0
const RUN_FOV := 73.0
const AIM_FOV := 46.0
const AIM_ZOOM := 1.55

var yaw := 0.0
var pitch := deg_to_rad(-9.0)
var zoom := 3.6

var aim := 0.0                       ## 0..1, set by Combat while a weapon is raised.

var _target: PlayerController
var _zoom_now := 3.6
var _height := 0.0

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
	var scaled := motion * speed * GameSettings.look_sensitivity * lerpf(1.0, 0.55, aim)
	yaw = wrapf(yaw - scaled.x, -PI, PI)
	var vertical := scaled.y if GameSettings.invert_y else -scaled.y
	pitch = clampf(pitch + vertical, PITCH_MIN, PITCH_MAX)


## Recoil: a short push upwards, in radians.
func kick(amount: float) -> void:
	pitch = clampf(pitch + amount, PITCH_MIN, PITCH_MAX)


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
	_zoom_now = lerpf(_zoom_now, lerpf(zoom, minf(zoom, AIM_ZOOM), aim), 1.0 - exp(-10.0 * delta))
	var at := _target.get_global_transform_interpolated().origin
	# smooth height only, so steps and bumps do not shake the view
	_height = lerpf(_height, at.y, 1.0 - exp(-16.0 * delta))
	if absf(_height - at.y) > 1.2:
		_height = at.y + signf(_height - at.y) * 1.2
	at.y = _height
	_place(at)
	var running := clampf(inverse_lerp(3.0, PlayerController.RUN_SPEED, _target.horizontal_speed()), 0.0, 1.0)
	camera.fov = lerpf(camera.fov, lerpf(lerpf(FOV, RUN_FOV, running), AIM_FOV, aim), 1.0 - exp((-14.0 if aim > 0.0 else -5.0) * delta))


func _place(at: Vector3) -> void:
	var turn := Basis(Vector3.UP, yaw)
	global_position = at + Vector3.UP * EYE_HEIGHT + turn.x * maxf(SHOULDER * clampf(_zoom_now / 3.0, 0.5, 1.0), 0.66 * aim)
	arm.rotation = Vector3(pitch, yaw, 0.0)
	arm.spring_length = _zoom_now
