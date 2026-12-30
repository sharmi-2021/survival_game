class_name RiverWater
extends Node3D
## Water surface, waterfall and spray. Built from the terrain's river functions.

const MARGIN := 3.0   ## The surface reaches this far under the banks.


func build(terrain: ForestTerrain) -> void:
	await _build_surface(terrain)
	_build_waterfall(terrain)


func _build_surface(terrain: ForestTerrain) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var cell := ForestTerrain.CELL
	var half := ForestTerrain.HALF
	for iz in ForestTerrain.CELLS:
		var z := iz * cell - half
		if z > ForestTerrain.FALL_Z - 3.0 and z < ForestTerrain.FALL_Z + 1.0:
			continue   # the waterfall covers this gap
		await Pace.breathe()
		for ix in ForestTerrain.CELLS:
			var x := ix * cell - half
			if terrain.shore_distance(x + cell * 0.5, z + cell * 0.5) > MARGIN:
				continue
			for corner: Vector2 in [Vector2(0, 0), Vector2(1, 0), Vector2(0, 1), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]:
				var px := x + corner.x * cell
				var pz := z + corner.y * cell
				var y := terrain.water_level(pz)
				var depth := clampf((y - terrain.height_at(px, pz)) / 1.25, 0.0, 1.0)
				var rapid := exp(-pow((pz + 64.0) / 7.0, 2.0)) + 0.8 * exp(-pow((pz + 74.0) / 5.0, 2.0))
				var speed := 0.12 + rapid if pz < ForestTerrain.LAKE_Z - ForestTerrain.LAKE_RADIUS else 0.02
				st.set_color(Color(depth, clampf(speed, 0.0, 1.0), 0.0))
				st.set_normal(Vector3.UP)
				st.add_vertex(Vector3(px, y, pz))
	st.index()
	var surface := MeshInstance3D.new()
	surface.name = "Surface"
	surface.mesh = st.commit()
	surface.material_override = Materials.water()
	surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(surface)


func _build_waterfall(terrain: ForestTerrain) -> void:
	var top_z := ForestTerrain.FALL_Z - 3.2
	var top := ForestTerrain.UPPER_LEVEL + 0.03
	var bottom := terrain.water_level(ForestTerrain.FALL_Z + 5.0) - 0.15
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rows := 16
	var columns := 12
	for r in rows + 1:
		var t := float(r) / rows
		var z := top_z + 7.6 * t
		var center := terrain.river_x(top_z)
		var half_width := terrain.river_half_width(top_z) + 0.9 - 0.7 * t
		for c in columns + 1:
			var u := float(c) / columns
			var bulge := 0.5 * sin(u * 9.0) * t
			st.set_uv(Vector2(u, t))
			st.add_vertex(Vector3(center + (u * 2.0 - 1.0) * half_width, lerpf(top, bottom, t * t), z + bulge))
	for r in rows:
		for c in columns:
			var a := r * (columns + 1) + c
			for index: int in [a, a + 1, a + columns + 1, a + 1, a + columns + 2, a + columns + 1]:
				st.add_index(index)
	st.generate_normals()
	var fall := MeshInstance3D.new()
	fall.name = "Waterfall"
	fall.mesh = st.commit()
	fall.material_override = Materials.waterfall()
	fall.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(fall)

	var spray := CPUParticles3D.new()
	spray.name = "Spray"
	spray.position = Vector3(terrain.river_x(top_z), bottom + 0.4, top_z + 7.4)
	spray.amount = 46
	spray.lifetime = 2.6
	spray.preprocess = 2.6
	spray.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	spray.emission_box_extents = Vector3(4.2, 0.3, 0.8)
	spray.direction = Vector3(0.0, 1.0, 0.6)
	spray.spread = 40.0
	spray.initial_velocity_min = 0.8
	spray.initial_velocity_max = 2.4
	spray.gravity = Vector3(0.0, -0.5, 0.0)
	spray.scale_amount_min = 1.6
	spray.scale_amount_max = 3.6
	spray.color_ramp = _fade(Color(0.9, 0.95, 0.97, 0.17))
	spray.mesh = _puff()
	add_child(spray)


static func _fade(color: Color) -> Gradient:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.25, 1.0])
	gradient.colors = PackedColorArray([Color(color, 0.0), color, Color(color, 0.0)])
	return gradient


static func _puff() -> QuadMesh:
	var quad := QuadMesh.new()
	quad.material = Materials.soft_particle()
	return quad
