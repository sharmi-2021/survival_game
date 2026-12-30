class_name BagPanel
extends Control
## The bag: items, crafting, and the content of an open chest.

signal closed

enum Tab { BAG, CRAFT }

var survivor: Survivor
var chest: SupplyChest
var tab := Tab.BAG
var cooking := false

var _content := VBoxContainer.new()
var _tabs := HBoxContainer.new()
var _weight := UiKit.label("", 17, UiKit.MUTED)
var _selected := ""
var _rows: Array[Dictionary] = []
var _dirty := false
var _scroll := 0


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var dim := ColorRect.new()
	dim.color = Color(UiKit.INK, 0.55)
	dim.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(dim)
	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override("panel", UiKit.box(UiKit.PANEL, UiKit.LINE, 1, 16))
	var width := minf(940.0, get_viewport_rect().size.x - 40.0)
	var height := minf(600.0, get_viewport_rect().size.y - 36.0)
	frame.set_anchors_and_offsets_preset(PRESET_CENTER)
	frame.custom_minimum_size = Vector2(width, height)
	frame.grow_horizontal = GROW_DIRECTION_BOTH
	frame.grow_vertical = GROW_DIRECTION_BOTH
	add_child(frame)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	frame.add_child(box)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 10)
	box.add_child(top)
	_tabs.add_theme_constant_override("separation", 8)
	top.add_child(_tabs)
	var gap := Control.new()
	gap.size_flags_horizontal = SIZE_EXPAND_FILL
	top.add_child(gap)
	_weight.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	top.add_child(_weight)
	var close := UiKit.button("Close", func() -> void: closed.emit())
	top.add_child(close)
	_content.size_flags_vertical = SIZE_EXPAND_FILL
	box.add_child(_content)
	survivor.inventory.changed.connect(_mark)
	survivor.held_changed.connect(_mark)
	if chest:
		chest.content.changed.connect(_mark)
	_rebuild()


func _mark() -> void:
	_dirty = true


func _process(_delta: float) -> void:
	if _dirty:
		_rebuild()
	for row in _rows:
		var recipe: Dictionary = row["recipe"]
		var button: Button = row["button"]
		var problem := survivor.why_not_craft(recipe)
		var busy := not survivor.crafting.is_empty()
		button.disabled = busy or problem != ""
		if busy and survivor.crafting == recipe:
			button.text = "%d %%" % int(survivor.craft_progress() * 100.0)
		else:
			button.text = "Cook" if Recipes.needs_fire(recipe) else "Make"
		(row["note"] as Label).text = problem if problem == "Needs a burning campfire" else ""


func _rebuild() -> void:
	_dirty = false
	_rows.clear()
	for child in _content.get_children():
		if child is ScrollContainer:
			_scroll = child.scroll_vertical
		child.queue_free()
		_content.remove_child(child)
	for child in _tabs.get_children():
		child.queue_free()
		_tabs.remove_child(child)
	if chest:
		_tabs.add_child(UiKit.title(chest.title, 30))
		_build_chest()
	else:
		for entry: Array in [["Bag", Tab.BAG], ["Craft", Tab.CRAFT]]:
			_tabs.add_child(UiKit.button(entry[0], func() -> void:
				tab = entry[1]
				_scroll = 0
				_rebuild(), tab == entry[1]))
		if tab == Tab.BAG:
			_build_bag()
		else:
			_build_craft()
	var bag := survivor.inventory
	_weight.text = "%.1f / %.0f kg" % [bag.weight(), bag.max_weight]


func _grid(inventory: Inventory, columns: int, on_press: Callable) -> ScrollContainer:
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var grid := GridContainer.new()
	grid.columns = columns
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	scroll.add_child(grid)
	for i in inventory.max_slots:
		var button := ItemButton.new()
		if i < inventory.slots.size():
			var id: String = inventory.slots[i]["id"]
			button.show_item(id, inventory.slots[i]["count"])
			button.is_chosen = id == _selected and chest == null
			button.pressed.connect(on_press.bind(id, inventory.slots[i]["count"]))
		else:
			button.disabled = true
		grid.add_child(button)
	return scroll


# --- Bag ------------------------------------------------------------------------

