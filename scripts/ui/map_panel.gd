class_name MapPanel
extends Control
## The big map. Tap anywhere to set a destination, or choose what to look for in
## the list. Drag to move, zoom with the wheel, two fingers or the buttons.

signal closed

const REACH := 130.0                 ## Metres from the middle that can be walked to.
const ZOOM_MAX := 6.0
const NAMES_FROM := 2.2              ## Zoom from which guns and gear show their names.
const TAP := 9.0                     ## Pixels a finger may slip and still tap.
const ROWS: Array[Array] = [
	["Animals", ["deer", "boar", "rabbit", "wolf"]],
	["Equipment", ["helmet", "vest", "big_pack", "tent", "medkit", "matches"]],
	["Guns", ["ak47", "m4", "assault_rifle", "machine_gun", "smg", "mp40", "sniper", "svd", "rifle", "shotgun", "double_barrel", "revolver"]],
	["Ammo", ["light_ammo", "medium_ammo", "shell", "cartridge"]],
	["Food and places", ["canned_food", "energy_drink", "water", "camp", "chest", "drop", "enemy_camp", "gate"]],
]
const PLACES := {"water": "Water", "camp": "Camp", "chest": "Chest", "drop": "Supply drop", "enemy_camp": "Enemy camp", "gate": "Gate"}

var survivor: Survivor
var hud: SurvivalHud
var camp := Vector3.ZERO

var _map := Control.new()
var _list := VBoxContainer.new()
var _about := UiKit.label("", 19)
var _clear: Button
var _rows: Dictionary[String, Label] = {}
var _buttons: Dictionary[String, Button] = {}
var _center := Vector2.ZERO          ## World x and z in the middle of the map.
var _zoom := 1.0
var _fingers: Dictionary[int, Vector2] = {}
var _pressed_at := Vector2.INF
var _moved := false
var _wait := 0.0
var _wanted := ""                    ## Chosen in the list; drawn larger.


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var dim := ColorRect.new()
	dim.color = Color(UiKit.INK, 0.7)
	dim.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(dim)
	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override("panel", UiKit.box(UiKit.PANEL, UiKit.LINE, 1, 12))
	frame.set_anchors_and_offsets_preset(PRESET_FULL_RECT, PRESET_MODE_MINSIZE, 14)
	add_child(frame)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	frame.add_child(row)

	_map.size_flags_horizontal = SIZE_EXPAND_FILL
	_map.size_flags_stretch_ratio = 1.9
	_map.clip_contents = true
	_map.draw.connect(_draw_map)
	_map.gui_input.connect(_on_map_input)
	row.add_child(_map)
	var zoom := VBoxContainer.new()
	zoom.set_anchors_and_offsets_preset(PRESET_BOTTOM_RIGHT, PRESET_MODE_MINSIZE, 10)
	zoom.grow_horizontal = GROW_DIRECTION_BEGIN
	zoom.grow_vertical = GROW_DIRECTION_BEGIN
	_map.add_child(zoom)
	for entry: Array in [["+", 1.5], ["–", 1.0 / 1.5]]:
		var button := UiKit.button(entry[0], func() -> void: zoom_by(entry[1], _map.size * 0.5))
		button.custom_minimum_size = Vector2(54, 54)
		button.alignment = HORIZONTAL_ALIGNMENT_CENTER
		button.add_theme_stylebox_override("normal", UiKit.box(Color(0, 0, 0, 0.6), Color("ffffff40"), 1, 6))
		zoom.add_child(button)

	var side := VBoxContainer.new()
	side.size_flags_horizontal = SIZE_EXPAND_FILL
	side.custom_minimum_size.x = 320
	side.add_theme_constant_override("separation", 8)
	row.add_child(side)
	var top := HBoxContainer.new()
	side.add_child(top)
	var title := UiKit.title("Map", 30)
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	top.add_child(title)
	top.add_child(UiKit.button("Close", func() -> void: closed.emit()))
	_about.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	side.add_child(_about)
	_clear = UiKit.button("Remove destination", func() -> void:
		hud.set_waypoint(null)
		_wanted = ""
		_refresh())
	side.add_child(_clear)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	side.add_child(scroll)
	_list.size_flags_horizontal = SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 5)
	scroll.add_child(_list)
	for group: Array in ROWS:
		_list.add_child(UiKit.label(group[0], 16, UiKit.MUTED))
		for what: String in group[1]:
			_list.add_child(_row(what))
	var here := survivor.body.global_position
	_zoom = 1.6
	_center = Vector2(here.x, here.z)
	_refresh()


