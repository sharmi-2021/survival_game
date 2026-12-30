class_name PlayerInput
extends Node
## Turns keyboard, gamepad and touch into one small set of intents.
##
## The controller only reads these fields. In multiplayer the server fills the
## same fields from network packets, so movement code stays identical.

var move := Vector2.ZERO       ## x = right, y = back. Length 0..1.
var run := false
var jump_pressed := false      ## True for the physics tick after a press.
var enabled := true

var _jump_queued := false


func _unhandled_input(event: InputEvent) -> void:
	if enabled and event.is_action_pressed(&"jump") and not event.is_echo():
		_jump_queued = true


func queue_jump() -> void:
	if enabled:
		_jump_queued = true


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