func _build_bag() -> void:
	var row := HBoxContainer.new()
	row.size_flags_vertical = SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 18)
	_content.add_child(row)
	if survivor.inventory.count(_selected) == 0:
		_selected = "" if survivor.inventory.is_empty() else survivor.inventory.slots[0]["id"]
	var left := VBoxContainer.new()
	left.size_flags_horizontal = SIZE_EXPAND_FILL
	left.add_theme_constant_override("separation", 10)
	row.add_child(left)
	left.add_child(_grid(survivor.inventory, 6, func(id: String, _count: int) -> void:
		_selected = id
		SoundBank.ui_click()
		_rebuild()))
	if not survivor.worn.is_empty():
		left.add_child(_worn_row())
	var side := VBoxContainer.new()
	side.custom_minimum_size.x = 300
	side.add_theme_constant_override("separation", 9)
	row.add_child(side)
	if _selected == "":
		var empty := UiKit.label("Your bag is empty. Collect wood, stones and fruit in the forest.", 19, UiKit.MUTED)
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		side.add_child(empty)
		return
	var item := ItemDb.get_item(_selected)
	side.add_child(UiKit.title(item["name"], 28))
	var about := UiKit.label(item["about"], 18, UiKit.MUTED)
	about.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	side.add_child(about)
	side.add_child(UiKit.label(_facts(item), 18))
	var gap := Control.new()
	gap.size_flags_vertical = SIZE_EXPAND_FILL
	side.add_child(gap)
	var id := _selected
	if ItemDb.is_eatable(id):
		side.add_child(UiKit.button("Drink" if id.begins_with("flask") else "Eat" if item["kind"] == "food" else "Use", func() -> void: survivor.eat(id), true))
	elif item["kind"] == "camp":
		side.add_child(UiKit.button("Place in front of you", func() -> void:
			if survivor.place(id):
				closed.emit(), true))
	elif item["kind"] == "gear":
		side.add_child(UiKit.button("Wear", func() -> void: survivor.wear(id), true))
	elif ItemDb.is_holdable(id):
		side.add_child(UiKit.button("Put away" if survivor.held == id else "Take in hand", func() -> void:
			if survivor.held == id:
				survivor.hold("")
			else:
				_to_belt(id)
				survivor.hold(id)
			_rebuild(), true))
	if ItemDb.is_holdable(id) and not survivor.belt.has(id):
		side.add_child(UiKit.button("Put on belt", func() -> void:
			_to_belt(id)
			_rebuild()))
	side.add_child(UiKit.button("Drop 1", func() -> void: survivor.drop(id, 1)))
	if survivor.inventory.count(id) > 1:
		side.add_child(UiKit.button("Drop all", func() -> void: survivor.drop(id, survivor.inventory.count(id))))


## What the survivor wears. Tap a piece to take it off.
func _worn_row() -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var label := UiKit.label("Wearing", 18, UiKit.MUTED)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(label)
	for place: String in survivor.worn:
		var slot := ItemButton.new()
		slot.custom_minimum_size = Vector2(60, 60)
		slot.show_item(survivor.worn[place], 1)
		slot.pressed.connect(func() -> void: survivor.take_off(place))
		row.add_child(slot)
	var armor := UiKit.label("Protection %d %%" % int(survivor.armor() * 100.0), 18, UiKit.MUTED)
	armor.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(armor)
	return row


func _to_belt(id: String) -> void:
	if survivor.belt.has(id):
		survivor.belt_index = survivor.belt.find(id)
		return
	var slot := survivor.belt.find("")
	if slot < 0:
		slot = survivor.belt_index
	survivor.belt_index = slot
	survivor.set_belt(slot, id)


