class_name BuiltTent
extends Node3D
## A tent. By day you rest in it; at night you sleep until the morning, if no
## enemy is after you. You also wake up here after losing a life.

const REST_EVERY := 90.0

var world: SurvivalWorld
var _ready_at := 0


func _ready() -> void:
	var cloth := MeshInstance3D.new()
	cloth.mesh = ItemDb.mesh("tent")
	add_child(cloth)
	SurvivalWorld.block(self, Vector3(2.0, 1.1, 2.3), Vector3(0.0, 0.55, 0.1))
	world.home = self
	var thing := world.register(Interactable.new(global_position, _prompt, _use, 1.2, 3.0))
	thing.gesture = ""


func door() -> Vector3:
	return world.ground(global_position - global_basis.z * 2.3)


func _prompt(_s: Survivor) -> String:
	if world.enemies.is_anyone_fighting():
		return "You can't sleep while enemies are after you"
	if world.is_night():
		return "Sleep until morning"
	return "Rest" if Time.get_ticks_msec() >= _ready_at else "You just rested"


func _use(survivor: Survivor) -> void:
	if world.enemies.is_anyone_fighting():
		return
	if world.is_night():
		if Net.is_client():
			Net.sync.ask("sleep")
		else:
			world.sleep()
	elif Time.get_ticks_msec() < _ready_at:
		return
	_ready_at = Time.get_ticks_msec() + int(REST_EVERY * 1000.0)
	survivor.rest()
