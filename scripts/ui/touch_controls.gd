class_name TouchControls
extends Control
## On-screen joystick, look area and buttons. Every finger is tracked on its
## own, so moving, looking and jumping work at the same time.
##
## The joystick presses the same input actions as the keyboard, with strength.

signal pause_requested
signal bag_requested
signal map_requested

const STICK_RADIUS := 82.0
const DEAD_ZONE := 0.14
const RUN_AT := 1.28                 ## Push this far past the ring to run.
const NAMES := {"run": "Run", "sit": "Sit", "lie": "Lie", "jump": "Jump", "aim": "Aim", "reload": "Reload", "light": "Light", "bag": "Bag", "use": "Use", "wall": "Wall"}
const MOVE_ACTIONS: Array[StringName] = [&"move_left", &"move_right", &"move_forward", &"move_back"]

var player: PlayerController
var hud: SurvivalHud                  ## Its belt, quick and pick-up buttons are pressed from here.

var _stick_finger := -1
var _stick_center := Vector2.ZERO
var _stick_offset := Vector2.ZERO
var _look_finger := -1
var _button_fingers: Dictionary[int, String] = {}
var _run_locked := false
var _pinch: Dictionary[int, Vector2] = {}
var _drawn_for: Array = []


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)
	visibility_changed.connect(release_all)


func _margins() -> Vector2:
	# keeps buttons clear of notches and rounded corners
	if not OS.has_feature("mobile"):
		return Vector2(34, 26)
	var safe := DisplayServer.get_display_safe_area()
	var window := Vector2(DisplayServer.window_get_size())
	var to_ui := size.x / maxf(window.x, 1.0)
	var side := maxf(safe.position.x, window.x - safe.end.x) * to_ui
	return Vector2(maxf(34.0, side + 12.0), 26)


func button_rects() -> Dictionary:
	var m := _margins()
	return {
		"attack": Rect2(size.x - m.x - 204, size.y - m.y - 192, 118, 118),
		"attack_left": Rect2(m.x, size.y - m.y - 312, 76, 76),
		"aim": Rect2(size.x - m.x - 78, size.y - m.y - 234, 78, 78),
		"jump": Rect2(size.x - m.x - 78, size.y - m.y - 150, 78, 78),
		"run": Rect2(m.x + 150, size.y - m.y - 290, 84, 84),
		"sit": Rect2(size.x - m.x - 74, size.y - m.y - 66, 74, 74),
		"lie": Rect2(size.x - m.x - 154, size.y - m.y - 66, 74, 74),
		"light": Rect2(size.x - m.x - 210, m.y, 58, 58),
		"wall": Rect2(size.x - m.x - 372, size.y - m.y - 238, 70, 70),
		"reload": Rect2(size.x - m.x - 282, size.y - m.y - 160, 70, 70),
		"use": Rect2(size.x - m.x - 296, size.y - m.y - 254, 84, 84),
		"pause": Rect2(size.x - m.x - 58, m.y, 58, 58),
		"bag": Rect2(size.x - m.x - 134, m.y, 58, 58),
	}


## Buttons that only make sense now.
func _is_shown(button: String) -> bool:
	if player == null:
		return true
	match button:
		"use":                 # things to pick up are in the list instead
			return player.interactor.target != null and player.interactor.target.item == ""
		"aim":
			return player.combat.is_ranged()
		"light":
			return player.survivor.light_on or player.survivor.world.darkness() > 0.3
		"reload":
			return player.combat.is_gun()
		"wall":
			return _walls() > 0
	return true


func _walls() -> int:
	return player.survivor.inventory.count("glow_wall") if player else 0


func stick_home() -> Vector2:
	var m := _margins()
	return Vector2(m.x + STICK_RADIUS + 26, size.y - m.y - STICK_RADIUS - 30)


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or get_tree().paused:
		return
	if event is InputEventScreenTouch:
		var at := _to_local(event.position)
		if event.pressed:
			_press(event.index, at)
		else:
			_release(event.index)
		queue_redraw()
	elif event is InputEventScreenDrag:
		_drag(event.index, _to_local(event.position), event.screen_relative)