func _facts(item: Dictionary) -> String:
	var lines: Array[String] = []
	for entry: Array in [["hunger", "Food"], ["thirst", "Water"], ["health", "Health"]]:
		if float(item.get(entry[0], 0.0)) != 0.0:
			lines.append("%s %+d" % [entry[1], int(item[entry[0]])])
	if item.has("stamina"):
		lines.append("Energy %+d" % int(item["stamina"]))
	if item.has("armor"):
		lines.append("Protection %d %%" % int(float(item["armor"]) * 100.0))
	if item.has("damage"):
		lines.append("Damage %d%s" % [int(item["damage"]), " x %d" % item["pellets"] if item.has("pellets") else ""])
	if item.has("mag"):
		lines.append("Magazine %d, %s" % [item["mag"], "automatic" if item.get("auto", false) else "single shots"])
	if item.has("ammo"):
		lines.append("%s left: %d" % [ItemDb.title(item["ammo"]), survivor.inventory.count(item["ammo"])])
	lines.append("Weight %.2f kg each" % float(item["weight"]))
	return "\n".join(lines)


# --- Chest ----------------------------------------------------------------------

func _build_chest() -> void:
	var row := HBoxContainer.new()
	row.size_flags_vertical = SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 22)
	_content.add_child(row)
	for entry: Array in [["In the chest. Tap to take", chest.content, true], ["Your bag. Tap to put in", survivor.inventory, false]]:
		var side := VBoxContainer.new()
		side.size_flags_horizontal = SIZE_EXPAND_FILL
		row.add_child(side)
		side.add_child(UiKit.label(entry[0], 18, UiKit.MUTED))
		var taking: bool = entry[2]
		side.add_child(_grid(entry[1], 5, func(id: String, count: int) -> void:
			SoundBank.ui_click()
			if taking:
				take(id, count)
			else:
				survivor.inventory.move_to(chest.content, id, count)))
	_content.add_child(UiKit.button("Take everything", take_all, true))


func take(id: String, count: int) -> void:
	var got := survivor.collect(id, mini(count, chest.content.count(id)))
	if got > 0:
		chest.content.remove(id, got)


func take_all() -> void:
	for slot in chest.content.to_array():
		take(slot["id"], slot["count"])
	if chest.content.is_empty():
		closed.emit()


# --- Crafting --------------------------------------------------------------------

func _build_craft() -> void:
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var list := VBoxContainer.new()
	list.size_flags_horizontal = SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 8)
	scroll.add_child(list)
	_content.add_child(scroll)
	var recipes := Recipes.ALL.duplicate()
	if cooking:                                  # fire recipes first, next to a fire
		recipes.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return Recipes.needs_fire(a) and not Recipes.needs_fire(b))
	for recipe: Dictionary in recipes:
		list.add_child(_recipe_row(recipe))
	scroll.set_deferred("scroll_vertical", _scroll)


func _recipe_row(recipe: Dictionary) -> Control:
	var id: String = recipe["makes"]
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiKit.box(Color("ffffff0d"), Color.TRANSPARENT, 0, 7))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	panel.add_child(row)
	row.add_child(_picture(id, 54))
	var names := VBoxContainer.new()
	names.custom_minimum_size.x = 190
	names.alignment = BoxContainer.ALIGNMENT_CENTER
	var count: int = recipe["count"]
	names.add_child(UiKit.label(ItemDb.title(id) + (" x%d" % count if count > 1 else ""), 20))
	var note := UiKit.label("", 15, UiKit.EMBER.lightened(0.2))
	names.add_child(note)
	row.add_child(names)
	var needs: Dictionary = recipe["needs"]
	for need: String in needs:
		var have := survivor.inventory.count(need)
		row.add_child(_picture(need, 36))
		var label := UiKit.label("%d/%d %s" % [mini(have, 99), needs[need], ItemDb.title(need).to_lower()], 16, UiKit.BONE if have >= needs[need] else Color("ff9a86"))
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(label)
	var gap := Control.new()
	gap.size_flags_horizontal = SIZE_EXPAND_FILL
	row.add_child(gap)
	var button := UiKit.button("Make", func() -> void: survivor.start_craft(recipe), true)
	button.custom_minimum_size = Vector2(96, 50)
	button.alignment = HORIZONTAL_ALIGNMENT_CENTER
	row.add_child(button)
	_rows.append({"recipe": recipe, "button": button, "note": note})
	return panel


func _picture(id: String, side: float) -> TextureRect:
	var picture := TextureRect.new()
	picture.texture = ItemDb.icon(id)
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	picture.custom_minimum_size = Vector2(side, side)
	return picture
