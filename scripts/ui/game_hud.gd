class_name GameHud
extends CanvasLayer
## In-game overlay: compass, survival bars, bag, touch controls, pause menu and
## the screen after losing a life.

@export var stage: ForestStage

var _root: Control
var _overlay: Control            # everything that disappears while paused
var _compass: Compass
var _touch: TouchControls
var _fps: Label
var _hint: Label
var _pause: Control
var _survival: SurvivalHud
var _bag: BagPanel
var _big_map: MapPanel
var _down: Control
var _done: Control
var _was_captured := false
var _keys: KeyHints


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
	_touch.bag_requested.connect(func() -> void: open_bag())
	_touch.map_requested.connect(open_map)
	_overlay.add_child(_touch)

	_keys = KeyHints.new()
	_keys.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay.add_child(_keys)

	_survival = SurvivalHud.new()
	_survival.process_mode = Node.PROCESS_MODE_PAUSABLE
	_overlay.add_child(_survival)

	_compass = Compass.new()
	_compass.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_compass.offset_left = -190
	_compass.offset_right = 190
	_compass.offset_top = 16
	_compass.offset_bottom = 56
	_overlay.add_child(_compass)

	_fps = UiKit.label("", 16, UiKit.BONE)
	_fps.position = Vector2(182, 142)
	_fps.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	_overlay.add_child(_fps)

	_hint = UiKit.label("", 19, UiKit.BONE)
	_hint.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_hint.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_hint.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_hint.offset_bottom = -186
	_hint.offset_top = -186
	_hint.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	_overlay.add_child(_hint)

	_root.hide()
	stage.built.connect(_on_stage_built)
	GameSettings.changed.connect(_refresh)
	_refresh()


func _refresh() -> void:
	_touch.visible = GameSettings.use_touch_controls()
	_keys.visible = not _touch.visible
	_fps.visible = GameSettings.show_fps


func _on_stage_built() -> void:
	(GameSettings.get_node("PictureKeeper") as PictureKeeper).watch(stage)
	_touch.player = stage.player
	_touch.hud = _survival
	_keys.player = stage.player
	var survivor := stage.player.survivor
	_survival.follow(survivor)
	survivor.open_requested.connect(open_bag)
	survivor.rested.connect(_fade_through_black)
	stage.player.vitals.collapsed.connect(_on_collapsed)
	stage.world.gate.passed.connect(_on_stage_done)
	survivor.helped_up.connect(_on_helped_up)
	_root.show()
	if not GameSettings.use_touch_controls():
		if not OS.has_feature("web"):
			_capture_mouse()
		_hint.text = "Click to look   ·   WASD move   ·   Shift run   ·   Left mouse shoot   ·   Right mouse aim   ·   R reload   ·   E take   ·   V sit   ·   Z lie down   ·   T light   ·   Tab bag   ·   M map"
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
	for entry: Array in [[Campaign.info()["name"], 60], [Campaign.info()["about"], 22]]:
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
	var goal := _survival.goals.place()
	var to := goal - stage.player.global_position
	if _survival.waypoint:
		goal = _survival.waypoint.position()
		to = goal - stage.player.global_position
	_compass.goal_color = SurvivalHud.WAY if _survival.waypoint else UiKit.EMBER
	_compass.goal = INF if goal == Vector3.INF else -atan2(-to.x, -to.z)
	if _fps.visible:
		_fps.text = "%d fps   %dp" % [Engine.get_frames_per_second(), roundi(minf(get_window().size.x, get_window().size.y) * get_viewport().scaling_3d_scale)]
	# A browser releases the mouse on Esc by itself, without a key event.
	var captured := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	if _was_captured and not captured and _pause == null and _bag == null and _big_map == null and _down == null and _done == null and OS.has_feature("web"):
		pause()
	_was_captured = captured


func _unhandled_input(event: InputEvent) -> void:
	if stage.player == null or SceneLoader.is_busy():
		return
	if _bag:
		if event.is_action_pressed(&"pause") or event.is_action_pressed(&"bag"):
			close_bag()
			get_viewport().set_input_as_handled()
	elif _big_map:
		if event.is_action_pressed(&"pause") or event.is_action_pressed(&"map"):
			close_map()
			get_viewport().set_input_as_handled()
	elif _down or _done:
		pass
	elif event.is_action_pressed(&"map") and _pause == null:
		open_map()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"bag") and _pause == null:
		open_bag()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"pause"):
		if _pause == null:
			pause()
		else:
			resume()
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed and _pause == null and event.button_index == MOUSE_BUTTON_LEFT:
		if not GameSettings.use_touch_controls() and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			_capture_mouse()
			get_viewport().set_input_as_handled()    # this click only takes the mouse


