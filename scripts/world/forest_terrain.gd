class_name ForestTerrain
extends Node3D
## The ground of Stage 1: heights, river, lake, mountains, mesh and collision.
##
## The same seed always gives the same land, so in multiplayer the server and
## every client can build it on their own and only exchange the seed.

const HALF := 160.0        ## The map spans -HALF..HALF on X and Z (metres).
const CELL := 2.0          ## Size of one grid cell.
const CELLS := 160         ## Cells per side.
const CHUNK := 20          ## Cells per side of one mesh chunk.
const PLAYABLE := 150.0    ## Invisible walls stand here.
const FALL_Z := -70.0      ## The waterfall. North of it the river runs on a plateau.
const UPPER_LEVEL := 15.0
const LAKE_Z := 100.0
const LAKE_RADIUS := 25.0
const NO_WATER := -INF

var bends := Vector4(14.0, 0.026, 0.6, 7.0)     ## Shape of the river, from Campaign.
var _hills := FastNoiseLite.new()
var _detail := FastNoiseLite.new()
var _ridges := FastNoiseLite.new()
var _patches := FastNoiseLite.new()
var _heights := PackedFloat32Array()


func _init() -> void:
	setup(2024)


func setup(world_seed: int) -> void:
	_configure(_hills, world_seed, 0.011, 3)
	_configure(_detail, world_seed + 1, 0.07, 2)
	_configure(_ridges, world_seed + 2, 0.012, 2)
	_ridges.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	_configure(_patches, world_seed + 3, 0.032, 2)
	_heights.clear()


func _configure(noise: FastNoiseLite, noise_seed: int, frequency: float, octaves: int) -> void:
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.seed = noise_seed
	noise.frequency = frequency
	noise.fractal_octaves = octaves


# --- River and lake -----------------------------------------------------------

func river_x(z: float) -> float:
	return bends.x * sin(z * bends.y + bends.z) + bends.w * sin(z * 0.061)


func river_half_width(z: float) -> float:
	var pool := exp(-pow((z + 61.0) / 9.0, 2.0)) * 6.5
	return 4.2 + 1.0 * sin(z * 0.09) + pool


func water_level(z: float) -> float:
	var lower := lerpf(1.5, 0.4, smoothstep(-60.0, 70.0, z))
	return lerpf(UPPER_LEVEL, lower, smoothstep(FALL_Z - 1.5, FALL_Z + 1.5, z))


## Signed distance to the nearest shore. Negative means "in the water".
func shore_distance(x: float, z: float) -> float:
	var river := absf(x - river_x(z)) - river_half_width(z)
	if z > LAKE_Z:
		river = INF
	var lake := Vector2(x - river_x(LAKE_Z), z - LAKE_Z).length() - LAKE_RADIUS
	lake += 2.5 * _patches.get_noise_2d(x * 1.4, z * 1.4)
	return minf(river, lake)


## Water surface height at a point, or NO_WATER.
func water_surface_at(x: float, z: float) -> float:
	return water_level(z) if shore_distance(x, z) < 0.6 else NO_WATER


# --- Height -------------------------------------------------------------------

func _compute_height(x: float, z: float) -> float:
	var level := water_level(z)
	var shore := shore_distance(x, z)
	var from_river := absf(x - river_x(z))

	# rolling hills
	var base := 4.6 + 6.5 * _hills.get_noise_2d(x, z) + 0.7 * _detail.get_noise_2d(x, z)
	# northern plateau: a cliff at the river, a walkable slope further away
	var spread := lerpf(1.5, 27.0, smoothstep(9.0, 62.0, from_river))
	base += 13.0 * (1.0 - smoothstep(FALL_Z - spread, FALL_Z + spread, z))
	# mountains around the edge
	var edge := pow(pow(absf(x) / HALF, 4.0) + pow(absf(z) / HALF, 4.0), 0.25)
	var rim := smoothstep(0.76, 1.04, edge)
	base += rim * (42.0 + 20.0 * _ridges.get_noise_2d(x, z) + 5.0 * _detail.get_noise_2d(x * 0.6, z * 0.6))
	base = maxf(base, level + 0.7)

	if shore < 0.0:
		return level - 1.25 * smoothstep(0.0, 4.0, -shore)
	var bank := level + 0.5 * smoothstep(0.0, 2.2, shore)
	return lerpf(bank, base, smoothstep(0.8, 15.0, shore))


