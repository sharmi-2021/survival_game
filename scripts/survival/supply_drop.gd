class_name SupplyDrop
extends Node3D
## A crate of strong guns that comes down on a parachute. Everyone hears about it
## and sees on the map where it lands.

const HEIGHT := 70.0
const FALL_SPEED := 4.2
const CONTENTS: Array[Dictionary] = [
	{"ak47": 1, "medium_ammo": 120, "helmet": 1, "medkit": 1, "glow_wall": 3},
	{"svd": 1, "cartridge": 30, "vest": 1, "energy_drink": 2, "glow_wall": 3},
	{"m4": 1, "medium_ammo": 120, "vest": 1, "medkit": 1, "glow_wall": 3},
	{"sniper": 1, "cartridge": 25, "helmet": 1, "canned_food": 3, "glow_wall": 3},
	{"machine_gun": 1, "medium_ammo": 200, "big_pack": 1, "medkit": 1, "glow_wall": 3},
]

var world: SurvivalWorld
var index := 0                        ## Which of the CONTENTS.
var landing := Vector3.ZERO

var _sway := 0.0


func _ready() -> void:
	position = landing + Vector3.UP * HEIGHT
	for part: String in ["storage_box", "parachute"]:
		var node := MeshInstance3D.new()
		node.mesh = ItemDb.mesh(part)
		add_child(node)


func _physics_process(delta: float) -> void:
	_sway += delta
	position.y -= FALL_SPEED * delta
	rotation = Vector3(sin(_sway * 0.9) * 0.06, _sway * 0.12, cos(_sway * 0.7) * 0.06)
	if position.y <= landing.y:
		world.land_drop(self)