func _notification(what: int) -> void:
	# Switching apps or pressing Android's back button pauses the game.
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_WM_GO_BACK_REQUEST:
		if stage and stage.player and _pause == null:
			pause()


## The world keeps running while the bag is open, as it will in multiplayer.
func open_bag(chest: SupplyChest = null, cooking := false) -> void:
	if _bag or _big_map or _pause or _down or _done or stage.player.vitals.is_down:
		return
	stage.player.input.enabled = false
	_touch.release_all()
	_was_captured = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_overlay.hide()
	_bag = BagPanel.new()
	_bag.survivor = stage.player.survivor
	_bag.chest = chest
	_bag.cooking = cooking
	if cooking:
		_bag.tab = BagPanel.Tab.CRAFT
	_bag.closed.connect(close_bag)
	_root.add_child(_bag)


func close_bag() -> void:
	if _bag == null:
		return
	_bag.queue_free()
	_bag = null
	_overlay.show()
	if not stage.player.vitals.is_down:
		stage.player.input.enabled = true
		if not GameSettings.use_touch_controls():
			_capture_mouse()


func open_map() -> void:
	if _bag or _big_map or _pause or _down or _done or stage.player.vitals.is_down:
		return
	stage.player.input.enabled = false
	_touch.release_all()
	_was_captured = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_overlay.hide()
	_big_map = MapPanel.new()
	_big_map.survivor = stage.player.survivor
	_big_map.hud = _survival
	_big_map.camp = stage.camp_point()
	_big_map.closed.connect(close_map)
	_root.add_child(_big_map)


func close_map() -> void:
	if _big_map == null:
		return
	_big_map.queue_free()
	_big_map = null
	_overlay.show()
	if not stage.player.vitals.is_down:
		stage.player.input.enabled = true
		if not GameSettings.use_touch_controls():
			_capture_mouse()


func _fade_through_black() -> void:
	var black := ColorRect.new()
	black.color = Color(0, 0, 0, 0)
	black.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	black.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(black)
	var tween := black.create_tween()
	tween.tween_property(black, "color:a", 1.0, 0.5)
	tween.tween_property(black, "color:a", 0.0, 0.9).set_delay(0.7)
	tween.tween_callback(black.queue_free)


func _on_collapsed(cause: String) -> void:
	close_bag()
	close_map()
	_touch.release_all()
	_was_captured = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var lives := stage.player.vitals.lives
	_down = Control.new()
	_down.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.add_child(_down)
	var dim := ColorRect.new()
	dim.color = Color(0.10, 0.02, 0.02, 0.72)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_down.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_down.add_child(center)
	var box := VBoxContainer.new()
	box.custom_minimum_size.x = 400
	box.add_theme_constant_override("separation", 14)
	center.add_child(box)
	box.add_child(UiKit.title("You collapsed" if lives > 0 else "You did not survive", 48))
	var why := "The cause was %s. " % cause
	why += "You have %d %s left." % [lives, "life" if lives == 1 else "lives"] if lives > 0 else "All your lives are gone."
	box.add_child(UiKit.label(why, 20, UiKit.MUTED))
	if Net.players.size() > 1:
		var help := UiKit.label("Or wait here: a friend can help you up, and you keep this life.", 20)
		help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(help)
	if lives > 0:
		box.add_child(UiKit.button("Wake up at your tent" if is_instance_valid(stage.world.home) else "Wake up at the camp", wake_up, true))
	else:
		if Net.is_active():                # the others play on
			box.add_child(UiKit.button("Come back with an empty bag", _start_over, true))
		else:
			box.add_child(UiKit.button("Start again", func() -> void: SceneLoader.go_to(SceneLoader.FOREST_STAGE), true))
		box.add_child(UiKit.button("Main menu", _leave))
	_down.modulate.a = 0.0
	_down.create_tween().tween_property(_down, "modulate:a", 1.0, 0.8).set_delay(1.0)


