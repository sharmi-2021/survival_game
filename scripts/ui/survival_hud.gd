class_name SurvivalHud
extends Control
## Bars, hearts, belt, crosshair, prompts, messages and the current goal.

const BAR := Vector2(168, 9)
const SLOT := 60.0
const MARKER_RANGE := 12.0

var stage: ForestStage
var goals := Goals.new()

var _survivor: Survivor
var _belt := HBoxContainer.new()
var _belt_buttons: Array[Button] = []
var _prompt := UiKit.label("", 21)
var _goal := UiKit.label("", 18)
var _messages := VBoxContainer.new()
var _bars := Control.new()
var _center := Control.new()
var _was_busy := false
var _hurt := 0.0
var _hit_mark := 0.0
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

	_goal.position = Vector2(24, 128)
	_goal.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_goal.custom_minimum_size.x = 285
	_shade(_goal)
	add_child(_goal)

	_belt.set_anchors_and_offsets_preset(PRESET_CENTER_BOTTOM)
	_belt.grow_horizontal = GROW_DIRECTION_BOTH
	_belt.grow_vertical = GROW_DIRECTION_BEGIN
	_belt.offset_top = -20
	_belt.offset_bottom = -20
	_belt.add_theme_constant_override("separation", 5)
	_belt.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_belt)
	for i in Survivor.BELT_SLOTS:
		var slot := ItemButton.new()
		slot.custom_minimum_size = Vector2.ONE * SLOT
		slot.focus_mode = FOCUS_NONE
		slot.pressed.connect(func() -> void: _survivor.select_belt(i))
		_belt.add_child(slot)
		_belt_buttons.append(slot)

	_prompt.set_anchors_and_offsets_preset(PRESET_CENTER)
	_prompt.grow_horizontal = GROW_DIRECTION_BOTH
	_prompt.offset_top = 92
	_prompt.offset_bottom = 92
	_shade(_prompt)
	add_child(_prompt)

	_messages.set_anchors_and_offsets_preset(PRESET_CENTER_RIGHT)
	_messages.grow_horizontal = GROW_DIRECTION_BEGIN
	_messages.grow_vertical = GROW_DIRECTION_BOTH
	_messages.offset_left = -26
	_messages.offset_right = -26
	_messages.offset_top = -70
	_messages.offset_bottom = -70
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
	survivor.hit_taken.connect(func(_from: Vector3) -> void: _hurt = 1.0)
	survivor.combat.fired.connect(func(what: String) -> void:
		if what == "hit":
			_hit_mark = 1.0)
	goals.follow(survivor)
	goals.changed.connect(_refresh_goal)
	goals.finished.connect(func(text: String) -> void:
		message("Done: " + text, "")
		survivor.world.play("level", survivor.body.global_position, -8.0))
	_refresh_goal()
	_refresh_belt()


func _refresh_goal() -> void:
	_goal.text = "Goal: " + goals.text()


func _refresh_belt() -> void:
	for i in _belt_buttons.size():
		var id := _survivor.belt[i]
		var button := _belt_buttons[i] as ItemButton
		button.show_item(id, _survivor.inventory.count(id) if id != "" else 0, "" if GameSettings.use_touch_controls() else str(i + 1))
		button.is_chosen = id != "" and id == _survivor.held


func message(text: String, item: String) -> void:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_END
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
	if _messages.get_child_count() > 5:
		_messages.get_child(0).queue_free()
	var tween := row.create_tween()
	tween.tween_property(row, "modulate:a", 0.0, 0.6).set_delay(2.8)
	tween.tween_callback(row.queue_free)


func _process(delta: float) -> void:
	if _survivor == null:
		return
	_hurt = maxf(0.0, _hurt - delta * 1.3)
	_hit_mark = maxf(0.0, _hit_mark - delta * 3.5)
	var interactor := _survivor.body.interactor
	var text := interactor.prompt
	if text != "" and not GameSettings.use_touch_controls():
		text = "E   " + text
	_prompt.text = text
	var v := _survivor.vitals
	var combat := _survivor.combat
	# only redraw when something visible changed
	var now := [int(v.health), int(v.hunger), int(v.thirst), int(v.stamina), snappedf(v.temperature, 0.1), v.lives]
	if now != _shown:
		_shown = now
		_bars.queue_redraw()
	_near_wait -= delta
	if _near_wait <= 0.0:
		_near_wait = 0.25
		_near = _survivor.world.nearby(_survivor.body.global_position, MARKER_RANGE)
	var busy := not _near.is_empty() or _hurt > 0.0 or _hit_mark > 0.0 or combat.is_ranged() or interactor.hold_time > 0.0 or not _survivor.crafting.is_empty()
	if busy or _was_busy:
		_center.queue_redraw()
	_was_busy = busy


