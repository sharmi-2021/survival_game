class_name SurvivalHud
extends Control
## Small map, hearts and bars, belt, quick buttons, pick-up list, crosshair,
## prompts, messages and the current goal.

const SLOT := 60.0
const TOUCH_SLOT := 50.0
const GAP := 5
const STRIP := Vector2(400, 42)       ## Health and needs, above the belt.
const MARKER_RANGE := 12.0
const LOOT_MARKER_RANGE := 40.0
const ANIMAL_LABEL_RANGE := 70.0
const PICKUP_RANGE := 2.6
const PICKUP_ROWS := 4
const WAY := Color("4fd0ff")           ## Colour of the chosen destination.
const QUICK: Array[Array] = [["hunger", "G", "canned_food", "Eat"], ["thirst", "H", "flask_clean", "Drink"], ["health", "X", "medkit", "Heal"], ["cook", "C", "campfire", "Cook"], ["wall", "N", "glow_wall", "Wall"]]
const AIM_RED := Color("ff2d22")
const HIT_TIME := 0.9

var stage: ForestStage
var goals := Goals.new()
var waypoint: Waypoint               ## Chosen on the big map, or null.

var _survivor: Survivor
var _belt := HBoxContainer.new()
var _belt_buttons: Array[Button] = []
var _quick_buttons: Array[ItemButton] = []
var _pickups := VBoxContainer.new()
var _pickup_things: Array[Interactable] = []
var _map := Minimap.new()
var _prompt := UiKit.label("", 21)
var _goal := UiKit.label("", 18)
var _messages := VBoxContainer.new()
var _bars := Control.new()
var _center := Control.new()
var _hurt := 0.0
var _hit_mark := 0.0
var _hit_kind := 0                    ## 0 = body, 1 = head, 2 = brought down.
var _wounds: Array[Dictionary] = []  ## Red points where shots went in: at, damage, head, left.
var _hits: Array[Array] = []           ## [from where, seconds left] of the last hits.
var _shown: Array = []
var _near: Array[Interactable] = []
var _near_wait := 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	for layer: Control in [_center, _bars]:
		layer.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
		layer.mouse_filter = MOUSE_FILTER_IGNORE
		add_child(layer)
	_bars.draw.connect(_draw_bars)
	_center.draw.connect(_draw_center)

	_map.position = Vector2(24, 18)
	add_child(_map)
	_goal.position = Vector2(182, 18)
	_goal.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_goal.custom_minimum_size.x = 176
	_shade(_goal)
	add_child(_goal)

	_belt.set_anchors_and_offsets_preset(PRESET_CENTER_BOTTOM)
	_belt.grow_horizontal = GROW_DIRECTION_BOTH
	_belt.grow_vertical = GROW_DIRECTION_BEGIN
	_belt.offset_top = -20
	_belt.offset_bottom = -20
	_belt.add_theme_constant_override("separation", GAP)
	_belt.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_belt)
	for i in Survivor.BELT_SLOTS:
		var slot := ItemButton.new()
		slot.custom_minimum_size = Vector2.ONE * SLOT
		slot.focus_mode = FOCUS_NONE
		slot.pressed.connect(func() -> void: _survivor.select_belt(i))
		_belt.add_child(slot)
		_belt_buttons.append(slot)
	var space := Control.new()
	space.custom_minimum_size.x = 6
	_belt.add_child(space)
	for entry in QUICK:
		var button := ItemButton.new()
		button.focus_mode = FOCUS_NONE
		button.is_quick = true
		button.caption = entry[3]
		button.pressed.connect(func() -> void: _survivor.quick(entry[0]))
		_belt.add_child(button)
		_quick_buttons.append(button)

	_pickups.set_anchors_and_offsets_preset(PRESET_TOP_RIGHT)
	_pickups.grow_horizontal = GROW_DIRECTION_BEGIN
	_pickups.offset_right = -30
	_pickups.offset_left = -30
	_pickups.offset_top = 96
	_pickups.add_theme_constant_override("separation", 4)
	_pickups.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_pickups)
	for i in PICKUP_ROWS:
		var row := PickupRow.new()
		row.hide()
		row.pressed.connect(func() -> void: _take(i))
		_pickups.add_child(row)

	_prompt.set_anchors_and_offsets_preset(PRESET_CENTER)
	_prompt.grow_horizontal = GROW_DIRECTION_BOTH
	_prompt.offset_top = 92
	_prompt.offset_bottom = 92
	_shade(_prompt)
	add_child(_prompt)

	_messages.set_anchors_and_offsets_preset(PRESET_CENTER_TOP)
	_messages.grow_horizontal = GROW_DIRECTION_BOTH
	_messages.offset_top = 66
	_messages.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_messages)


