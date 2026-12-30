class_name Vegetation
extends Node3D
## Places trees, bushes, ferns, rocks and logs, and their collision.
##
## Placement only depends on the world seed. Graphics quality changes how far
## detail is drawn, never where a tree stands, so all players share one forest.

const TREES: Array[String] = ["pine_a", "pine_b", "oak_a", "oak_b", "snag"]
const TRUNK_RADIUS := {"pine_a": 0.30, "pine_b": 0.24, "oak_a": 0.38, "oak_b": 0.24, "snag": 0.26}
const TREE_SPACING := 6.2
const REGIONS := 6                 ## The map is split into REGIONS x REGIONS draw groups.
const LOD_FADE := 6.0

var tree_positions: Array[Vector3] = []

var _terrain: ForestTerrain
var _tree_cells: Dictionary[Vector2i, PackedInt32Array] = {}
var _rng := RandomNumberGenerator.new()
var _groups: Dictionary[String, Array] = {}     # "mesh|region" -> Array[Transform3D]
var _near: Array[GeometryInstance3D] = []
var _far: Array[GeometryInstance3D] = []
var _small: Array[GeometryInstance3D] = []
var _trunks: StaticBody3D
var _rocks: StaticBody3D


func setup(terrain: ForestTerrain, world_seed: int) -> void:
	_terrain = terrain
	_rng.seed = world_seed * 31 + 7
	_trunks = _make_body("Trunks", &"wood")
	_rocks = _make_body("Rocks", &"rock")


func _make_body(body_name: String, group: StringName) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = body_name
	body.collision_layer = Layers.WORLD
	body.collision_mask = 0
	body.add_to_group(group)
	add_child(body)
	return body


## `clearings` holds Vector3(x, z, radius) circles that stay free of trees.
func place_trees(clearings: Array[Vector3]) -> void:
	var half := ForestTerrain.HALF - 4.0
	var shapes := {}
	for tree in TREES:
		var cylinder := CylinderShape3D.new()
		cylinder.radius = TRUNK_RADIUS[tree]
		cylinder.height = 5.0
		shapes[tree] = cylinder
	var steps := int(half * 2.0 / TREE_SPACING)
	for iz in steps:
		await Pace.breathe()
		for ix in steps:
			var x := -half + (ix + _rng.randf_range(0.1, 0.9)) * TREE_SPACING
			var z := -half + (iz + _rng.randf_range(0.1, 0.9)) * TREE_SPACING
			var roll := _rng.randf()
			var kind_roll := _rng.randf()
			var size := _rng.randf_range(0.78, 1.25)
			var turn := _rng.randf() * TAU
			var y := _terrain.height_at(x, z)
			var meadow := _terrain.grass_amount(x, z)
			if roll > lerpf(0.88, 0.42, smoothstep(0.53, 0.93, meadow)):
				continue
			if _terrain.shore_distance(x, z) < 2.4 or _terrain.normal_at(x, z).y < 0.66 or y > 52.0:
				continue
			if _in_clearing(x, z, clearings):
				continue
			var high := smoothstep(9.0, 20.0, y)       # pines take over on high ground
			var kind := "snag"
			if kind_roll < 0.97:
				var pine := kind_roll < lerpf(0.50, 0.93, high)
				if pine:
					kind = "pine_a" if fmod(kind_roll * 97.0, 1.0) < 0.6 else "pine_b"
				else:
					kind = "oak_a" if fmod(kind_roll * 97.0, 1.0) < 0.5 else "oak_b"
			var origin := Vector3(x, y - 0.05, z)
			_add(kind, Transform3D(Basis(Vector3.UP, turn).scaled(Vector3.ONE * size), origin))
			var key := _tree_cell(origin)
			if not _tree_cells.has(key):
				_tree_cells[key] = PackedInt32Array()
			_tree_cells[key].append(tree_positions.size())
			tree_positions.append(origin)
			var collider := CollisionShape3D.new()
			collider.shape = shapes[kind]
			collider.position = origin + Vector3.UP * 2.2
			_trunks.add_child(collider)


func _tree_cell(at: Vector3) -> Vector2i:
	return Vector2i(floori(at.x / TREE_SPACING), floori(at.z / TREE_SPACING))


## Index of the nearest tree within `radius` (at most TREE_SPACING), or -1.
func nearest_tree(at: Vector3, radius: float) -> int:
	var best := -1
	var best_distance := radius
	var home := _tree_cell(at)
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			for i: int in _tree_cells.get(home + Vector2i(dx, dz), PackedInt32Array()):
				var distance := Vector2(tree_positions[i].x - at.x, tree_positions[i].z - at.z).length()
				if distance < best_distance:
					best_distance = distance
					best = i
	return best


func place_undergrowth(clearings: Array[Vector3]) -> void:
	await _scatter("bush", 620, 0.7, 1.35, 1.5, 0.78, clearings, 0.6)
	await _scatter("fern", 2600, 0.7, 1.5, 0.9, 0.72, clearings, 0.55)


