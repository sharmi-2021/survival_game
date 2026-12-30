class_name ItemDb
## Every item in the game. Add an item here, and a mesh with the same name to
## tools/build_items.py, and it works in the bag, in the hand and on the ground.

const MODELS := "res://assets/models/items.glb"
const ICONS := "res://assets/icons/"

## kind: resource, food, medicine, tool, weapon, ammo, camp
## weight in kg, stack = most items in one slot
const ITEMS := {
	"wood": {"name": "Wood", "kind": "resource", "weight": 0.7, "stack": 20, "about": "Branches from the forest floor, or chopped from a tree with an axe."},
	"stone": {"name": "Stone", "kind": "resource", "weight": 0.6, "stack": 20, "about": "For tools, arrowheads and fire rings."},
	"leaves": {"name": "Leaves", "kind": "resource", "weight": 0.05, "stack": 40, "about": "Twist three into rope, or roof a shelter."},
	"rope": {"name": "Rope", "kind": "resource", "weight": 0.2, "stack": 10, "about": "Holds tools and shelters together."},

	"berries": {"name": "Wild berries", "kind": "food", "weight": 0.1, "stack": 20, "hunger": 7.0, "thirst": 4.0, "about": "Grow on bushes. A light snack."},
	"apple": {"name": "Wild apple", "kind": "food", "weight": 0.15, "stack": 15, "hunger": 11.0, "thirst": 7.0, "about": "Lie under the broad-leaved trees."},
	"fruit_salad": {"name": "Fruit bowl", "kind": "food", "weight": 0.5, "stack": 5, "hunger": 42.0, "thirst": 26.0, "health": 6.0, "about": "Berries and apples together fill you more than each alone."},
	"raw_meat": {"name": "Raw meat", "kind": "food", "weight": 0.5, "stack": 10, "hunger": 12.0, "health": -14.0, "about": "Makes you ill if you eat it raw. Cook it on a fire."},
	"cooked_meat": {"name": "Cooked meat", "kind": "food", "weight": 0.4, "stack": 10, "hunger": 45.0, "health": 8.0, "about": "The best meal in the forest."},
	"raw_fish": {"name": "Raw fish", "kind": "food", "weight": 0.4, "stack": 10, "hunger": 10.0, "health": -8.0, "about": "Cook it on a fire first."},
	"cooked_fish": {"name": "Cooked fish", "kind": "food", "weight": 0.35, "stack": 10, "hunger": 34.0, "health": 6.0, "about": "Grilled over the campfire."},

	"flask_empty": {"name": "Empty flask", "kind": "resource", "weight": 0.2, "stack": 3, "about": "Fill it at the river or the lake."},
	"flask_river": {"name": "River water", "kind": "food", "weight": 0.9, "stack": 3, "thirst": 45.0, "health": -10.0, "leaves": "flask_empty", "about": "Not safe. Boil it on a fire to make clean water."},
	"flask_clean": {"name": "Clean water", "kind": "food", "weight": 0.9, "stack": 3, "thirst": 65.0, "leaves": "flask_empty", "about": "Boiled and safe to drink."},

	"herb": {"name": "Healing herb", "kind": "medicine", "weight": 0.05, "stack": 20, "health": 9.0, "about": "White flowers. Chew it, or make a bandage."},
	"bandage": {"name": "Bandage", "kind": "medicine", "weight": 0.1, "stack": 5, "health": 45.0, "about": "Closes wounds."},

	"stone_knife": {"name": "Stone knife", "kind": "tool", "weight": 0.5, "stack": 1, "damage": 15.0, "reach": 1.7, "swing": "stab", "blade": true, "about": "Cuts meat from animals. A weak weapon."},
	"stone_axe": {"name": "Stone axe", "kind": "tool", "weight": 1.4, "stack": 1, "damage": 22.0, "reach": 1.9, "swing": "chop", "blade": true, "chops": 1.0, "about": "Hit trees for wood and rocks for stone."},
	"spear": {"name": "Spear", "kind": "weapon", "weight": 1.6, "stack": 1, "damage": 30.0, "reach": 2.7, "swing": "stab", "blade": true, "about": "Long reach. Keeps boars and wolves away."},
	"bow": {"name": "Bow", "kind": "weapon", "weight": 1.0, "stack": 1, "ranged": "bow", "damage": 46.0, "ammo": "arrow", "about": "Hold to draw, let go to shoot. Quiet, so animals nearby stay calm."},
	"rifle": {"name": "Hunting rifle", "kind": "weapon", "weight": 3.8, "stack": 1, "ranged": "rifle", "damage": 95.0, "ammo": "cartridge", "about": "Strong and accurate, but the shot scares every animal around."},
	"torch": {"name": "Torch", "kind": "tool", "weight": 0.6, "stack": 1, "damage": 12.0, "reach": 1.7, "swing": "chop", "tilt": 62.0, "about": "Keeps you warm, and wolves keep their distance."},
	"fishing_rod": {"name": "Fishing rod", "kind": "tool", "weight": 0.8, "stack": 1, "tilt": 28.0, "about": "Use it facing the water. Pull when the float goes under."},

	"arrow": {"name": "Arrow", "kind": "ammo", "weight": 0.05, "stack": 30, "about": "For the bow. Arrows that miss can be picked up again."},
	"cartridge": {"name": "Rifle cartridge", "kind": "ammo", "weight": 0.03, "stack": 30, "about": "For the hunting rifle. Only found in chests."},

	"campfire": {"name": "Campfire", "kind": "camp", "weight": 4.0, "stack": 1, "about": "Place it to cook, boil water and get warm."},
	"shelter": {"name": "Shelter", "kind": "camp", "weight": 6.0, "stack": 1, "about": "Place it to rest and heal."},
	"storage_box": {"name": "Storage box", "kind": "camp", "weight": 5.0, "stack": 1, "about": "Place it to store what you can't carry."},
}

static var _meshes: Dictionary[String, Mesh] = {}


static func get_item(id: String) -> Dictionary:
	return ITEMS.get(id, {})


static func title(id: String) -> String:
	return ITEMS[id]["name"]


static func icon(id: String) -> Texture2D:
	return load(ICONS + id + ".png")


## Can this go in the hand?
static func is_holdable(id: String) -> bool:
	return ITEMS[id]["kind"] in ["tool", "weapon", "food", "medicine", "camp"]


static func is_eatable(id: String) -> bool:
	return ITEMS[id]["kind"] in ["food", "medicine"]


static func mesh(object_name: String) -> Mesh:
	if _meshes.is_empty():
		var root := (load(MODELS) as PackedScene).instantiate()
		for node: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
			for i in node.mesh.get_surface_count():
				node.mesh.surface_set_material(i, Materials.survivor("Item"))
			_meshes[String(node.name)] = node.mesh
		root.free()
	assert(_meshes.has(object_name), "items.glb has no object named " + object_name)
	return _meshes[object_name]
