class_name BuiltShelter
extends Node3D
## A lean-to the player built. Resting in it restores health and stamina.

const REST_EVERY := 90.0

var world: SurvivalWorld
var _ready_at := 0


func _ready() -> void:
	var roof := MeshInstance3D.new()
	roof.mesh = ForestKit.mesh("shelter")
	add_child(roof)
	SurvivalWorld.block(self, Vector3(3.6, 1.6, 0.25), Vector3(0.0, 0.7, -1.7))
	var thing := world.register(Interactable.new(global_position,
		func(_s: Survivor) -> String: return "Rest" if Time.get_ticks_msec() >= _ready_at else "You just rested",
		func(s: Survivor) -> void:
			if Time.get_ticks_msec() < _ready_at:
				return
			_ready_at = Time.get_ticks_msec() + int(REST_EVERY * 1000.0)
			s.rest(),
		1.5, 2.6))
	thing.gesture = ""