func _shade(label: Label) -> void:
	label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	label.add_theme_constant_override("shadow_offset_y", 1)
	label.mouse_filter = MOUSE_FILTER_IGNORE


func follow(survivor: Survivor) -> void:
	_survivor = survivor
	survivor.notice.connect(message)
	survivor.held_changed.connect(_refresh_belt)
	survivor.hit_taken.connect(func(from: Vector3) -> void:
		_hurt = 1.0
		_hits.append([from, 1.4])
		if _hits.size() > 4:
			_hits.pop_front())
	var cycle := survivor.world.cycle
	if cycle:
		cycle.night_fell.connect(func() -> void:
			message("Night is here. Somebody may walk past. Stay hidden or be ready", "")
			message("Tap the light button, or sleep in a tent" if GameSettings.use_touch_controls() else "Press T for your flashlight, or sleep in a tent", "flashlight"))
		cycle.morning_came.connect(func() -> void: message("Good morning. You made it through the night", ""))
	survivor.combat.hit.connect(_on_hit)
	goals.follow(survivor)
	goals.changed.connect(_refresh_goal)
	goals.finished.connect(func(text: String) -> void:
		message(text, "")
		survivor.world.play("level", survivor.body.global_position, -8.0))
	survivor.inventory.changed.connect(_refresh_belt)
	GameSettings.changed.connect(_apply_layout)
	_refresh_goal()
	_apply_layout()
	_map.follow(survivor)


## Fingers need the edges of the screen, so the belt is smaller on touch screens.
func _apply_layout() -> void:
	var touch := GameSettings.use_touch_controls()
	for button: Button in _belt_buttons + (_quick_buttons as Array):
		button.custom_minimum_size = Vector2.ONE * (TOUCH_SLOT if touch else SLOT)
		# TouchControls presses these itself, because a browser only turns the
		# first finger into a mouse and that one is on the joystick
		button.mouse_filter = MOUSE_FILTER_IGNORE if touch else MOUSE_FILTER_STOP
	for row: Button in _pickups.get_children():
		row.mouse_filter = MOUSE_FILTER_IGNORE if touch else MOUSE_FILTER_STOP
	var room := _belt.get_combined_minimum_size()
	_belt.offset_left = -room.x * 0.5
	_belt.offset_right = room.x * 0.5
	_belt.offset_top = -20.0 - room.y
	_belt.offset_bottom = -20.0
	_refresh_belt()


## Every button a finger can press here.
func touch_buttons() -> Array[Button]:
	var found: Array[Button] = []
	for button: Button in _belt_buttons + (_quick_buttons as Array) + _pickups.get_children():
		if button.is_visible_in_tree():
			found.append(button)
	return found


func _refresh_goal() -> void:
	_goal.text = "Goal: " + goals.text()


func _refresh_belt() -> void:
	for i in _belt_buttons.size():
		var id := _survivor.belt[i]
		var button := _belt_buttons[i] as ItemButton
		button.show_item(id, _survivor.inventory.count(id) if id != "" else 0, "" if GameSettings.use_touch_controls() else str(i + 1))
		button.is_chosen = id != "" and id == _survivor.held
	for i in QUICK.size():
		var what: String = QUICK[i][0]
		var id := ("campfire" if _survivor.inventory.count("raw_meat") == 0 else "cooked_meat") if what == "cook" else ("glow_wall" if _survivor.inventory.count("glow_wall") > 0 else "") if what == "wall" else _survivor.best_for(what)
		var button := _quick_buttons[i]
		button.show_item(id if id != "" else String(QUICK[i][2]), _survivor.inventory.count(id) if id != "" and what != "cook" else 0,
			"" if GameSettings.use_touch_controls() else String(QUICK[i][1]))
		button.modulate.a = 1.0 if id != "" else 0.45
		button.visible = what != "wall" or not GameSettings.use_touch_controls()      # touch has a bigger one


