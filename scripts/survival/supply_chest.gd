class_name SupplyChest
extends Node3D
## A crate or box with its own inventory. `mesh_name` is empty for props that
## the stage already shows, such as the crates in the camp.

var world: SurvivalWorld
var title := "Chest"
var mesh_name := "storage_box"
var content := Inventory.new(20, 80.0)
var was_opened := false
var is_drop := false                  ## Came down on a parachute.


func _ready() -> void:
	if mesh_name != "":
		var box := MeshInstance3D.new()
		box.mesh = ItemDb.mesh(mesh_name)
		box.visibility_range_end = 90.0
		add_child(box)
		SurvivalWorld.block(self, Vector3(0.86, 0.44, 0.54), Vector3(0.0, 0.22, 0.0))
	var thing := world.register(Interactable.new(global_position,
		func(_s: Survivor) -> String: return "Open %s" % title.to_lower(),
		func(s: Survivor) -> void:
			was_opened = true
			s.note("opened")
			world.play("open_box", global_position, -4.0)
			s.open_requested.emit(self, false),
		0.0, 2.2))
	thing.gesture = ""
