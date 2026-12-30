class_name ItemDb
## Every item in the game. Add an item here, and a mesh with the same name to
## tools/build_items.py, and it works in the bag, in the hand and on the ground.

const MODELS := "res://assets/models/items.glb"
const ICONS := "res://assets/icons/"

## kind: resource, food, medicine, tool, weapon, ammo, camp, gear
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

	"canned_food": {"name": "Canned food", "kind": "food", "weight": 0.35, "stack": 10, "hunger": 38.0, "about": "Ready to eat, no fire needed."},
	"energy_drink": {"name": "Energy drink", "kind": "food", "weight": 0.35, "stack": 10, "thirst": 40.0, "stamina": 100.0, "about": "Water for the body and new energy to run."},

	"matches": {"name": "Matches", "kind": "resource", "weight": 0.01, "stack": 40, "about": "With one match and 2 wood you have a fire. Without matches you need 4 wood and 4 stones."},
	"flask_empty": {"name": "Empty flask", "kind": "resource", "weight": 0.2, "stack": 3, "about": "Fill it at the river or the lake."},
	"flask_river": {"name": "River water", "kind": "food", "weight": 0.9, "stack": 3, "thirst": 45.0, "health": -10.0, "leaves": "flask_empty", "about": "Not safe. Boil it on a fire to make clean water."},
	"flask_clean": {"name": "Clean water", "kind": "food", "weight": 0.9, "stack": 3, "thirst": 65.0, "leaves": "flask_empty", "about": "Boiled and safe to drink."},

	"herb": {"name": "Healing herb", "kind": "medicine", "weight": 0.05, "stack": 20, "health": 9.0, "about": "White flowers. Chew it, or make a bandage."},
	"bandage": {"name": "Bandage", "kind": "medicine", "weight": 0.1, "stack": 5, "health": 45.0, "about": "Closes wounds."},
	"medkit": {"name": "Medical kit", "kind": "medicine", "weight": 0.8, "stack": 3, "health": 100.0, "about": "Heals you completely."},

	"stone_knife": {"name": "Stone knife", "kind": "tool", "weight": 0.5, "stack": 1, "damage": 15.0, "reach": 1.7, "swing": "stab", "blade": true, "about": "Cuts meat from animals. A weak weapon."},
	"stone_axe": {"name": "Stone axe", "kind": "tool", "weight": 1.4, "stack": 1, "damage": 22.0, "reach": 1.9, "swing": "chop", "blade": true, "chops": 1.0, "about": "Hit trees for wood and rocks for stone."},
	"spear": {"name": "Spear", "kind": "weapon", "weight": 1.6, "stack": 1, "damage": 30.0, "reach": 2.7, "swing": "stab", "blade": true, "about": "Long reach. Keeps boars and wolves away."},
	"bow": {"name": "Bow", "kind": "weapon", "weight": 1.0, "stack": 1, "ranged": "bow", "damage": 46.0, "ammo": "arrow", "about": "Hold to draw, let go to shoot. Quiet, so animals nearby stay calm."},
	"rifle": {"name": "Hunting rifle", "kind": "weapon", "weight": 3.8, "stack": 1, "ranged": "rifle", "damage": 95.0, "ammo": "cartridge", "about": "Strong and accurate, but the shot scares every animal around.",
		"mag": 5, "rate": 1.3, "reload": 2.4, "range": 220.0, "spread": 0.5, "kick": 0.035, "noise": 95.0, "zoom": 34.0, "bolt": true},
	"pistol": {"name": "Pistol", "kind": "weapon", "weight": 0.9, "stack": 1, "ranged": "pistol", "damage": 24.0, "ammo": "light_ammo", "about": "Light and quick. Good against rabbits and wolves close by.",
		"mag": 12, "rate": 0.2, "reload": 1.4, "range": 90.0, "spread": 1.6, "kick": 0.012, "noise": 45.0, "zoom": 46.0, "pitch": 1.35, "volume": -3.0},
	"revolver": {"name": "Revolver", "kind": "weapon", "weight": 1.3, "stack": 1, "ranged": "pistol", "damage": 52.0, "ammo": "light_ammo", "about": "Six heavy shots. Hits much harder than the pistol.",
		"mag": 6, "rate": 0.42, "reload": 2.2, "range": 110.0, "spread": 1.2, "kick": 0.03, "noise": 60.0, "zoom": 44.0, "pitch": 1.1},
	"smg": {"name": "Submachine gun", "kind": "weapon", "weight": 2.6, "stack": 1, "ranged": "rifle", "damage": 15.0, "ammo": "light_ammo", "about": "Hold the trigger for very fast fire at close range.",
		"mag": 30, "rate": 0.075, "auto": true, "reload": 1.7, "range": 90.0, "spread": 2.2, "kick": 0.006, "noise": 50.0, "zoom": 44.0, "pitch": 1.5, "volume": -5.0},
	"shotgun": {"name": "Pump shotgun", "kind": "weapon", "weight": 3.2, "stack": 1, "ranged": "rifle", "damage": 14.0, "pellets": 9, "ammo": "shell", "about": "Nine pellets in one shot. Stops a boar up close, weak far away.",
		"mag": 6, "rate": 0.85, "reload": 2.6, "range": 45.0, "spread": 3.2, "kick": 0.05, "noise": 75.0, "zoom": 48.0, "pitch": 0.8, "volume": 1.0, "bolt": true},
	"assault_rifle": {"name": "Assault rifle", "kind": "weapon", "weight": 3.4, "stack": 1, "ranged": "rifle", "damage": 27.0, "ammo": "medium_ammo", "about": "Steady automatic fire. The best gun for almost everything.",
		"mag": 30, "rate": 0.11, "auto": true, "reload": 2.0, "range": 180.0, "spread": 1.3, "kick": 0.009, "noise": 80.0, "zoom": 36.0, "pitch": 1.15, "volume": -2.0},
	"ak47": {"name": "AK-47", "kind": "weapon", "weight": 4.0, "stack": 1, "ranged": "rifle", "damage": 36.0, "ammo": "medium_ammo", "about": "Hits hard with every shot, but kicks more than other rifles.",
		"mag": 30, "rate": 0.125, "auto": true, "reload": 2.2, "range": 190.0, "spread": 1.6, "kick": 0.015, "noise": 90.0, "zoom": 38.0, "pitch": 1.0, "volume": 0.0},
	"m4": {"name": "M4 carbine", "kind": "weapon", "weight": 3.1, "stack": 1, "ranged": "rifle", "damage": 25.0, "ammo": "medium_ammo", "about": "Fast, light and easy to keep on target.",
		"mag": 30, "rate": 0.09, "auto": true, "reload": 1.8, "range": 190.0, "spread": 1.0, "kick": 0.007, "noise": 80.0, "zoom": 34.0, "pitch": 1.25, "volume": -2.0},
	"mp40": {"name": "MP40", "kind": "weapon", "weight": 3.0, "stack": 1, "ranged": "rifle", "damage": 19.0, "ammo": "light_ammo", "about": "Very strong up close, with almost no kick.",
		"mag": 32, "rate": 0.085, "auto": true, "reload": 1.9, "range": 85.0, "spread": 2.0, "kick": 0.005, "noise": 50.0, "zoom": 46.0, "pitch": 1.4, "volume": -4.0},
	"svd": {"name": "SVD sniper", "kind": "weapon", "weight": 4.3, "stack": 1, "ranged": "rifle", "damage": 78.0, "ammo": "cartridge", "about": "A sniper rifle that fires quickly, shot after shot.",
		"mag": 10, "rate": 0.4, "reload": 2.4, "range": 280.0, "spread": 1.6, "kick": 0.03, "noise": 110.0, "zoom": 18.0, "scope": true, "pitch": 0.85, "volume": 1.0},
	"double_barrel": {"name": "Double-barrel shotgun", "kind": "weapon", "weight": 3.0, "stack": 1, "ranged": "rifle", "damage": 18.0, "pellets": 10, "ammo": "shell", "about": "Two very strong shots, one right after the other.",
		"mag": 2, "rate": 0.22, "reload": 1.8, "range": 38.0, "spread": 3.8, "kick": 0.06, "noise": 80.0, "zoom": 50.0, "pitch": 0.72, "volume": 2.0},
	"machine_gun": {"name": "Machine gun", "kind": "weapon", "weight": 7.0, "stack": 1, "ranged": "rifle", "damage": 30.0, "ammo": "medium_ammo", "about": "Eighty shots before you reload, but heavy and not precise.",
		"mag": 80, "rate": 0.095, "auto": true, "reload": 3.6, "range": 180.0, "spread": 2.0, "kick": 0.010, "noise": 95.0, "zoom": 42.0, "pitch": 0.95, "volume": -1.0},
	"sniper": {"name": "Sniper rifle", "kind": "weapon", "weight": 5.5, "stack": 1, "ranged": "rifle", "damage": 150.0, "ammo": "cartridge", "about": "Aim to look through the scope. One shot brings down any animal.",
		"mag": 5, "rate": 1.5, "reload": 2.8, "range": 320.0, "spread": 1.8, "kick": 0.05, "noise": 120.0, "zoom": 13.0, "scope": true, "pitch": 0.75, "volume": 2.0, "bolt": true},
	"torch": {"name": "Torch", "kind": "tool", "weight": 0.6, "stack": 1, "damage": 12.0, "reach": 1.7, "swing": "chop", "tilt": 62.0, "about": "Keeps you warm, and wolves keep their distance."},
	"fishing_rod": {"name": "Fishing rod", "kind": "tool", "weight": 0.8, "stack": 1, "tilt": 28.0, "about": "Use it facing the water. Pull when the float goes under."},

	"arrow": {"name": "Arrow", "kind": "ammo", "weight": 0.05, "stack": 30, "about": "For the bow. Arrows that miss can be picked up again."},
	"cartridge": {"name": "Rifle cartridge", "kind": "ammo", "weight": 0.03, "stack": 30, "about": "For the hunting rifle, the sniper rifle and the SVD."},
	"light_ammo": {"name": "Light ammo", "kind": "ammo", "weight": 0.012, "stack": 120, "about": "For the pistol, revolver, MP40 and submachine gun."},
	"medium_ammo": {"name": "Rifle ammo", "kind": "ammo", "weight": 0.016, "stack": 120, "about": "For the AK-47, M4, assault rifle and machine gun."},
	"shell": {"name": "Shotgun shells", "kind": "ammo", "weight": 0.04, "stack": 40, "about": "For both shotguns."},

	"helmet": {"name": "Helmet", "kind": "gear", "wear": "head", "weight": 1.2, "stack": 1, "armor": 0.18, "bone": "Head", "at": Vector3(0.0, 1.695, 0.05), "about": "Takes 18 % off every bite and hit."},
	"vest": {"name": "Armour vest", "kind": "gear", "wear": "body", "weight": 4.0, "stack": 1, "armor": 0.34, "bone": "Chest", "at": Vector3(0.0, 1.25, 0.035), "about": "Takes 34 % off every bite and hit."},
	"big_pack": {"name": "Large backpack", "kind": "gear", "wear": "back", "weight": 1.5, "stack": 1, "slots": 12, "carry": 20.0, "bone": "Chest", "at": Vector3(0.0, 1.27, -0.23), "mesh": "big_pack_worn", "about": "12 more places and 20 kg more to carry."},

	"campfire": {"name": "Campfire", "kind": "camp", "weight": 4.0, "stack": 1, "about": "Place it to cook, boil water and get warm."},
	"shelter": {"name": "Shelter", "kind": "camp", "weight": 6.0, "stack": 1, "about": "Place it to rest and heal."},
	"tent": {"name": "Tent", "kind": "camp", "weight": 3.5, "stack": 1, "about": "Sleep in it until the morning. You also wake up here after losing a life."},
	"glow_wall": {"name": "Glow wall", "kind": "camp", "weight": 0.5, "stack": 6, "about": "Throw it down for cover. It stops shots and animals for two minutes, or until it is shot to pieces."},
	"gate_key": {"name": "Gate key", "kind": "resource", "weight": 0.05, "stack": 6, "about": "Enemy leaders carry these. Three open the gate in the north."},
	"storage_box": {"name": "Storage box", "kind": "camp", "weight": 5.0, "stack": 1, "about": "Place it to store what you can't carry."},
}

static var _icons: Dictionary[String, Texture2D] = {}
static var _meshes: Dictionary[String, Mesh] = {}


static func get_item(id: String) -> Dictionary:
	return ITEMS.get(id, {})


static func title(id: String) -> String:
	return ITEMS[id]["name"]


## Kept in memory, because drawing commands do not keep a picture alive.
static func icon(id: String) -> Texture2D:
	if not _icons.has(id):
		_icons[id] = load(ICONS + id + ".png")
	return _icons[id]


## Can this go in the hand?
static func is_holdable(id: String) -> bool:
	return ITEMS[id]["kind"] in ["tool", "weapon", "food", "medicine", "camp"]


static func is_gun(id: String) -> bool:
	return ITEMS.has(id) and ITEMS[id].has("mag")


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
