class_name GameHud
extends CanvasLayer
## In-game overlay: compass, stage title, touch controls, pause menu.
## Health, hunger and the other survival bars join in Milestones 2 and 3.

@export var stage: ForestStage

var _root: Control
var _overlay: Control            # everything that disappears while paused
var _compass: Compass
var _touch: TouchControls
var _fps: Label
var _hint: Label
var _pause: Control
var _was_captured := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_root = Control.new()
	_root.theme = UiKit.theme()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	_overlay = Control.new()
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_overlay)

	_touch = TouchControls.new()
	_touch.pause_requested.connect(pause)
	_overlay.add_child(_touch)

	_compass = Compass.new()
	_compass.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_compass.offset_left = -190
	_compass.offset_right = 190
	_compass.offset_top = 16
	_compass.offset_bottom = 56
	_overlay.add_child(_compass)

	_fps = UiKit.label("", 16, UiKit.BONE)
	_fps.position = Vector2(18, 12)
	_fps.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	_overlay.add_child(_fps)

	_hint = UiKit.label("", 19, UiKit.BONE)
	_hint.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_hint.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_hint.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_hint.offset_bottom = -34
	_hint.offset_top = -34
	_hint.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	_overlay.add_child(_hint)

	_root.hide()
	stage.built.connect(_on_stage_built)
	GameSettings.changed.connect(_refresh)
	_refresh()


func _refresh() -> void:
	_touch.visible = GameSettings.use_touch_controls()
	_fps.visible = GameSettings.show_fps


func _on_stage_built() -> void:
	_touch.player = stage.player
	_root.show()
	if not GameSettings.use_touch_controls():
		if not OS.has_feature("web"):
			_capture_mouse()
		_hint.text = "Click to look around   ·   WASD move   ·   Shift run   ·   Space jump   ·   Esc pause"
	else:
		_hint.text = ""
	_show_title()


func _show_title() -> void:
	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	box.grow_vertical = Control.GROW_DIRECTION_BOTH
	box.offset_top = -150
	box.offset_bottom = -150
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for entry: Array in [["Danger Forest", 60], ["Explore the valley and find the waterfall", 22]]:
		var line := UiKit.title(entry[0], entry[1]) if entry[1] > 30 else UiKit.label(entry[0], entry[1])
		line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		line.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.75))
		line.add_theme_constant_override("shadow_offset_y", 2)
		box.add_child(line)
	box.modulate.a = 0.0
	_overlay.add_child(box)
	var tween := box.create_tween()
	tween.tween_property(box, "modulate:a", 1.0, 0.9).set_delay(0.6)
	tween.tween_property(box, "modulate:a", 0.0, 1.2).set_delay(3.2)
	tween.tween_callback(box.queue_free)
	var hint_tween := create_tween()
	hint_tween.tween_property(_hint, "modulate:a", 0.0, 1.5).set_delay(11.0)


func _process(_delta: float) -> void:
	if stage.player == null or not _root.visible:
		return
	_compass.heading = -stage.player.camera_rig.yaw
	if _fps.visible:
		_fps.text = "%d fps" % Engine.get_frames_per_second()
	# A browser releases the mouse on Esc by itself, without a key event.
	var captured := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	if _was_captured and not captured and _pause == null and OS.has_feature("web"):
		pause()
	_was_captured = captured


func _unhandled_input(event: InputEvent) -> void:
	if stage.player == null or SceneLoader.is_busy():
		return
	if event.is_action_pressed(&"pause"):
		if _pause == null:
			pause()
		else:
			resume()
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed and _pause == null and event.button_index == MOUSE_BUTTON_LEFT:
		if not GameSettings.use_touch_controls():
			_capture_mouse()


func _notification(what: int) -> void:
	# Switching apps or pressing Android's back button pauses the game.
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_WM_GO_BACK_REQUEST:
		if stage and stage.player and _pause == null:
			pause()


func _capture_mouse() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func pause() -> void:
	if _pause:
		return
	_was_captured = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_touch.release_all()
	get_tree().paused = true
	_overlay.hide()
	_pause = Control.new()
	_pause.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.add_child(_pause)
	var dim := ColorRect.new()
	dim.color = Color(UiKit.INK, 0.72)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pause.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pause.add_child(center)
	var box := VBoxContainer.new()
	box.custom_minimum_size.x = 340
	box.add_theme_constant_override("separation", 12)
	center.add_child(box)
	box.add_child(UiKit.title("Paused", 48))
	var first := UiKit.button("Continue", resume, true)
	box.add_child(first)
	box.add_child(UiKit.button("Settings", func() -> void:
		box.hide()
		var panel := SettingsPanel.new()
		panel.closed.connect(func() -> void:
			box.show()
			first.grab_focus())
		center.add_child(panel)))
	box.add_child(UiKit.button("Return to the camp", func() -> void:
		stage.respawn()
		resume()))
	box.add_child(UiKit.button("Main menu", func() -> void: SceneLoader.go_to(SceneLoader.MAIN_MENU)))
	first.grab_focus.call_deferred()


func resume() -> void:
	if _pause == null:
		return
	GameSettings.save_to_disk()
	_pause.queue_free()
	_pause = null
	_overlay.show()
	get_tree().paused = false
	if not GameSettings.use_touch_controls():
		_capture_mouse()