func place_rocks(clearings: Array[Vector3]) -> void:
	var hulls := {}
	for rock: String in ["rock_a", "rock_b", "rock_c"]:
		hulls[rock] = ForestKit.mesh(rock).create_convex_shape(true, true)
	for i in 420:
		await Pace.breathe()
		var rock: String = ["rock_a", "rock_b", "rock_c"][i % 3]
		var x: float
		var z: float
		var size: float
		if i < 150:                                  # river stones
			z = _rng.randf_range(-150.0, 78.0)
			var side := -1.0 if _rng.randf() < 0.5 else 1.0
			x = _terrain.river_x(z) + side * (_terrain.river_half_width(z) + _rng.randf_range(-1.6, 2.4))
			size = pow(_rng.randf(), 2.5) * 0.95 + 0.18
		elif i < 190:                                # boulders at the waterfall
			z = ForestTerrain.FALL_Z + _rng.randf_range(-1.0, 14.0)
			var side := -1.0 if i % 2 else 1.0
			x = _terrain.river_x(z) + side * (_terrain.river_half_width(z) + _rng.randf_range(-0.6, 5.0))
			size = _rng.randf_range(0.6, 1.9)
		else:                                        # scattered in the woods
			x = _rng.randf_range(-140.0, 140.0)
			z = _rng.randf_range(-140.0, 140.0)
			size = pow(_rng.randf(), 3.0) * 2.2 + 0.25
		var turn := Basis.from_euler(Vector3(_rng.randf_range(-0.3, 0.3), _rng.randf() * TAU, _rng.randf_range(-0.3, 0.3)))
		if _in_clearing(x, z, clearings):
			continue
		var place := Transform3D(turn.scaled(Vector3.ONE * size), Vector3(x, _terrain.height_at(x, z) + size * 0.12, z))
		_add(rock, place)
		if size > 0.4:
			var collider := CollisionShape3D.new()
			collider.shape = hulls[rock]
			collider.transform = place
			_rocks.add_child(collider)
	for i in 34:
		var x := _rng.randf_range(-130.0, 130.0)
		var z := _rng.randf_range(-130.0, 130.0)
		var turn := _rng.randf() * TAU
		if _in_clearing(x, z, clearings) or _terrain.shore_distance(x, z) < 4.0 or _terrain.normal_at(x, z).y < 0.9:
			continue
		var along := Vector3(cos(turn), 0.0, -sin(turn))
		var a := _terrain.height_at(x + along.x * 2.0, z + along.z * 2.0)
		var b := _terrain.height_at(x - along.x * 2.0, z - along.z * 2.0)
		var basis_ := Basis(Vector3.UP, turn) * Basis(Vector3.BACK, atan2(a - b, 4.0))
		var place := Transform3D(basis_, Vector3(x, (a + b) * 0.5, z))
		_add("log", place)
		var capsule := CapsuleShape3D.new()
		capsule.radius = 0.28
		capsule.height = 5.0
		var collider := CollisionShape3D.new()
		collider.shape = capsule
		collider.transform = place * Transform3D(Basis(Vector3.BACK, PI * 0.5), Vector3(0.0, 0.22, 0.0))
		_trunks.add_child(collider)


func _scatter(kind: String, count: int, smallest: float, biggest: float, shore: float, flatness: float, clearings: Array[Vector3], clearing_scale: float) -> void:
	for i in count:
		if i % 16 == 0:
			await Pace.breathe()
		var x := _rng.randf_range(-145.0, 145.0)
		var z := _rng.randf_range(-145.0, 145.0)
		var size := _rng.randf_range(smallest, biggest)
		var turn := _rng.randf() * TAU
		if _terrain.shore_distance(x, z) < shore or _terrain.normal_at(x, z).y < flatness:
			continue
		if _in_clearing(x, z, clearings, clearing_scale):
			continue
		_add(kind, Transform3D(Basis(Vector3.UP, turn).scaled(Vector3.ONE * size), Vector3(x, _terrain.height_at(x, z), z)))


func _in_clearing(x: float, z: float, clearings: Array[Vector3], scale_factor := 1.0) -> bool:
	for c in clearings:
		if Vector2(x - c.x, z - c.y).length() < c.z * scale_factor:
			return true
	return false


func _add(kind: String, place: Transform3D) -> void:
	var size := ForestTerrain.HALF * 2.0 / REGIONS
	var rx := clampi(int((place.origin.x + ForestTerrain.HALF) / size), 0, REGIONS - 1)
	var rz := clampi(int((place.origin.z + ForestTerrain.HALF) / size), 0, REGIONS - 1)
	var key := "%s|%d_%d" % [kind, rx, rz]
	if not _groups.has(key):
		_groups[key] = []
	_groups[key].append(place)


## Turns the collected transforms into MultiMeshes (one draw call per surface).
func commit() -> void:
	for key: String in _groups:
		await Pace.breathe()
		var kind := key.get_slice("|", 0)
		var places: Array = _groups[key]
		if kind in ["bush", "fern"]:
			_small.append(_multimesh(ForestKit.mesh(kind), places, key))
		elif kind in TREES and kind != "snag":
			_near.append(_multimesh(ForestKit.mesh(kind), places, key))
			_far.append(_multimesh(ForestKit.mesh(kind + "_lod1"), places, key + "_far"))
		else:
			_multimesh(ForestKit.mesh(kind), places, key)
	_groups.clear()


func _multimesh(mesh: Mesh, places: Array, node_name: String) -> MultiMeshInstance3D:
	var center := Vector3.ZERO
	for place: Transform3D in places:
		center += place.origin
	center /= places.size()
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = mesh
	multimesh.instance_count = places.size()
	for i in places.size():
		var place: Transform3D = places[i]
		place.origin -= center
		multimesh.set_instance_transform(i, place)
	var node := MultiMeshInstance3D.new()
	node.name = node_name.validate_node_name()
	node.multimesh = multimesh
	node.position = center
	add_child(node)
	return node


func apply_quality(preset: Dictionary) -> void:
	var distance: float = preset["tree_lod_distance"]
	for node in _near:
		node.visibility_range_end = distance
		node.visibility_range_end_margin = LOD_FADE
	for node in _far:
		node.visibility_range_begin = distance
		node.visibility_range_begin_margin = LOD_FADE
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if preset["shadow_distance"] > 80.0 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for node in _small:
		node.visibility_range_end = float(preset["plant_distance"]) + 30.0
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
