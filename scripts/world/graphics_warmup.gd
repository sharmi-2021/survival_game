class_name GraphicsWarmup
extends Node3D
## Prepares graphics programs one at a time behind the loading screen.
##
## The first time a material is drawn, the graphics driver compiles programs for
## it. If the whole forest appears at once, that work lands in a single frame and
## a browser reports "This page isn't responding". This node shows one small
## object per material, one per frame, under the stage's real sun and sky.

const HEIGHT := 500.0     ## Far above the map, so nothing else is in view.

var _camera := Camera3D.new()


func run(on_step: Callable) -> void:
	position.y = HEIGHT
	_camera.far = 30.0
	add_child(_camera)
	_camera.make_current()
	var steps := _steps()
	for i in steps.size():
		on_step.call(float(i) / steps.size())
		await _draw_frame()        # the empty view, and the progress text
		var node: Node3D = steps[i].call()
		if node:
			node.position = Vector3(0.0, 0.0, -5.0)
			add_child(node)
			await _draw_frame()
			node.queue_free()
			await _draw_frame()
	queue_free()


## Waits until the renderer has really drawn, so the work is behind us.
func _draw_frame() -> void:
	await get_tree().process_frame
	await get_tree().process_frame


func _steps() -> Array[Callable]:
	var steps: Array[Callable] = [
		func() -> Node3D: return null,       # sky and screen effects
		func() -> Node3D: return _single(_quad(), Materials.terrain()),
		func() -> Node3D: return _single(_quad(), Materials.water(), false),
		func() -> Node3D: return _single(_quad(), Materials.waterfall(), false),
		func() -> Node3D: return _single(_quad(), Materials.survivor("Cloth")),
		func() -> Node3D: return _many(_quad(), Materials.survivor("Item"), false),
	]
	for surface: String in ["Rock", "Bark", "LeafPine"]:
		steps.append(func() -> Node3D: return _many(_quad(), Materials.for_surface(surface)))
		steps.append(func() -> Node3D: return _single(_quad(), Materials.for_surface(surface)))
	steps.append(func() -> Node3D: return _many(_quad(), Materials.soft_particle(), false))
	return steps


func _quad() -> Mesh:
	return BoxMesh.new()


func _single(mesh: Mesh, material: Material, shadow := true) -> Node3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return node


func _many(mesh: Mesh, material: Material, shadow := true) -> Node3D:
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = mesh
	multimesh.instance_count = 1
	multimesh.set_instance_transform(0, Transform3D.IDENTITY)
	var node := MultiMeshInstance3D.new()
	node.multimesh = multimesh
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return node