func _to_local(at: Vector2) -> Vector2:
	return get_global_transform().affine_inverse() * at


func _press(finger: int, at: Vector2) -> void:
	if hud:
		var on_screen := get_global_transform() * at
		for button in hud.touch_buttons():
			if button.get_global_rect().grow(3).has_point(on_screen):
				button.pressed.emit()
				_button_fingers[finger] = "hud"
				return
		if hud.map_rect().has_point(on_screen):
			map_requested.emit()
			_button_fingers[finger] = "hud"
			return
	var rects := button_rects()
	for button: String in rects:
		if not _is_shown(button):
			continue
		if rects[button].grow(6).has_point(at):
			_button_fingers[finger] = button
			_button_down(button)
			return
	if at.x < size.x * 0.42 and _stick_finger < 0:
		_stick_finger = finger
		_stick_center = at       # the stick appears under the thumb
		_stick_offset = Vector2.ZERO
	elif _look_finger < 0:
		_look_finger = finger
		_pinch = {finger: at}
	else:
		_pinch[finger] = at      # a second finger on the look area zooms


func _drag(finger: int, at: Vector2, relative: Vector2) -> void:
	if finger == _stick_finger:
		_stick_offset = at - _stick_center
		_apply_stick()
		queue_redraw()
	elif _button_fingers.get(finger, "").begins_with("attack"):
		if player:                       # aim with the thumb that holds the trigger
			player.camera_rig.add_look(relative, CameraRig.TOUCH_SPEED)
	elif _pinch.has(finger):
		var before := _pinch_width()
		_pinch[finger] = at
		if _pinch.size() == 2 and player:
			player.camera_rig.add_zoom((before - _pinch_width()) * 0.012)
		elif finger == _look_finger and player:
			player.camera_rig.add_look(relative, CameraRig.TOUCH_SPEED)


func _pinch_width() -> float:
	if _pinch.size() != 2:
		return 0.0
	var points := _pinch.values()
	return points[0].distance_to(points[1])


func _release(finger: int) -> void:
	if finger == _stick_finger:
		_stick_finger = -1
		_stick_offset = Vector2.ZERO
		_run_locked = false                  # letting go always stops
		_apply_stick()
	_pinch.erase(finger)
	if finger == _look_finger:
		_look_finger = _pinch.keys()[0] if not _pinch.is_empty() else -1
	var button: String = _button_fingers.get(finger, "")
	_button_fingers.erase(finger)
	if player and button.begins_with("attack"):
		player.input.attack_held = "attack" in _button_fingers.values() or "attack_left" in _button_fingers.values()
	elif player and button == "use":
		player.input.interact_held = false


func _button_down(button: String) -> void:
	match button:
		"jump":
			if player:
				player.input.queue_jump()
		"run":
			_run_locked = not _run_locked and player != null and player.input.enabled
			_apply_stick()
		"attack", "attack_left":
			if player and player.input.enabled:
				player.input.attack_held = true
		"aim":                               # a tap switches the sights on and off
			if player and player.input.enabled:
				player.input.aim_held = not player.input.aim_held
		"sit":                               # while running this is a slide
			if player:
				player.input.stance_pressed.emit(PlayerController.Stance.CROUCH)
				_stop_run()
		"lie":
			if player:
				player.input.stance_pressed.emit(PlayerController.Stance.PRONE)
				_stop_run()
		"light":
			if player:
				player.input.light_pressed.emit()
		"wall":
			if player:
				player.survivor.quick("wall")
		"reload":
			if player:
				player.survivor.quick("reload")
		"use":
			if player and player.input.enabled:
				player.input.interact_held = true
		"bag":
			bag_requested.emit()
		"pause":
			pause_requested.emit()