## Things within reach that can be taken with one tap.
func _refresh_pickups() -> void:
	_pickup_things.clear()
	if GameSettings.use_touch_controls():
		var at := _survivor.body.global_position
		for thing in _near:
			if thing.item != "" and thing.active and thing.position.distance_to(at) < PICKUP_RANGE:
				_pickup_things.append(thing)
		_pickup_things.sort_custom(func(a: Interactable, b: Interactable) -> bool:
			return a.loot and not b.loot if a.loot != b.loot else a.position.distance_squared_to(at) < b.position.distance_squared_to(at))
	for i in PICKUP_ROWS:
		var row := _pickups.get_child(i) as PickupRow
		row.visible = i < _pickup_things.size()
		if row.visible:
			row.show_thing(_pickup_things[i])


func _take(index: int) -> void:
	if index < _pickup_things.size() and _pickup_things[index].active:
		_pickup_things[index].use.call(_survivor)
		_near_wait = 0.0


func set_waypoint(way: Waypoint) -> void:
	waypoint = way


func map_picture() -> Texture2D:
	return _map.picture


func map_rect() -> Rect2:
	return _map.get_global_rect()


func _update_waypoint() -> void:
	if waypoint == null:
		_map.way = Vector3.INF
		return
	if waypoint.is_gone():
		waypoint = null
	elif waypoint.is_reached(_survivor.body.global_position):
		message("You are there: " + waypoint.title, waypoint.icon)
		waypoint = null
	_map.way = waypoint.position() if waypoint else Vector3.INF


func message(text: String, item: String) -> void:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.mouse_filter = MOUSE_FILTER_IGNORE
	var label := UiKit.label(text, 19)
	_shade(label)
	row.add_child(label)
	if item != "":
		var picture := TextureRect.new()
		picture.texture = ItemDb.icon(item)
		picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		picture.custom_minimum_size = Vector2(34, 34)
		picture.mouse_filter = MOUSE_FILTER_IGNORE
		row.add_child(picture)
	_messages.add_child(row)
	if _messages.get_child_count() > 4:
		_messages.get_child(0).queue_free()
	var tween := row.create_tween()
	tween.tween_property(row, "modulate:a", 0.0, 0.6).set_delay(2.8)
	tween.tween_callback(row.queue_free)


func _process(delta: float) -> void:
	if _survivor == null:
		return
	_hurt = maxf(0.0, _hurt - delta * 1.3)
	_goal.text = "Goal: " + goals.text()
	var stage_goal := goals.destination()
	if goals.is_learning() and stage_goal != Vector3.INF:
		_goal.text += "\nThen: gate key, %d m" % roundi(_flat_distance(stage_goal))
	for hit in _hits:
		hit[1] -= delta
	_hits = _hits.filter(func(hit: Array) -> bool: return hit[1] > 0.0)
	_hit_mark = maxf(0.0, _hit_mark - delta * (1.8 if _hit_kind == 2 else 3.0))
	for wound in _wounds:
		wound["left"] -= delta
	while not _wounds.is_empty() and _wounds[0]["left"] <= 0.0:
		_wounds.pop_front()
	var interactor := _survivor.body.interactor
	var text := interactor.prompt
	if text != "" and not GameSettings.use_touch_controls():
		text = "E   " + text
	_prompt.text = text
	var v := _survivor.vitals
	var combat := _survivor.combat
	# only redraw when something visible changed
	var now := [int(v.health), int(v.hunger), int(v.thirst), int(v.stamina), snappedf(v.temperature, 0.1), v.lives, combat.loaded(), combat.ammo(), _survivor.worn.hash(), size, _clock()]
	if now != _shown:
		_shown = now
		_bars.queue_redraw()
	_near_wait -= delta
	if _near_wait <= 0.0:
		_near_wait = 0.2
		_near = _survivor.world.nearby(_survivor.body.global_position, MARKER_RANGE)
		for thing in _survivor.world.loot_near(_survivor.body.global_position, LOOT_MARKER_RANGE):
			if not thing in _near:
				_near.append(thing)
		_refresh_pickups()
	_center.queue_redraw()
	var place := goals.place()
	_map.goal = place
	_update_waypoint()
	_prompt.visible = not (GameSettings.use_touch_controls() and interactor.target and interactor.target.item != "")


