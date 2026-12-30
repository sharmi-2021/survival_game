class_name Recipes
## What can be made, from what, and how long it takes.

## fire = true: only next to a burning campfire.
const ALL: Array[Dictionary] = [
	{"makes": "rope", "count": 1, "needs": {"leaves": 3}, "seconds": 1.0},
	{"makes": "stone_knife", "count": 1, "needs": {"wood": 1, "stone": 1, "leaves": 2}, "seconds": 1.5},
	{"makes": "stone_axe", "count": 1, "needs": {"wood": 2, "stone": 2, "rope": 1}, "seconds": 2.0},
	{"makes": "spear", "count": 1, "needs": {"wood": 2, "stone": 1, "rope": 1}, "seconds": 2.0},
	{"makes": "bow", "count": 1, "needs": {"wood": 3, "rope": 2}, "seconds": 2.5},
	{"makes": "arrow", "count": 4, "needs": {"wood": 1, "stone": 1, "leaves": 1}, "seconds": 1.5},
	{"makes": "torch", "count": 1, "needs": {"wood": 1, "leaves": 3}, "seconds": 1.0},
	{"makes": "fishing_rod", "count": 1, "needs": {"wood": 2, "rope": 2}, "seconds": 2.0},
	{"makes": "campfire", "count": 1, "needs": {"matches": 1, "wood": 2}, "seconds": 1.0},
	{"makes": "campfire", "count": 1, "needs": {"wood": 4, "stone": 4}, "seconds": 2.0},
	{"makes": "shelter", "count": 1, "needs": {"wood": 10, "leaves": 12, "rope": 2}, "seconds": 4.0},
	{"makes": "tent", "count": 1, "needs": {"wood": 4, "leaves": 12, "rope": 3}, "seconds": 4.0},
	{"makes": "glow_wall", "count": 1, "needs": {"stone": 3, "leaves": 2}, "seconds": 1.5},
	{"makes": "storage_box", "count": 1, "needs": {"wood": 8, "rope": 1}, "seconds": 3.0},
	{"makes": "bandage", "count": 1, "needs": {"herb": 2, "leaves": 2}, "seconds": 1.5},
	{"makes": "fruit_salad", "count": 1, "needs": {"berries": 3, "apple": 2}, "seconds": 1.5},
	{"makes": "cooked_meat", "count": 1, "needs": {"raw_meat": 1}, "seconds": 3.0, "fire": true},
	{"makes": "cooked_fish", "count": 1, "needs": {"raw_fish": 1}, "seconds": 2.5, "fire": true},
	{"makes": "flask_clean", "count": 1, "needs": {"flask_river": 1}, "seconds": 3.0, "fire": true},
]


static func needs_fire(recipe: Dictionary) -> bool:
	return recipe.get("fire", false)


static func all_for(id: String) -> Array[Dictionary]:
	return ALL.filter(func(recipe: Dictionary) -> bool: return recipe["makes"] == id)


static func for_item(id: String) -> Dictionary:
	for recipe in ALL:
		if recipe["makes"] == id:
			return recipe
	return {}