func _stop_run() -> void:
	_run_locked = false
	_apply_stick()


func _apply_stick() -> void:
	var raw := _stick_offset / STICK_RADIUS
	if _run_locked and _stick_finger < 0:
		raw = Vector2.UP                     # Run without the stick goes straight ahead
	var value := raw.limit_length(1.0)
	if value.length() < DEAD_ZONE:
		value = Vector2.ZERO
	_set_action(&"move_left", -value.x)
	_set_action(&"move_right", value.x)
	_set_action(&"move_forward", -value.y)
	_set_action(&"move_back", value.y)
	_apply_run(_run_locked or raw.length() > RUN_AT)


func _set_action(action: StringName, strength: float) -> void:
	if strength > 0.0:
		Input.action_press(action, strength)
	elif Input.is_action_pressed(action):
		Input.action_release(action)


func _apply_run(on: bool) -> void:
	if on:
		Input.action_press(&"run")
	elif Input.is_action_pressed(&"run"):
		Input.action_release(&"run")


func release_all() -> void:
	if not is_inside_tree():
		return
	_stick_finger = -1
	_look_finger = -1
	_stick_offset = Vector2.ZERO
	_button_fingers.clear()
	_pinch.clear()
	_run_locked = false
	if player:
		player.input.release_hands()
	for action in MOVE_ACTIONS:
		if Input.is_action_pressed(action):
			Input.action_release(action)
	_apply_run(false)
	queue_redraw()


func _exit_tree() -> void:
	for action in MOVE_ACTIONS + [&"run"]:
		if Input.is_action_pressed(action):
			Input.action_release(action)


func _process(_delta: float) -> void:
	if player == null or not is_visible_in_tree():
		return
	if player.input.aim_held and not player.combat.is_ranged():
		player.input.aim_held = false
	if _run_locked and not player.input.enabled:
		_stop_run()
	var now := [_run_locked, player.interactor.target, player.survivor.held, player.input.aim_held, player.stance, player.survivor.light_on, _is_shown("light"), _walls()]
	if now != _drawn_for:
		_drawn_for = now
		queue_redraw()


func _draw() -> void:
	var active := _stick_finger >= 0
	var center := _stick_center if active else stick_home()
	var strength := 0.62 if active else 0.36
	draw_circle(center, STICK_RADIUS, Color(0, 0, 0, 0.20))
	draw_arc(center, STICK_RADIUS, 0, TAU, 64, Color(UiKit.BONE, strength), 2.5, true)
	var knob := center + _stick_offset.limit_length(STICK_RADIUS)
	draw_circle(knob, 34, Color(UiKit.BONE, strength))
	var pressed := _button_fingers.values()
	var rects := button_rects()
	for button: String in rects:
		if not _is_shown(button):
			continue
		var rect: Rect2 = rects[button]
		var c := rect.get_center()
		var r := rect.size.x * 0.5
		var on: bool = button in pressed or _is_on(button) or (button == "run" and Input.is_action_pressed(&"run")) or (button == "aim" and player != null and player.input.aim_held)
		draw_circle(c, r, Color(UiKit.EMBER, 0.85) if on else Color(0.03, 0.04, 0.03, 0.52))
		draw_arc(c, r - 1.0, 0, TAU, 48, Color(UiKit.BONE, 0.85), 2.5, true)
		var title: String = NAMES.get(button, "")
		if on and button in ["sit", "lie"] and _is_on(button):
			title = "Stand"
		if title == "":
			_draw_icon(button, c, r * 0.40)
			continue
		_draw_icon(button, c - Vector2(0, r * 0.22), r * 0.34)
		var font := UiKit.body_font()
		var at := c + Vector2(-r, r * 0.62)
		draw_string_outline(font, at, title, HORIZONTAL_ALIGNMENT_CENTER, r * 2.0, 15, 4, Color(0, 0, 0, 0.8))
		draw_string(font, at, title, HORIZONTAL_ALIGNMENT_CENTER, r * 2.0, 15, Color.WHITE)