func _row(what: String) -> Button:
	var button := UiKit.button("", func() -> void: go_to_nearest(what))
	button.custom_minimum_size.y = 48
	button.mouse_filter = MOUSE_FILTER_PASS        # so the list can be dragged on it
	var line := HBoxContainer.new()
	line.set_anchors_and_offsets_preset(PRESET_FULL_RECT, PRESET_MODE_MINSIZE, 5)
	line.add_theme_constant_override("separation", 10)
	line.mouse_filter = MOUSE_FILTER_IGNORE
	button.add_child(line)
	var picture := Control.new()
	picture.custom_minimum_size = Vector2(38, 38)
	picture.mouse_filter = MOUSE_FILTER_IGNORE
	picture.draw.connect(func() -> void: _draw_picture(picture, what))
	line.add_child(picture)
	var name_ := UiKit.label(name_of(what), 18)
	name_.size_flags_horizontal = SIZE_EXPAND_FILL
	name_.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_.mouse_filter = MOUSE_FILTER_IGNORE
	line.add_child(name_)
	var far := UiKit.label("", 17, UiKit.MUTED)
	far.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	far.mouse_filter = MOUSE_FILTER_IGNORE
	line.add_child(far)
	_rows[what] = far
	_buttons[what] = button
	return button


static func name_of(what: String) -> String:
	if ItemDb.ITEMS.has(what):
		return ItemDb.title(what)
	return PLACES.get(what, what.capitalize())


func _draw_picture(on: Control, what: String) -> void:
	var middle := on.size * 0.5
	if ItemDb.ITEMS.has(what):
		on.draw_texture_rect(ItemDb.icon(what), Rect2(Vector2.ZERO, on.size), false)
	elif Animal.KINDS.has(what):
		on.draw_circle(middle, 9.0, Minimap.ANIMAL[what])
	elif what == "water":
		on.draw_circle(middle + Vector2(0, 3), 8.0, Color("4d9fce"))
		on.draw_colored_polygon(PackedVector2Array([middle + Vector2(-7, 0), middle + Vector2(0, -13), middle + Vector2(7, 0)]), Color("4d9fce"))
	elif what == "enemy_camp":
		Minimap.draw_skull(on, middle, 11.0)
	elif what == "gate":
		on.draw_texture_rect(ItemDb.icon("gate_key"), Rect2(Vector2.ZERO, on.size), false)
	else:
		on.draw_texture_rect(ItemDb.icon("shelter" if what == "camp" else "storage_box"), Rect2(Vector2.ZERO, on.size), false)


func go_to_nearest(what: String) -> void:
	var way := Waypoint.nearest(what, survivor, camp)
	if way == null:
		return
	SoundBank.ui_click()
	_wanted = what
	hud.set_waypoint(way)
	# show both the player and the destination
	var here := survivor.body.global_position
	var there := way.position()
	_center = (Vector2(here.x, here.z) + Vector2(there.x, there.z)) * 0.5
	var need := maxf(absf(here.x - there.x), absf(here.z - there.z)) * 0.5 + 14.0
	_zoom = clampf(REACH / need * 0.9, 1.0, 3.0)
	_clamp_view()
	_refresh()


func _process(delta: float) -> void:
	_wait -= delta
	if _wait <= 0.0:
		_wait = 0.5
		_refresh()
	_map.queue_redraw()


func _refresh() -> void:
	var here := survivor.body.global_position
	for what: String in _rows:
		var way := Waypoint.nearest(what, survivor, camp)
		_rows[what].text = "%d m" % roundi(way.distance_from(here)) if way else "none"
		_buttons[what].disabled = way == null
		_buttons[what].modulate.a = 1.0 if way else 0.45
	var goal := hud.waypoint
	_clear.visible = goal != null
	_about.text = "Tap the map to choose where to go, or choose what you need:" if goal == null else "Going to: %s, %d m" % [goal.title, roundi(goal.distance_from(here))]


# --- Map view --------------------------------------------------------------------------

func _pixels_per_metre() -> float:
	return minf(_map.size.x, _map.size.y) * 0.5 / REACH * _zoom