## Coroutine: lets frames pass while it works.
func compute_heights() -> void:
	var side := CELLS + 1
	_heights.resize(side * side)
	for iz in side:
		var z := iz * CELL - HALF
		await Pace.breathe()
		for ix in side:
			_heights[iz * side + ix] = _compute_height(ix * CELL - HALF, z)


func _grid(ix: int, iz: int) -> float:
	return _heights[clampi(iz, 0, CELLS) * (CELLS + 1) + clampi(ix, 0, CELLS)]


## Ground height at any point. Matches the triangles of the mesh exactly.
func height_at(x: float, z: float) -> float:
	var gx := clampf((x + HALF) / CELL, 0.0, CELLS - 0.0001)
	var gz := clampf((z + HALF) / CELL, 0.0, CELLS - 0.0001)
	var ix := int(gx)
	var iz := int(gz)
	var fx := gx - ix
	var fz := gz - iz
	var a := _grid(ix, iz)
	var b := _grid(ix + 1, iz)
	var c := _grid(ix, iz + 1)
	var d := _grid(ix + 1, iz + 1)
	if fx + fz <= 1.0:
		return a + (b - a) * fx + (c - a) * fz
	return d + (c - d) * (1.0 - fx) + (b - d) * (1.0 - fz)


func normal_at(x: float, z: float) -> Vector3:
	return Vector3(
		height_at(x - 1.0, z) - height_at(x + 1.0, z), 2.0,
		height_at(x, z - 1.0) - height_at(x, z + 1.0)).normalized()


## 0 = bare forest floor, 1 = thick grass. Drives the ground texture and the grass.
func grass_amount(x: float, z: float) -> float:
	return clampf(0.58 + 0.95 * _patches.get_noise_2d(x, z), 0.0, 1.0)


# --- Mesh and collision ---------------------------------------------------------

func build_chunk(cx: int, cz: int, material: Material) -> void:
	var count := CHUNK + 1
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	for j in count:
		for i in count:
			var ix := cx * CHUNK + i
			var iz := cz * CHUNK + j
			var x := ix * CELL - HALF
			var z := iz * CELL - HALF
			vertices.append(Vector3(x, _grid(ix, iz), z))
			normals.append(Vector3(
				_grid(ix - 1, iz) - _grid(ix + 1, iz), 2.0 * CELL,
				_grid(ix, iz - 1) - _grid(ix, iz + 1)).normalized())
			var wet := 1.0 - smoothstep(-0.8, 2.6, shore_distance(x, z))
			var brightness := 0.94 + 0.16 * _detail.get_noise_2d(z, x)
			colors.append(Color(grass_amount(x, z), wet, brightness))
	for j in CHUNK:
		for i in CHUNK:
			var a := j * count + i
			indices.append_array([a, a + 1, a + count, a + 1, a + count + 1, a + count])

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, material)

	var instance := MeshInstance3D.new()
	instance.name = "Chunk_%d_%d" % [cx, cz]
	instance.mesh = mesh
	add_child(instance)

	var faces := PackedVector3Array()
	faces.resize(indices.size())
	for k in indices.size():
		faces[k] = vertices[indices[k]]
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	var collider := CollisionShape3D.new()
	collider.shape = shape
	var body := StaticBody3D.new()
	body.collision_layer = Layers.WORLD
	body.collision_mask = 0
	body.add_to_group(&"ground")
	body.add_child(collider)
	instance.add_child(body)


## Invisible walls, in case someone finds a way up the mountains.
func build_walls() -> void:
	var body := StaticBody3D.new()
	body.name = "Walls"
	body.collision_layer = Layers.WALLS
	body.collision_mask = 0
	for direction: Vector3 in [Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK]:
		var shape := WorldBoundaryShape3D.new()
		shape.plane = Plane(-direction, -PLAYABLE)
		var collider := CollisionShape3D.new()
		collider.shape = shape
		body.add_child(collider)
	add_child(body)