## The survivor walked through the gate.
func _on_stage_done() -> void:
	close_bag()
	close_map()
	_touch.release_all()
	_was_captured = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	stage.player.input.enabled = false
	stage.is_built = false                 # stops the clock
	stage.world.enemies.give_truce(INF)
	Campaign.complete(stage.player.survivor)
	if Net.is_host():
		Net.sync.stage_done()
	if _down:
		_down.queue_free()
		_down = null
	stage.world.play("level", stage.player.global_position, 0.0)
	_overlay.hide()
	_done = Control.new()
	_done.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.add_child(_done)
	var dim := ColorRect.new()
	dim.color = Color(UiKit.INK, 0.78)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_done.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_done.add_child(center)
	var box := VBoxContainer.new()
	box.custom_minimum_size.x = 440
	box.add_theme_constant_override("separation", 14)
	center.add_child(box)
	box.add_child(UiKit.title("Stage %d complete" % (Campaign.stage + 1), 52))
	var time := int(stage.seconds)
	box.add_child(UiKit.label("You got out of the %s in %d:%02d and beat %d enemies." % [Campaign.info()["name"], time / 60, time % 60, stage.world.enemies.kills], 20, UiKit.MUTED))
	var first: Button
	if Campaign.has_next():
		var next: Dictionary = Campaign.STAGES[Campaign.stage + 1]
		box.add_child(UiKit.label("Next: %s. %s. You keep your bag and your weapons." % [next["name"], next["about"]], 20))
		first = UiKit.button("Go on to %s" % next["name"], func() -> void:
			_play_stage(Campaign.stage + 1), true)
	else:
		box.add_child(UiKit.label("This was the last stage so far. More stages are being built.", 20))
		first = UiKit.button("Play this stage again", func() -> void: _play_stage(Campaign.stage), true)
	if Net.is_client():
		first.disabled = true
		first.text = "The host takes everybody along"
	for label: Control in box.get_children():
		if label is Label:
			(label as Label).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(first)
	box.add_child(UiKit.button("Main menu", _leave))
	first.grab_focus.call_deferred()
	_done.modulate.a = 0.0
	_done.create_tween().tween_property(_done, "modulate:a", 1.0, 0.8)


func _play_stage(index: int) -> void:
	if Net.is_host():
		Net.start_stage(index)
	else:
		Campaign.start(index)
		SceneLoader.go_to(SceneLoader.FOREST_STAGE)


func _leave() -> void:
	Net.stop()
	SceneLoader.go_to(SceneLoader.MAIN_MENU)


## A friend helped: up again on the spot, and the life is not lost.
func _on_helped_up(by: String) -> void:
	var survivor := stage.player.survivor
	if not survivor.vitals.is_down:
		return
	survivor.vitals.add_life()
	survivor.stand_up()
	survivor.hidden_left = 4.0
	survivor.notice.emit("%s helped you up" % by, "medkit")
	if _down:
		_down.queue_free()
		_down = null
	if not GameSettings.use_touch_controls():
		_capture_mouse()


## All lives are gone, but the friends play on.
func _start_over() -> void:
	var survivor := stage.player.survivor
	survivor.inventory.slots.clear()
	survivor.mags.clear()
	survivor.inventory.changed.emit()
	survivor.vitals.lives = Vitals.START_LIVES
	survivor.take_start_kit()
	wake_up()


func wake_up() -> void:
	if _down == null or not stage.player.survivor.stand_up():
		return
	_down.queue_free()
	_down = null
	stage.player.survivor.hidden_left = 12.0
	stage.respawn()
	if not GameSettings.use_touch_controls():
		_capture_mouse()


func _capture_mouse() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func pause() -> void:
	if _pause or _down or _done:
		return
	close_bag()
	close_map()
	_was_captured = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_touch.release_all()
	if Net.is_active():
		stage.player.input.enabled = false        # the others play on
	else:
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
	box.add_child(UiKit.title("Paused" if not Net.is_active() else "Room %s" % Net.code, 48))
	if Net.is_active():
		box.add_child(UiKit.label("The game goes on while this is open", 18, UiKit.MUTED))
	if Net.is_host() and Net.players.size() < Net.MAX_PLAYERS:
		var share := UiKit.button("Invite a friend", func() -> void: pass)
		share.pressed.connect(func() -> void: share.text = Net.share_room())
		box.add_child(share)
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
	box.add_child(UiKit.button("Main menu", _leave))
	first.grab_focus.call_deferred()


func resume() -> void:
	if _pause == null:
		return
	GameSettings.save_to_disk()
	_pause.queue_free()
	_pause = null
	_overlay.show()
	get_tree().paused = false
	stage.player.input.enabled = not stage.player.vitals.is_down
	if not GameSettings.use_touch_controls():
		_capture_mouse()