func to_screen(at: Vector3) -> Vector2:
	return _map.size * 0.5 + (Vector2(at.x, at.z) - _center) * _pixels_per_metre()


func to_world(at: Vector2) -> Vector3:
	var flat := _center + (at - _map.size * 0.5) / _pixels_per_metre()
	return survivor.world.ground(Vector3(clampf(flat.x, -REACH, REACH), 0.0, clampf(flat.y, -REACH, REACH)))


func zoom_by(factor: float, around: Vector2) -> void:
	var before := (around - _map.size * 0.5) / _pixels_per_metre()
	_zoom = clampf(_zoom * factor, 1.0, ZOOM_MAX)
	_center += before - (around - _map.size * 0.5) / _pixels_per_metre()
	_clamp_view()


func _clamp_view() -> void:
	var half := _map.size * 0.5 / maxf(_pixels_per_metre(), 0.01)
	var free := Vector2(maxf(0.0, REACH - half.x), maxf(0.0, REACH - half.y))
	_center = _center.clamp(-free, free)


func _on_map_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed:
			_fingers[event.index] = event.position
			_moved = _moved or _fingers.size() > 1
		else:
			_fingers.erase(event.index)
	elif event is InputEventScreenDrag and _fingers.size() == 2:
		var old := _spread()
		_fingers[event.index] = event.position
		if old > 1.0:
			zoom_by(_spread() / old, _map.size * 0.5)
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			zoom_by(1.2, event.position)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			zoom_by(1.0 / 1.2, event.position)
		elif event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_pressed_at = event.position
				_moved = _fingers.size() > 1
			elif _pressed_at != Vector2.INF:
				if not _moved:
					choose(event.position)
				_pressed_at = Vector2.INF
	elif event is InputEventMouseMotion and _pressed_at != Vector2.INF and _fingers.size() < 2:
		if not _moved and event.position.distance_to(_pressed_at) > TAP:
			_moved = true
		if _moved:
			_center -= event.relative / _pixels_per_metre()
			_clamp_view()


func _spread() -> float:
	var points := _fingers.values()
	return points[0].distance_to(points[1]) if points.size() == 2 else 0.0


## A tap: the thing or animal under the finger, or else that place on the ground.
func choose(at: Vector2) -> void:
	var best: Waypoint = Waypoint.to_spot(to_world(at))
	var closest := 20.0
	for animal in survivor.world.wildlife.animals:
		var distance := to_screen(animal.global_position).distance_to(at)
		if not animal.is_dead() and distance < closest:
			closest = distance
			best = Waypoint.to_animal(animal)
	for chest in survivor.world.chests:
		var distance := to_screen(chest.global_position).distance_to(at)
		if distance < closest:
			closest = distance
			best = Waypoint.to_spot(chest.global_position, chest.title)
	for thing in survivor.world._loot:
		var distance := to_screen(thing.position).distance_to(at)
		if thing.active and distance < closest:
			closest = distance
			best = Waypoint.to_thing(thing)
	_wanted = ""
	SoundBank.ui_click()
	hud.set_waypoint(best)
	_refresh()


