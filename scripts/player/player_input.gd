class_name PlayerInput
extends Node
## Turns keyboard, mouse, gamepad and touch into one small set of intents.
##
## The controller only reads these fields. In multiplayer the server fills the
## same fields from network packets, so movement code stays identical.

signal belt_pressed(slot: int)
signal belt_step(step: int)
signal stance_pressed(stance: int)     ## 1 = sit, 2 = lie
signal light_pressed
signal quick_pressed(what: String)     ## "reload", "hunger", "thirst", "health", "cook" or "wall"

const QUICK := {&"reload": "reload", &"quick_eat": "hunger", &"quick_drink": "thirst", &"quick_heal": "health", &"quick_cook": "cook", &"quick_wall": "wall"}

var move := Vector2.ZERO       ## x = right, y = back. Length 0..1.
var run := false
var jump_pressed := false      ## True for the physics tick after a press.
var attack_held := false
var aim_held := false
var interact_held := false
var enabled := true:           ## False while a menu is open or the player is down.
	set(value):
		enabled = value
		if not value:
			release_hands()

var _jump_queued := false


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_released(&"attack"):
		attack_held = false
	elif event.is_action_released(&"aim"):
		aim_held = false
	elif event.is_action_released(&"interact"):
		interact_held = false
	if not enabled or event.is_echo():
		return
	# Without a captured mouse a click belongs to the interface.
	if event is InputEventMouseButton and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return
	if event.is_action_pressed(&"jump"):
		_jump_queued = true
	elif event.is_action_pressed(&"attack"):
		attack_held = true
	elif event.is_action_pressed(&"aim"):
		aim_held = true
	elif event.is_action_pressed(&"interact"):
		interact_held = true
	elif event.is_action_pressed(&"belt_next"):
		belt_step.emit(1)
	elif event.is_action_pressed(&"crouch"):
		stance_pressed.emit(1)
	elif event.is_action_pressed(&"prone"):
		stance_pressed.emit(2)
	elif event.is_action_pressed(&"light"):
		light_pressed.emit()
	else:
		for action: StringName in QUICK:
			if event.is_action_pressed(action):
				quick_pressed.emit(QUICK[action])
		for slot in Survivor.BELT_SLOTS:
			if event.is_action_pressed("belt_%d" % (slot + 1)):
				belt_pressed.emit(slot)


func queue_jump() -> void:
	if enabled:
		_jump_queued = true


func release_hands() -> void:
	attack_held = false
	aim_held = false
	interact_held = false


## Called by the controller at the start of every physics tick.
func sample() -> void:
	if not enabled:
		move = Vector2.ZERO
		run = false
		jump_pressed = false
		_jump_queued = false
		return
	move = Input.get_vector(&"move_left", &"move_right", &"move_forward", &"move_back")
	run = Input.is_action_pressed(&"run")
	jump_pressed = _jump_queued
	_jump_queued = false
