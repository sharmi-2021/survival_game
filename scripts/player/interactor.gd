class_name Interactor
extends Node
## Finds what the player can use, and runs the hold-to-gather timer.

var target: Interactable
var prompt := ""
var hold_time := 0.0

var _find_wait := 0.0
var _must_release := false
var _water: Interactable

@onready var _body: PlayerController = get_parent()
@onready var _survivor: Survivor = $"../Survivor"


func _ready() -> void:
	_water = Interactable.new(Vector3.ZERO,
		func(s: Survivor) -> String: return "Fill the flask" if s.inventory.count("flask_empty") > 0 else "Drink from the river",
		func(s: Survivor) -> void:
			if s.inventory.count("flask_empty") > 0:
				s.fill_flask()
			else:
				s.drink_from_river(),
		0.9)


func progress() -> float:
	return clampf(hold_time / target.seconds, 0.0, 1.0) if target and target.seconds > 0.0 else 0.0


func _physics_process(delta: float) -> void:
	if _survivor.world == null:
		return
	var input := _body.input
	_find_wait -= delta
	if _find_wait <= 0.0:
		_find_wait = 0.1
		_find()
		_take_ammo()
	if not input.interact_held:
		_must_release = false
		hold_time = 0.0
		return
	if target == null or _must_release or _survivor.combat.is_busy():
		return
	if hold_time == 0.0 and target.gesture != "" and target.seconds > 0.0:
		_body.visual.play_action(target.gesture)
	hold_time += delta
	if hold_time >= target.seconds:
		var used := target
		hold_time = 0.0
		# a held key keeps gathering, but never opens a chest twice
		_must_release = used.seconds == 0.0
		used.use.call(_survivor)
		_find()


## Ammunition is picked up by walking over it.
func _take_ammo() -> void:
	if _survivor.vitals.is_down:
		return
	for thing in _survivor.world.nearby(_body.global_position, 1.5):
		if thing.item != "" and ItemDb.ITEMS[thing.item]["kind"] == "ammo" and _survivor.inventory.room_for(thing.item) > 0:
			thing.use.call(_survivor)


func _find() -> void:
	var before := target
	target = null
	prompt = ""
	if _survivor.vitals.is_down:
		return
	var look := -_body.camera_rig.camera.global_basis.z
	target = _survivor.world.best_target(_survivor, look)
	if target == null:
		var at := _body.global_position + _body.facing() * 0.8
		if _body.water_depth > 0.05 or _body.terrain.shore_distance(at.x, at.z) < 0.4:
			target = _water
	if target != before:
		hold_time = 0.0
	if target:
		prompt = target.prompt.call(_survivor)
