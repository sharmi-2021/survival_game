class_name Campfire
extends Node3D
## A fire to cook on. Burns for a while; wood keeps it going.

const START_FUEL := 240.0
const FUEL_PER_WOOD := 75.0
const MAX_FUEL := 900.0
const WARM_RANGE := 4.0
const COOK_RANGE := 3.2

var world: SurvivalWorld
var fuel := START_FUEL
var id := ""

var _flames: Array[CPUParticles3D] = []
var _sound := AudioStreamPlayer3D.new()
var _thing: Interactable


func _ready() -> void:
	var stones := MeshInstance3D.new()
	stones.mesh = ItemDb.mesh("campfire")
	add_child(stones)
	_flames = make_flames(self, Vector3(0.0, 0.16, 0.0), 1.0)
	_sound.stream = SoundBank.stream("fire", true)
	_sound.volume_db = -4.0
	_sound.unit_size = 3.0
	_sound.max_distance = 30.0
	_sound.bus = &"Effects"
	add_child(_sound)
	_sound.play()
	_thing = world.register(Interactable.new(global_position,
		func(s: Survivor) -> String:
			if is_burning():
				if s.inventory.count("raw_meat") + s.inventory.count("raw_fish") > 0:
					return "Cook"
				# the meat comes first, so the fire must not hide it
				return "" if world.carcass_near(s.body.global_position, 2.3) else "Open cooking"
			return "Relight with 1 wood" if s.inventory.count("wood") > 0 else "The fire is out. Bring wood",
		func(s: Survivor) -> void:
			if is_burning():
				if s.inventory.count("raw_meat") + s.inventory.count("raw_fish") > 0:
					s.quick_cook()
				else:
					s.open_requested.emit(null, true)
			else:
				feed(s),
		0.0, 2.4))
	_thing.gesture = ""


func is_burning() -> bool:
	return fuel > 0.0


func feed(survivor: Survivor) -> bool:
	if fuel + FUEL_PER_WOOD > MAX_FUEL or not survivor.inventory.remove("wood"):
		return false
	set_fuel(fuel + FUEL_PER_WOOD)
	Net.sync.event("fuel", [id, fuel])
	world.play("place", global_position, -8.0)
	return true


func set_fuel(amount: float) -> void:
	fuel = amount
	_show_fire()


func _physics_process(delta: float) -> void:
	if fuel > 0.0:
		fuel = maxf(0.0, fuel - delta)
		if fuel == 0.0:
			_show_fire()


func _show_fire() -> void:
	for flame in _flames:
		flame.emitting = is_burning()
	if is_burning() and not _sound.playing:
		_sound.play()
	elif not is_burning():
		_sound.stop()


## Flames and smoke, also used for the torch.
static func make_flames(parent: Node3D, at: Vector3, size: float) -> Array[CPUParticles3D]:
	var made: Array[CPUParticles3D] = []
	for smoke: bool in [false, true]:
		var p := CPUParticles3D.new()
		var quad := QuadMesh.new()
		quad.size = Vector2.ONE * (0.40 if smoke else 0.34) * size
		quad.material = Materials.soft_particle()
		p.mesh = quad
		p.position = at
		p.amount = 14 if smoke else 26
		p.lifetime = 2.6 if smoke else 0.75
		p.direction = Vector3.UP
		p.spread = 10.0
		p.gravity = Vector3(0.12, 0.5, 0.05) if smoke else Vector3(0.0, 1.4, 0.0)
		p.initial_velocity_min = (0.5 if smoke else 0.45) * size
		p.initial_velocity_max = (0.8 if smoke else 1.0) * size
		p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		p.emission_sphere_radius = 0.17 * size
		p.angle_max = 360.0
		var curve := Curve.new()
		curve.add_point(Vector2(0.0, 0.5 if smoke else 1.0))
		curve.add_point(Vector2(1.0, 2.6 if smoke else 0.12))
		curve.max_value = 3.0
		p.scale_amount_curve = curve
		var ramp := Gradient.new()
		if smoke:
			ramp.offsets = PackedFloat32Array([0.0, 0.25, 1.0])
			ramp.colors = PackedColorArray([Color(0.3, 0.28, 0.26, 0.0), Color(0.42, 0.41, 0.40, 0.17), Color(0.6, 0.6, 0.6, 0.0)])
		else:
			ramp.offsets = PackedFloat32Array([0.0, 0.3, 0.7, 1.0])
			ramp.colors = PackedColorArray([Color(3.2, 2.1, 0.7, 0.85), Color(3.0, 1.2, 0.22, 0.75), Color(1.7, 0.38, 0.06, 0.5), Color(0.4, 0.06, 0.02, 0.0)])
		p.color_ramp = ramp
		p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		p.visibility_range_end = 90.0
		parent.add_child(p)
		made.append(p)
	return made