func _clock() -> String:
	var cycle := _survivor.world.cycle
	if cycle == null:
		return ""
	var names: Array = ["", "Cloudy", "Snow", "Snowstorm", "Fog"] if cycle.snow > 0.5 else ["", "Cloudy", "Rain", "Storm", "Fog"]
	return ("%s  %s" % [cycle.clock_text(), names[cycle.weather]]).strip_edges()


func _draw_bars() -> void:
	var v := _survivor.vitals
	var font := UiKit.body_font()
	var slot := TOUCH_SLOT if GameSettings.use_touch_controls() else SLOT
	var at := Vector2((size.x - STRIP.x) * 0.5, size.y - 20.0 - slot - STRIP.y - 8.0)
	for i in maxi(Vitals.START_LIVES, v.lives):
		_draw_heart(at + Vector2(11 + i * 27, 9), i < v.lives)
	var health := Rect2(at + Vector2(88, 2), Vector2(STRIP.x - 88, 15))
	_bar(health, v.health, Color("c8453b") if v.health < 30.0 else Color("e8e2d2"))
	var text := "%d" % ceili(v.health)
	_bars.draw_string(font, health.position + Vector2(8, 12.5), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0, 0, 0, 0.85) if v.health >= 30.0 else UiKit.BONE)
	var width := (STRIP.x - 12.0) / 3.0
	for i in 3:
		var row: Array = [["Food", v.hunger, UiKit.EMBER], ["Water", v.thirst, Color("4d9fce")], ["Energy", v.stamina, Color("b9b38a")]][i]
		var x := at.x + i * (width + 6.0)
		_text(font, Vector2(x, at.y + 35), row[0], 14, Color("ff8d7a") if row[1] < 25.0 else UiKit.BONE)
		_bar(Rect2(x + 46, at.y + 25, width - 46, 10), row[1], row[2])
	if v.temperature < 36.0:
		_text(font, Vector2(182, 122), "Cold: %.1f °C. Find a fire" % v.temperature, 16, Color("7fc4ea"))
	_text(font, Vector2(size.x * 0.5 + 164, 37), _clock(), 17, Color("a9c1ff") if _survivor.world.is_night() else UiKit.BONE)
	var combat := _survivor.combat
	if combat.is_ranged():
		var big := str(combat.loaded()) if combat.is_gun() else str(combat.ammo())
		var small := " / %d" % combat.reserve() if combat.is_gun() else ""
		var title := UiKit.title_font()
		var w1 := title.get_string_size(big, HORIZONTAL_ALIGNMENT_LEFT, -1, 30).x
		var w2 := font.get_string_size(small, HORIZONTAL_ALIGNMENT_LEFT, -1, 19).x
		var x := (size.x - w1 - w2) * 0.5
		_text(title, Vector2(x, at.y - 10), big, 30, Color("ff8d7a") if combat.is_gun() and combat.loaded() <= int(combat.item()["mag"]) / 5 else UiKit.BONE)
		_text(font, Vector2(x + w1, at.y - 10), small, 19, UiKit.BONE)
	var icon := Vector2(24, 18 + Minimap.RADIUS * 2.0 + 10)
	for id: String in _survivor.worn.values():
		_bars.draw_rect(Rect2(icon, Vector2.ONE * 34), Color(0, 0, 0, 0.4))
		_bars.draw_texture_rect(ItemDb.icon(id), Rect2(icon + Vector2.ONE * 3, Vector2.ONE * 28), false)
		icon.x += 38


func _bar(rect: Rect2, value: float, color: Color) -> void:
	_bars.draw_rect(rect.grow(1.0), Color(0, 0, 0, 0.5))
	_bars.draw_rect(Rect2(rect.position, Vector2(rect.size.x * clampf(value / 100.0, 0.0, 1.0), rect.size.y)), color)


func _text(font: Font, at: Vector2, text: String, font_size: int, color: Color) -> void:
	_bars.draw_string(font, at + Vector2(1, 1), text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color(0, 0, 0, 0.8))
	_bars.draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)


func _draw_heart(at: Vector2, full: bool) -> void:
	var points := PackedVector2Array()
	for i in 24:
		var t := i * TAU / 24.0
		points.append(at + Vector2(16.0 * pow(sin(t), 3.0), -(13.0 * cos(t) - 5.0 * cos(2.0 * t) - 2.0 * cos(3.0 * t) - cos(4.0 * t))) * 0.66)
	_bars.draw_colored_polygon(points, Color("d13f3f") if full else Color(0, 0, 0, 0.4))
	points.append(points[0])
	_bars.draw_polyline(points, Color(UiKit.BONE, 0.85 if full else 0.45), 1.5, true)