func _draw_bars() -> void:
	var v := _survivor.vitals
	var font := UiKit.body_font()
	var at := Vector2(24, 20)
	for i in maxi(Vitals.START_LIVES, v.lives):
		_draw_heart(at + Vector2(11 + i * 28, 9), i < v.lives)
	var cold := v.temperature < 36.0
	var warmth := "%.1f °C" % v.temperature
	_text(font, Vector2(at.x + 118, at.y + 16), warmth, 17, Color("7fc4ea") if cold else UiKit.BONE)
	at.y += 34
	for row: Array in [["Health", v.health, Color("c8453b")], ["Food", v.hunger, UiKit.EMBER], ["Water", v.thirst, Color("4d9fce")], ["Energy", v.stamina, Color("b9b38a")]]:
		var low: bool = row[1] < 25.0
		_text(font, at + Vector2(0, 11), row[0], 15, Color("ff8d7a") if low else UiKit.BONE)
		var bar := Rect2(at + Vector2(56, 2), BAR)
		_bars.draw_rect(bar.grow(1.0), Color(0, 0, 0, 0.45))
		_bars.draw_rect(Rect2(bar.position, Vector2(BAR.x * clampf(row[1] / 100.0, 0.0, 1.0), BAR.y)), row[2])
		at.y += 18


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


func _draw_center() -> void:
	_draw_markers()
	var middle := size * 0.5
	var combat := _survivor.combat
	if combat.is_ranged():
		var spread := lerpf(26.0, 9.0, maxf(combat.aim * 0.7, combat.draw))
		var alpha := lerpf(0.35, 0.95, combat.aim)
		for direction: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
			_center.draw_line(middle + direction * spread, middle + direction * (spread + 9.0), Color(0, 0, 0, alpha * 0.6), 4.0)
			_center.draw_line(middle + direction * spread, middle + direction * (spread + 9.0), Color(UiKit.BONE, alpha), 2.0)
		_center.draw_circle(middle, 1.8, Color(UiKit.BONE, alpha))
		if combat.draw > 0.0:
			_center.draw_arc(middle, 32.0, -PI * 0.5, -PI * 0.5 + TAU * combat.draw, 40, UiKit.EMBER, 3.0, true)
	if _hit_mark > 0.0:
		for direction: Vector2 in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			_center.draw_line(middle + direction * 7.0, middle + direction * 14.0, Color(1, 1, 1, _hit_mark), 2.5, true)
	var interactor := _survivor.body.interactor
	var progress := maxf(interactor.progress(), _survivor.craft_progress())
	if progress > 0.0:
		var at := middle + Vector2(0, 70)
		_center.draw_arc(at, 15.0, 0, TAU, 40, Color(0, 0, 0, 0.5), 6.0, true)
		_center.draw_arc(at, 15.0, -PI * 0.5, -PI * 0.5 + TAU * progress, 40, UiKit.EMBER, 4.0, true)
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
	if camera == null or _survivor.combat.aim > 0.5:
		return
	var to_ui := _center.get_global_transform().affine_inverse()
	var target := _survivor.body.interactor.target
	for thing in _near:
		if not thing.active or camera.is_position_behind(thing.position):
			continue
		var at := to_ui * camera.unproject_position(thing.position + Vector3.UP * 0.35)
		var distance := thing.position.distance_to(_survivor.body.global_position)
		var alpha := clampf((MARKER_RANGE - distance) / 4.0, 0.0, 0.85)
		if thing == target:
			_center.draw_arc(at, 8.0, 0, TAU, 24, Color(0, 0, 0, 0.6), 4.0, true)
			_center.draw_arc(at, 8.0, 0, TAU, 24, UiKit.EMBER, 2.5, true)
		_center.draw_circle(at, 3.6, Color(0, 0, 0, alpha * 0.6))
		_center.draw_circle(at, 2.5, Color(UiKit.BONE, alpha))


func _edge(points: Array, outside: Color, inside: Color) -> void:
	_center.draw_polygon(PackedVector2Array(points), PackedColorArray([outside, outside, inside, inside]))