func _draw_map() -> void:
	var world := survivor.world
	_map.draw_rect(Rect2(Vector2.ZERO, _map.size), Color("2b3324"))
	var ground := hud.map_picture()
	var corner := to_screen(Vector3(-ForestTerrain.HALF, 0.0, -ForestTerrain.HALF))
	if ground:
		_map.draw_texture_rect(ground, Rect2(corner, Vector2.ONE * ForestTerrain.HALF * 2.0 * _pixels_per_metre()), false)
	var here := to_screen(survivor.body.global_position)
	var goal := hud.waypoint
	if goal:
		_map.draw_dashed_line(here, to_screen(goal.position()), Color(0, 0, 0, 0.7), 5.0, 12.0)
		_map.draw_dashed_line(here, to_screen(goal.position()), SurvivalHud.WAY, 2.5, 12.0)
	_label(to_screen(camp), "Camp")
	_label(to_screen(Vector3(world.terrain.river_x(ForestTerrain.FALL_Z), 0.0, ForestTerrain.FALL_Z)), "Waterfall")
	_label(to_screen(Vector3(world.terrain.river_x(ForestTerrain.LAKE_Z), 0.0, ForestTerrain.LAKE_Z)), "Lake")
	for big: bool in [false, true]:                 # guns and gear on top of small things
		for thing in world._loot:
			var is_big: bool = thing.item == _wanted or ItemDb.is_gun(thing.item) or ItemDb.get_item(thing.item).has("wear")
			if thing.active and is_big == big:
				_picture(to_screen(thing.position), thing.item, 18.0 if thing.item == _wanted else (11.0 if big else 7.0) + _zoom)
				if is_big and _zoom >= NAMES_FROM:
					_label(to_screen(thing.position) + Vector2(0, 34), ItemDb.title(thing.item))
	for chest in world.chests:
		if not chest.content.is_empty():
			_picture(to_screen(chest.global_position), "storage_box", 12.0 + _zoom)
			if chest.is_drop:
				_label(to_screen(chest.global_position) + Vector2(0, 30), "Supply drop")
	for drop in world.falling_drops():
		_label(to_screen(drop) + Vector2(0, 14), "Supply drop landing")
		_map.draw_arc(to_screen(drop), 13.0, 0, TAU, 32, Color("ffd34d"), 3.0, true)
	for fire in world.campfires:
		if fire.is_burning():
			_map.draw_circle(to_screen(fire.global_position), 7.0, Color(0, 0, 0, 0.8))
			_map.draw_circle(to_screen(fire.global_position), 5.0, UiKit.EMBER)
	for animal in world.wildlife.animals:
		if not animal.is_dead():
			var radius := 9.0 if animal.kind == _wanted else 6.0
			_map.draw_circle(to_screen(animal.global_position), radius + 2.0, Color(0, 0, 0, 0.8))
			_map.draw_circle(to_screen(animal.global_position), radius, Minimap.ANIMAL[animal.kind])
	for i in world.outposts.size():
		Minimap.draw_skull(_map, to_screen(world.outposts[i]), 9.0)
		_label(to_screen(world.outposts[i]) + Vector2(0, 32), "Enemy camp")
	if world.gate:
		_picture(to_screen(world.gate.global_position), "gate_key", 11.0)
		_label(to_screen(world.gate.global_position) + Vector2(0, 34), "Gate")
	for enemy in world.enemies.enemies:
		if enemy.is_fighting():
			_map.draw_circle(to_screen(enemy.global_position), 7.0, Color(0, 0, 0, 0.8))
			_map.draw_circle(to_screen(enemy.global_position), 5.0, Minimap.ENEMY)
	for id: int in Net.sync.remotes:
		var friend_at := to_screen(Net.sync.remotes[id].global_position)
		_map.draw_circle(friend_at, 8.5, Color(0, 0, 0, 0.8))
		_map.draw_circle(friend_at, 6.5, Net.color_of(id))
		_label(friend_at + Vector2(0, 32), Net.name_of(id))
	if goal:
		SurvivalHud.draw_pin(_map, to_screen(goal.position()), 1.0)
	var turn := Vector2.UP.rotated(-survivor.body.visual.rotation.y).angle()
	for grow: float in [1.35, 1.0]:
		var points := PackedVector2Array()
		for spot: Vector2 in [Vector2(14, 0), Vector2(-9, 10), Vector2(-4, 0), Vector2(-9, -10)]:
			points.append(here + (spot * grow).rotated(turn))
		_map.draw_colored_polygon(points, Color.BLACK if grow > 1.0 else Color.WHITE)


func _picture(at: Vector2, item: String, half: float) -> void:
	if not Rect2(Vector2.ZERO, _map.size).grow(20.0).has_point(at):
		return
	_map.draw_circle(at, half + 1.5, Color("d8d2bc"))
	_map.draw_arc(at, half + 1.5, 0, TAU, 24, SurvivalHud.WAY if item == _wanted else Color("4a3b1c"), 3.0 if item == _wanted else 1.5, true)
	_map.draw_texture_rect(ItemDb.icon(item), Rect2(at - Vector2.ONE * half, Vector2.ONE * half * 2.0), false)


func _label(at: Vector2, text: String) -> void:
	var font := UiKit.body_font()
	var left := at - Vector2(font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x * 0.5, 16)
	_map.draw_string_outline(font, left, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, 5, Color(0, 0, 0, 0.85))
	_map.draw_string(font, left, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, UiKit.BONE)