func _on_hit(at: Vector3, damage: float, head: bool, down: bool) -> void:
	_hit_mark = 1.0
	_hit_kind = 2 if down else 1 if head else 0
	_wounds.append({"at": at, "damage": roundi(damage), "head": head, "left": HIT_TIME, "side": randf_range(-14.0, 14.0)})
	if _wounds.size() > 12:
		_wounds.pop_front()


## A red point where every shot went in, and how much it hurt.
func _draw_wounds() -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var to_ui := _center.get_global_transform().affine_inverse()
	var font := UiKit.title_font()
	for wound in _wounds:
		if camera.is_position_behind(wound["at"]):
			continue
		var share: float = wound["left"] / HIT_TIME
		var alpha := minf(1.0, share * 2.0)
		var at := to_ui * camera.unproject_position(wound["at"])
		_center.draw_circle(at, 7.0 + 9.0 * (1.0 - share), Color(AIM_RED, 0.30 * alpha))
		_center.draw_circle(at, 4.6, Color(0, 0, 0, 0.6 * alpha))
		_center.draw_circle(at, 3.4, Color(AIM_RED, alpha))
		var number := at + Vector2(16.0 + wound["side"], -14.0 - 34.0 * (1.0 - share))
		var big := 30 if wound["head"] else 23
		_center.draw_string_outline(font, number, str(wound["damage"]), HORIZONTAL_ALIGNMENT_LEFT, -1, big, 6, Color(0, 0, 0, 0.85 * alpha))
		_center.draw_string(font, number, str(wound["damage"]), HORIZONTAL_ALIGNMENT_LEFT, -1, big, Color(Color("ffd34d") if wound["head"] else Color("ff6a5e"), alpha))


func _draw_center() -> void:
	_draw_markers()
	_draw_wounds()
	var middle := size * 0.5
	var combat := _survivor.combat
	if combat.is_scoped():
		_draw_scope(middle)
	elif combat.is_ranged():
		var spread := lerpf(26.0, 9.0, maxf(combat.aim * 0.7, combat.draw))
		if combat.is_gun():                    # as wide as the shots really stray
			spread = maxf(5.0, combat.spread() / deg_to_rad(get_viewport().get_camera_3d().fov) * size.y)
		var red := combat.target_in_sight > 0
		var alpha := 1.0 if red else lerpf(0.35, 0.95, combat.aim)
		var color := AIM_RED if red else Color(UiKit.BONE, alpha)
		for direction: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
			_center.draw_line(middle + direction * spread, middle + direction * (spread + 9.0), Color(0, 0, 0, alpha * 0.6), 4.0)
			_center.draw_line(middle + direction * spread, middle + direction * (spread + 9.0), color, 3.0 if red else 2.0)
		if red:                                # a shot would hit now
			_center.draw_circle(middle, 5.0, Color(0, 0, 0, 0.55))
			_center.draw_circle(middle, 3.6, AIM_RED)
			if combat.target_in_sight == 2:
				_center.draw_arc(middle, 9.0, 0, TAU, 28, AIM_RED, 2.0, true)
		else:
			_center.draw_circle(middle, 1.8, color)
		if combat.draw > 0.0:
			_center.draw_arc(middle, 32.0, -PI * 0.5, -PI * 0.5 + TAU * combat.draw, 40, UiKit.EMBER, 3.0, true)
	if _hit_mark > 0.0:
		for direction: Vector2 in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			var long := [15.0, 17.0, 22.0][_hit_kind] as float
			_center.draw_line(middle + direction * 7.0, middle + direction * long, Color(0, 0, 0, _hit_mark * 0.6), 5.5, true)
			_center.draw_line(middle + direction * 7.0, middle + direction * long, Color(AIM_RED, _hit_mark), 3.0 if _hit_kind < 2 else 4.5, true)
	var interactor := _survivor.body.interactor
	var progress := maxf(maxf(interactor.progress(), _survivor.craft_progress()), combat.reload_progress())
	if progress > 0.0:
		var at := middle + Vector2(0, 70)
		_center.draw_arc(at, 15.0, 0, TAU, 40, Color(0, 0, 0, 0.5), 6.0, true)
		_center.draw_arc(at, 15.0, -PI * 0.5, -PI * 0.5 + TAU * progress, 40, UiKit.EMBER, 4.0, true)
	_draw_gate()
	var yaw := _survivor.body.camera_rig.yaw
	for hit in _hits:                        # a red arc shows where a shot came from
		var to: Vector3 = hit[0] - _survivor.body.global_position
		var angle := Vector2(to.x, to.z).rotated(yaw).angle()
		_center.draw_arc(middle, 96.0, angle - 0.32, angle + 0.32, 20, Color(0.95, 0.12, 0.08, clampf(hit[1], 0.0, 0.9)), 9.0, true)
	if _hurt > 0.0:
		var red := Color(0.6, 0.03, 0.02, 0.5 * _hurt)
		var clear := Color(red, 0.0)
		var w := size.x * 0.22
		var h := size.y * 0.28
		_edge([Vector2.ZERO, Vector2(size.x, 0), Vector2(size.x, h), Vector2(0, h)], red, clear)
		_edge([Vector2(0, size.y), size, Vector2(size.x, size.y - h), Vector2(0, size.y - h)], red, clear)
		_edge([Vector2.ZERO, Vector2(0, size.y), Vector2(w, size.y), Vector2(w, 0)], red, clear)
		_edge([Vector2(size.x, 0), size, Vector2(size.x - w, size.y), Vector2(size.x - w, 0)], red, clear)


