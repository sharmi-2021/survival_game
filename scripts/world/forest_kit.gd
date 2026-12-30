class_name ForestKit
## Reads meshes by object name from assets/models/forest_kit.glb.

const PATH := "res://assets/models/forest_kit.glb"

static var _meshes: Dictionary[String, Mesh] = {}


static func mesh(object_name: String) -> Mesh:
	if _meshes.is_empty():
		_load()
	assert(_meshes.has(object_name), "forest_kit.glb has no object named " + object_name)
	return _meshes[object_name]


static func _load() -> void:
	var root := (load(PATH) as PackedScene).instantiate()
	for node: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		var source := node.mesh
		var far := String(node.name).ends_with("_lod1")
		for i in source.get_surface_count():
			var original := source.surface_get_material(i)
			if original:
				source.surface_set_material(i, Materials.for_surface(original.resource_name, far))
		_meshes[String(node.name)] = source
	root.free()
