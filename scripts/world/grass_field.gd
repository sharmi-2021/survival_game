class_name GrassField
extends Node3D
## Grows grass only around the camera. Cells are created as the player walks
## and removed behind them, which keeps memory and draw calls low on phones.

const CELL := 12.0

var _terrain: ForestTerrain
var _cells: Dictionary[Vector2i, MultiMeshInstance3D] = {}
var _radius := 34.0
var _per_cell := 150


func setup(terrain: ForestTerrain) -> void:
	_terrain = terrain


func apply_quality(preset: Dictionary) -> void:
	_radius = preset["grass_radius"]
	_per_cell = preset["grass_per_cell"]
	clear()


func clear() -> void:
	for node in _cells.values():
		if node:
			node.queue_free()
	_cells.clear()


## Builds every cell in range. Coroutine, used behind the loading screen.
func fill(center: Vector3) -> void:
	while _grow_nearest(center):
		await Pace.breathe()


func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null or _terrain == null:
		return
	var center := camera.global_position
	_grow_nearest(center)
	for key: Vector2i in _cells.keys():
		if _distance(key, center) > _radius + CELL * 1.5:
			if _cells[key]:
				_cells[key].queue_free()
			_cells.erase(key)


func _distance(key: Vector2i, center: Vector3) -> float:
	return Vector2((key.x + 0.5) * CELL - center.x, (key.y + 0.5) * CELL - center.z).length()


func _grow_nearest(center: Vector3) -> bool:
	var reach := int(ceil(_radius / CELL)) + 1
	var middle := Vector2i(floori(center.x / CELL), floori(center.z / CELL))
	var best := Vector2i.ZERO
	var best_distance := _radius + CELL * 0.5
	var found := false
	for dz in range(-reach, reach + 1):
		for dx in range(-reach, reach + 1):
			var key := middle + Vector2i(dx, dz)
			if _cells.has(key):
				continue
			var d := _distance(key, center)
			if d < best_distance:
				best_distance = d
				best = key
				found = true
	if found:
		_cells[best] = _build_cell(best)
	return found


func _build_cell(key: Vector2i) -> MultiMeshInstance3D:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(key)
	var origin := Vector3((key.x + 0.5) * CELL, 0.0, (key.y + 0.5) * CELL)
	var buffer := PackedFloat32Array()
	for i in _per_cell:
		var x := rng.randf_range(-0.5, 0.5) * CELL
		var z := rng.randf_range(-0.5, 0.5) * CELL
		var chance := rng.randf()
		var turn := rng.randf() * TAU
		var size := rng.randf_range(0.65, 1.35)
		var wx := origin.x + x
		var wz := origin.z + z
		if absf(wx) > 155.0 or absf(wz) > 155.0:
			continue
		var amount := _terrain.grass_amount(wx, wz)
		if chance > smoothstep(0.30, 0.68, amount) + 0.06:
			continue
		if _terrain.shore_distance(wx, wz) < 0.9:
			continue
		var y := _terrain.height_at(wx, wz)
		if absf(_terrain.height_at(wx + 0.7, wz) - y) + absf(_terrain.height_at(wx, wz + 0.7) - y) > 0.75:
			continue
		var c := cos(turn) * size
		var s := sin(turn) * size
		var tall := size * lerpf(0.7, 1.25, amount)
		buffer.append_array([c, 0.0, s, x, 0.0, tall, 0.0, y, -s, 0.0, c, z])
	if buffer.is_empty():
		return null
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = ForestKit.mesh("grass")
	multimesh.instance_count = buffer.size() / 12
	multimesh.buffer = buffer
	var node := MultiMeshInstance3D.new()
	node.multimesh = multimesh
	node.position = origin
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	return node