## Small dots over things you can take or open, a ring on the one in reach.
func _draw_markers() -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var to_ui := _center.get_global_transform().affine_inverse()
	_draw_animals(camera, to_ui)
	_draw_enemies(camera, to_ui)
	_draw_friends(camera, to_ui)
	_draw_waypoint(camera, to_ui)
	if _survivor.combat.aim > 0.5:
		return
	var target := _survivor.body.interactor.target
	for thing in _near:
		if not thing.active or camera.is_position_behind(thing.position):
			continue
		var at := to_ui * camera.unproject_position(thing.position + Vector3.UP * 0.35)
		var distance := thing.position.distance_to(_survivor.body.global_position)
		var reach := LOOT_MARKER_RANGE if thing.loot else MARKER_RANGE
		var alpha := clampf((reach - distance) / 4.0, 0.0, 0.85)
		if thing == target:
			_center.draw_arc(at, 8.0, 0, TAU, 24, Color(0, 0, 0, 0.6), 4.0, true)
			_center.draw_arc(at, 8.0, 0, TAU, 24, UiKit.EMBER, 2.5, true)
		if thing.loot:
			_center.draw_circle(at, 13.0, Color(0, 0, 0, alpha * 0.45))
			_center.draw_arc(at, 13.0, 0, TAU, 28, Color("ffe27a", alpha), 1.5, true)
			_center.draw_texture_rect(ItemDb.icon(thing.item), Rect2(at - Vector2.ONE * 10.0, Vector2.ONE * 20.0), false, Color(1, 1, 1, alpha))
			continue
		_center.draw_circle(at, 3.6, Color(0, 0, 0, alpha * 0.6))
		_center.draw_circle(at, 2.5, Color(UiKit.BONE, alpha))


## Name and distance over the closest animals, also behind bushes.
func _draw_animals(camera: Camera3D, to_ui: Transform2D) -> void:
	var font := UiKit.body_font()
	var here := _survivor.body.global_position
	for animal in _survivor.world.wildlife.animals:
		var distance := animal.global_position.distance_to(here)
		if animal.is_dead() or distance > ANIMAL_LABEL_RANGE or camera.is_position_behind(animal.global_position):
			continue
		var top := animal.global_position + Vector3.UP * (float(animal.info()["height"]) + 0.55)
		var at := to_ui * camera.unproject_position(top)
		if not Rect2(Vector2.ZERO, size).grow(60.0).has_point(at):
			continue
		var alpha := clampf((ANIMAL_LABEL_RANGE - distance) / 15.0, 0.0, 0.95)
		var color := Color(Minimap.ANIMAL[animal.kind], alpha)
		for grow: float in [2.0, 0.0]:
			_center.draw_colored_polygon(PackedVector2Array([at + Vector2(-5 - grow, -7 - grow), at + Vector2(5 + grow, -7 - grow), at + Vector2(0, grow * 1.3)]), Color(0, 0, 0, alpha * 0.7) if grow > 0.0 else color)
		var text := "%s %d m" % [animal.kind.capitalize(), roundi(distance)]
		var left := at + Vector2(-font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x * 0.5, -13)
		_center.draw_string_outline(font, left, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, 4, Color(0, 0, 0, alpha * 0.8))
		_center.draw_string(font, left, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, color)


