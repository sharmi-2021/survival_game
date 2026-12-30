class_name GlowWall
extends Node3D
## Quick cover: a glowing wall that jumps out of the ground. It stops shots,
## bandits and animals until it is shot to pieces or fades away.

const HEALTH := 650.0
const LIFE := 120.0                   ## Seconds it stands.
const RISE := 0.22
const SIZE := Vector3(1.06, 1.95, 0.30)       ## Of each of the three panels.
const PANELS: Array[Array] = [[Vector3(-0.97, 0.0, 0.17), 0.34], [Vector3.ZERO, 0.0], [Vector3(0.97, 0.0, 0.17), -0.34]]  ## [place, turn]
const HIT := Vector3(1.0, 0.16, 0.05)

var world: SurvivalWorld
var id := ""
var health := HEALTH

var _age := 0.0
var _flash := 0.0
var _mesh := MeshInstance3D.new()
var _look: ShaderMaterial


func _ready() -> void:
	_look = Materials.survivor("Glow").duplicate()      # the same program, another colour
	_mesh.mesh = ItemDb.mesh("glow_wall")
	_mesh.material_override = _look
	_mesh.scale.y = 0.05
	add_child(_mesh)
	var body := StaticBody3D.new()
	body.name = "Panels"
	body.collision_layer = Layers.WORLD
	body.collision_mask = 0
	for panel in PANELS:
		var box := BoxShape3D.new()
		box.size = SIZE + Vector3(0.0, 0.8, 0.0)       # also closes gaps on slopes
		var shape := CollisionShape3D.new()
		shape.shape = box
		shape.position = panel[0] + Vector3.UP * (SIZE.y * 0.5 - 0.4)
		shape.rotation.y = panel[1]
		body.add_child(shape)
	add_child(body)
	world.walls.append(self)
	tree_exited.connect(func() -> void: world.walls.erase(self))


## The wall that a ray query ran into, or null.
static func from_ray(result: Dictionary) -> GlowWall:
	return (result["collider"] as Node).get_parent() as GlowWall if not result.is_empty() else null


func _physics_process(delta: float) -> void:
	_age += delta
	_mesh.scale.y = clampf(_age / RISE, 0.05, 1.0)
	if _flash > 0.0:
		_flash = maxf(0.0, _flash - delta * 5.0)
		_show_health()
	if _age > LIFE and not Net.is_client():
		show_health(0.0)
		Net.sync.event("wall", [id, 0.0])


func _show_health() -> void:
	var share := clampf(health / HEALTH, 0.0, 1.0)
	var color := Vector3(1.0, 0.35, 0.2).lerp(Vector3.ONE, share)
	_look.set_shader_parameter("tint", color.lerp(HIT * 2.4, _flash * 0.5))
	_look.set_shader_parameter("glow", lerpf(0.3, 0.8, share) + _flash)


## A shot, a swing or a bite. Everybody sees what is left.
func take(amount: float, at: Vector3) -> void:
	if health <= 0.0:
		return
	world.puff(at, Color(0.4, 1.0, 0.9, 0.9), 6, 2.4, 0.09)
	world.play("mine", at, -7.0, 7.0, 1.7)
	var left := health - amount
	show_health(left)
	Net.sync.event("wall", [id, maxf(left, 0.0)])


func show_health(left: float) -> void:
	if health <= 0.0:
		return
	health = left
	_flash = 1.0
	if health <= 0.0:
		for panel in PANELS:
			world.puff(to_global(panel[0] + Vector3.UP), Color(0.35, 1.0, 0.9, 0.9), 12, 3.4, 0.16)
		world.play("mine", global_position + Vector3.UP, 2.0, 9.0, 0.6)
		queue_free()


## Moves `at` out of the panels, for bodies that move without physics.
func keep_out(at: Vector3, radius: float) -> Vector3:
	for panel in PANELS:
		var place := global_transform * Transform3D(Basis(Vector3.UP, panel[1]), panel[0])
		var local := place.affine_inverse() * at
		var deep := SIZE.z * 0.5 + radius - absf(local.z)
		var wide := SIZE.x * 0.5 + radius - absf(local.x)
		if deep <= 0.0 or wide <= 0.0 or absf(local.y) > 2.5:
			continue
		if deep < wide:
			local.z += deep * (1.0 if local.z >= 0.0 else -1.0)
		else:
			local.x += wide * (1.0 if local.x >= 0.0 else -1.0)
		at = place * local
	return at