func _is_on(button: String) -> bool:
	if player == null:
		return false
	match button:
		"sit":
			return player.stance == PlayerController.Stance.CROUCH
		"lie":
			return player.stance == PlayerController.Stance.PRONE
		"light":
			return player.survivor.light_on
	return false


func _draw_icon(button: String, c: Vector2, r: float) -> void:
	var color := Color(UiKit.BONE, 0.95)
	match button:
		"jump":
			draw_polyline([c + Vector2(-r, r * 0.25), c + Vector2(0, -r * 0.7), c + Vector2(r, r * 0.25)], color, 5.0, true)
			draw_line(c + Vector2(-r * 0.8, r * 0.95), c + Vector2(r * 0.8, r * 0.95), color, 5.0, true)
		"run":
			var w := r * 0.36                  # a running person
			draw_circle(c + Vector2(r * 0.42, -r * 1.05), r * 0.32, color)
			draw_line(c + Vector2(r * 0.18, -r * 0.6), c + Vector2(-r * 0.12, r * 0.18), color, w * 1.25, true)
			draw_polyline([c + Vector2(-r * 0.75, -r * 0.05), c + Vector2(-r * 0.5, -r * 0.55), c + Vector2(r * 0.15, -r * 0.55), c + Vector2(r * 0.5, -r * 0.1), c + Vector2(r * 0.95, -r * 0.3)], color, w * 0.75, true)
			draw_polyline([c + Vector2(-r * 0.12, r * 0.15), c + Vector2(r * 0.5, r * 0.4), c + Vector2(r * 0.38, r * 1.1)], color, w, true)
			draw_polyline([c + Vector2(-r * 0.12, r * 0.15), c + Vector2(-r * 0.4, r * 0.7), c + Vector2(-r * 1.05, r * 0.75)], color, w, true)
		"sit":                             # a person sitting on one knee
			draw_circle(c + Vector2(-r * 0.05, -r * 0.95), r * 0.34, color)
			draw_line(c + Vector2(-r * 0.1, -r * 0.45), c + Vector2(-r * 0.3, r * 0.4), color, r * 0.42, true)
			draw_polyline([c + Vector2(-r * 0.25, r * 0.4), c + Vector2(r * 0.55, r * 0.15), c + Vector2(r * 0.55, r * 1.0)], color, r * 0.3, true)
			draw_line(c + Vector2(-r * 0.35, r * 0.95), c + Vector2(r * 0.2, r * 0.95), color, r * 0.28, true)
		"lie":                             # a person lying flat
			draw_circle(c + Vector2(r * 0.95, -r * 0.05), r * 0.34, color)
			draw_line(c + Vector2(r * 0.5, r * 0.2), c + Vector2(-r * 0.3, r * 0.32), color, r * 0.44, true)
			draw_line(c + Vector2(-r * 0.3, r * 0.34), c + Vector2(-r * 1.25, r * 0.42), color, r * 0.28, true)
			draw_line(c + Vector2(-r * 1.2, r * 0.85), c + Vector2(r * 1.2, r * 0.85), Color(color, 0.5), 3.0, true)
		"light":
			draw_colored_polygon(PackedVector2Array([c + Vector2(-r * 1.0, -r * 0.24), c + Vector2(-r * 0.1, -r * 0.24), c + Vector2(r * 0.3, -r * 0.5), c + Vector2(r * 0.3, r * 0.5), c + Vector2(-r * 0.1, r * 0.24), c + Vector2(-r * 1.0, r * 0.24)]), color)
			for k in 3:
				draw_line(c + Vector2(r * 0.55, (k - 1) * r * 0.35), c + Vector2(r * 1.1, (k - 1) * r * 0.75), color, 3.0, true)
		"wall":                            # three plates, and how many are left
			for k in 3:
				var tall := r * (1.35 if k == 1 else 1.1)
				draw_rect(Rect2(c + Vector2((k - 1.5) * r * 0.72 + 1.5, r * 0.55 - tall), Vector2(r * 0.72 - 3.0, tall)), Color("6ff0dc"))
			var font := UiKit.title_font()
			draw_string(font, c + Vector2(r * 1.2, r * 0.3), str(_walls()), HORIZONTAL_ALIGNMENT_LEFT, -1, 18, color)
		"attack_left":
			_draw_bullet(c, r)
		"aim":
			draw_arc(c, r * 0.72, 0, TAU, 32, color, 3.5, true)
			for direction: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
				draw_line(c + direction * r * 0.35, c + direction * r * 1.1, color, 3.5, true)
		"reload":
			draw_arc(c, r * 0.8, -PI * 0.35, PI * 1.3, 32, color, 4.0, true)
			var tip := c + Vector2.from_angle(-PI * 0.35) * r * 0.8
			draw_colored_polygon(PackedVector2Array([tip + Vector2(-r * 0.6, -r * 0.25), tip + Vector2(r * 0.25, -r * 0.45), tip + Vector2(r * 0.1, r * 0.45)]), color)
		"attack":
			if player and player.combat.is_gun():
				_draw_bullet(c, r)
				return
			var held := player.survivor.held if player else ""
			if held != "":
				draw_texture_rect(ItemDb.icon(held), Rect2(c - Vector2.ONE * r * 1.6, Vector2.ONE * r * 3.2), false)
			else:                          # a fist
				draw_circle(c, r * 0.8, color)
				for k in 3:
					draw_line(c + Vector2((k - 1) * r * 0.42, -r * 0.7), c + Vector2((k - 1) * r * 0.42, -r * 0.1), Color(0, 0, 0, 0.7), 3.0, true)
		"use":
			for k in 4:                    # an open hand
				draw_line(c + Vector2((k - 1.5) * r * 0.42, r * 0.1), c + Vector2((k - 1.5) * r * 0.46, -r * (0.85 if k in [1, 2] else 0.62)), color, r * 0.3, true)
			draw_circle(c + Vector2(0, r * 0.35), r * 0.68, color)
			draw_line(c + Vector2(r * 0.5, r * 0.4), c + Vector2(r * 1.1, -r * 0.1), color, r * 0.3, true)
		"bag":
			draw_rect(Rect2(c + Vector2(-r * 0.8, -r * 0.45), Vector2(r * 1.6, r * 1.45)), color, false, 4.0)
			draw_arc(c + Vector2(0, -r * 0.45), r * 0.45, PI, TAU, 16, color, 4.0, true)
			draw_line(c + Vector2(-r * 0.8, r * 0.15), c + Vector2(r * 0.8, r * 0.15), color, 4.0)
		"pause":
			for x: float in [-0.42, 0.42]:
				draw_line(c + Vector2(x * r, -r * 0.75), c + Vector2(x * r, r * 0.75), color, 5.0, true)


func _draw_bullet(c: Vector2, r: float) -> void:
	var color := Color(UiKit.BONE, 0.95)
	var turn := Transform2D(PI * 0.25, c)
	var tip := PackedVector2Array()
	for i in 13:
		var a := PI + i * PI / 12.0
		tip.append(turn * Vector2(cos(a) * r * 0.36, -r * 0.18 + sin(a) * r * 0.85))
	draw_colored_polygon(tip, color)
	draw_colored_polygon(turn * PackedVector2Array([Vector2(-r * 0.36, -r * 0.05), Vector2(r * 0.36, -r * 0.05), Vector2(r * 0.36, r * 0.75), Vector2(-r * 0.36, r * 0.75)]), color)
	draw_colored_polygon(turn * PackedVector2Array([Vector2(-r * 0.46, r * 0.85), Vector2(r * 0.46, r * 0.85), Vector2(r * 0.46, r * 1.02), Vector2(-r * 0.46, r * 1.02)]), color)