## Countdown while the gate opens, and the commander's health.
func _draw_gate() -> void:
	var gate := _survivor.world.gate
	var opening := gate != null and gate.state == Gate.State.OPENING
	_messages.offset_top = 128 if opening else 66
	if not opening:
		return
	var title := UiKit.title_font()
	var text := gate.status()
	var at := Vector2((size.x - title.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 26).x) * 0.5, 92)
	_center.draw_string_outline(title, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 26, 6, Color(0, 0, 0, 0.8))
	_center.draw_string(title, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 26, Color("ffcf8a"))
	var share := clampf(gate.progress / Gate.OPEN_SECONDS, 0.0, 1.0)
	var color := UiKit.EMBER
	if is_instance_valid(gate.commander) and not gate.commander.is_dead():
		share = gate.commander.health / float(Enemy.KINDS["commander"]["health"])
		color = Color("c8453b")
	var bar := Rect2(size.x * 0.5 - 150, 104, 300, 8)
	_center.draw_rect(bar.grow(1.5), Color(0, 0, 0, 0.6))
	_center.draw_rect(Rect2(bar.position, Vector2(bar.size.x * share, bar.size.y)), color)


## Name, health and distance over every friend, also through trees.
func _draw_friends(camera: Camera3D, to_ui: Transform2D) -> void:
	var font := UiKit.body_font()
	if Net.is_client() and Net.sync.silent > WorldSync.LOST_AFTER:
		var text := "Waiting for the host's device"
		var left := Vector2((size.x - font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 21).x) * 0.5, size.y * 0.34)
		_center.draw_string_outline(font, left, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 21, 6, Color(0, 0, 0, 0.85))
		_center.draw_string(font, left, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 21, Color("ffcf8a"))
	for id: int in Net.sync.remotes:
		var friend := Net.sync.remotes[id]
		if camera.is_position_behind(friend.global_position):
			continue
		var at := to_ui * camera.unproject_position(friend.global_position + Vector3.UP * (friend.eye_height() + 0.62))
		var color := Net.color_of(id)
		var text := Net.name_of(id)
		var distance := friend.global_position.distance_to(_survivor.body.global_position)
		if friend.vitals.is_down:
			text += " needs help"
			color = Color("ff5a4d")
		if distance > 12.0:
			text += "  %d m" % roundi(distance)
		var left := at + Vector2(-font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x * 0.5, -10)
		_center.draw_string_outline(font, left, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, 5, Color(0, 0, 0, 0.85))
		_center.draw_string(font, left, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, color)
		_center.draw_rect(Rect2(at + Vector2(-25, -5), Vector2(50, 6)), Color(0, 0, 0, 0.7))
		_center.draw_rect(Rect2(at + Vector2(-24, -4), Vector2(48 * friend.vitals.health / 100.0, 4)), color)


## A red mark over enemies that are attacking.
func _draw_enemies(camera: Camera3D, to_ui: Transform2D) -> void:
	var font := UiKit.body_font()
	for enemy in _survivor.world.enemies.enemies:
		if not enemy.is_fighting() or camera.is_position_behind(enemy.global_position):
			continue
		var at := to_ui * camera.unproject_position(enemy.global_position + Vector3.UP * (float(enemy.info()["height"]) + 0.95))
		var text := "%s %d m" % [enemy.title(), roundi(enemy.global_position.distance_to(_survivor.body.global_position))]
		var left := at + Vector2(-font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x * 0.5, -9)
		_center.draw_string_outline(font, left, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, 4, Color(0, 0, 0, 0.8))
		_center.draw_string(font, left, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color("ff5a4d"))
		var share := enemy.health / float(Enemy.KINDS[enemy.kind]["health"])
		_center.draw_rect(Rect2(at + Vector2(-23, -4), Vector2(46, 6)), Color(0, 0, 0, 0.7))
		_center.draw_rect(Rect2(at + Vector2(-22, -3), Vector2(44 * share, 4)), Color("ff5a4d"))


func _flat_distance(to: Vector3) -> float:
	var here := _survivor.body.global_position
	return Vector2(to.x - here.x, to.z - here.z).length()


## The chosen destination in the forest, or else the next place of the stage.
func _draw_waypoint(camera: Camera3D, to_ui: Transform2D) -> void:
	if waypoint:
		_draw_way(camera, to_ui, waypoint.position(), waypoint.title, WAY)
		return
	var there := goals.destination()
	if there != Vector3.INF and _flat_distance(there) > 6.0:
		_draw_way(camera, to_ui, there, goals.destination_name(), UiKit.EMBER)


## A pin at `place`, or an arrow at the edge of the screen.
func _draw_way(camera: Camera3D, to_ui: Transform2D, place: Vector3, title: String, color: Color) -> void:
	var there := place + Vector3.UP * 1.9
	var at := to_ui * camera.unproject_position(there)
	var room := Rect2(Vector2(230, 120), size - Vector2(500, 330))
	var middle := size * 0.5
	if camera.is_position_behind(there) or not Rect2(Vector2(60, 90), size - Vector2(120, 260)).has_point(at):
		var local := camera.global_transform.affine_inverse() * there
		var way := Vector2(local.x, -local.y * 0.4)
		if local.z > 0.0:                       # behind: always point left or right
			way = Vector2(signf(local.x) if local.x != 0.0 else 1.0, 0.25)
		way = way.normalized()
		var reach := minf(room.size.x * 0.5 / maxf(absf(way.x), 0.01), room.size.y * 0.5 / maxf(absf(way.y), 0.01))
		at = middle + way * reach
		var tip := at + way * 30.0
		var wing := way.orthogonal() * 9.0
		_center.draw_colored_polygon(PackedVector2Array([tip, at + way * 16.0 + wing, at + way * 16.0 - wing]), color)
	draw_pin(_center, at, 1.0, color)
	var font := UiKit.body_font()
	var text := "%s  %d m" % [title, roundi(_flat_distance(place))]
	var left := at + Vector2(-font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x * 0.5, 20)
	_center.draw_string_outline(font, left, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, 5, Color(0, 0, 0, 0.85))
	_center.draw_string(font, left, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color.WHITE)


## A map pin with its point at `at`.
static func draw_pin(on: CanvasItem, at: Vector2, scale_: float, fill := WAY) -> void:
	for grow: float in [2.0, 0.0]:
		var color := Color(0, 0, 0, 0.8) if grow > 0.0 else fill
		on.draw_circle(at + Vector2(0, -19) * scale_, 9.0 * scale_ + grow, color)
		on.draw_colored_polygon(PackedVector2Array([at + Vector2(0, grow * 1.6), at + Vector2(-7.5 * scale_ - grow, -14 * scale_), at + Vector2(7.5 * scale_ + grow, -14 * scale_)]), color)
	on.draw_circle(at + Vector2(0, -19) * scale_, 3.6 * scale_, Color(0, 0, 0, 0.8))


func _draw_scope(middle: Vector2) -> void:
	var radius := size.y * 0.43
	var black := Color(0.01, 0.012, 0.012)
	_center.draw_arc(middle, radius + size.x, 0, TAU, 96, black, size.x * 2.0)
	_center.draw_arc(middle, radius, 0, TAU, 96, Color(0, 0, 0, 0.6), 10.0, true)
	for direction: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
		_center.draw_line(middle + direction * 7.0, middle + direction * radius, Color(0, 0, 0, 0.85), 1.5, true)
		_center.draw_line(middle + direction * radius * 0.45, middle + direction * radius, Color(0, 0, 0, 0.9), 4.0, true)
	for k in range(1, 4):
		_center.draw_line(middle + Vector2(-6, k * radius * 0.11), middle + Vector2(6, k * radius * 0.11), Color(0, 0, 0, 0.85), 1.5, true)
	var hot := _survivor.combat.target_in_sight > 0
	_center.draw_circle(middle, 4.0 if hot else 2.0, AIM_RED if hot else Color(0, 0, 0, 0.85))


func _edge(points: Array, outside: Color, inside: Color) -> void:
	_center.draw_polygon(PackedVector2Array(points), PackedColorArray([outside, outside, inside, inside]))
