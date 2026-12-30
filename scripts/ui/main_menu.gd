extends Control
## Title screen. Entries that belong to a later milestone are shown disabled
## with the milestone that brings them; nothing here pretends to work.

const BACKDROP := "res://assets/textures/menu_backdrop.webp"
const LATER := [
	["Friends list", 5], ["Shop", 5], ["Profile", 5],
]

static var _came_by_link := false

var _menu: VBoxContainer
var _backdrop: TextureRect
var _play: Button
var _music: AudioStreamPlayer
var _time := 0.0


func _ready() -> void:
	theme = UiKit.theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_build_backdrop()
	_build_menu()
	_music = AudioStreamPlayer.new()
	_music.stream = SoundBank.stream("menu_theme", true)
	_music.bus = &"Music"
	add_child(_music)
	_music.play()
	_play.grab_focus.call_deferred()
	if Net.last_problem != "" or Net.is_active():
		_show_rooms.call_deferred()
	elif not _came_by_link:
		_came_by_link = true
		var room := Net.url_value("room")          # a friend's link
		if room.length() == 5 and room.is_valid_int():
			(func() -> void: _show_rooms().join(room)).call_deferred()


## Android's back button: close the open panel, or leave the game from the title.
func _notification(what: int) -> void:
	if what != NOTIFICATION_WM_GO_BACK_REQUEST or _menu == null:
		return
	if _menu.visible:
		get_tree().quit()
	elif not Net.is_active():             # nobody should lose a room by accident
		for panel in find_children("*", "PanelContainer", true, false):
			if panel is SettingsPanel:
				panel.close()                 # also saves
			elif panel is RoomPanel:
				Net.stop()                    # a room may still be opening
				panel.closed.emit()


func _show_rooms() -> RoomPanel:
	_menu.hide()
	var panel := RoomPanel.new()
	panel._status = Net.last_problem
	Net.last_problem = ""
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.add_child(panel)
	add_child(center)
	panel.closed.connect(func() -> void:
		center.queue_free()
		_menu.show()
		_play.grab_focus())
	return panel


func _process(delta: float) -> void:
	_time += delta
	var zoom := 1.045 + 0.025 * sin(_time * 0.07)
	_backdrop.pivot_offset = size * 0.5
	_backdrop.scale = Vector2.ONE * zoom
	_backdrop.position = Vector2(sin(_time * 0.05) * size.x * 0.008, 0.0)


func _build_backdrop() -> void:
	clip_contents = true
	_backdrop = TextureRect.new()
	_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_backdrop.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_backdrop.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	if ResourceLoader.exists(BACKDROP):
		_backdrop.texture = load(BACKDROP)
	add_child(_backdrop)
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.34, 0.72])
	gradient.colors = PackedColorArray([Color(UiKit.INK, 0.92), Color(UiKit.INK, 0.62), Color(UiKit.INK, 0.0)])
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	var shade := TextureRect.new()
	shade.texture = texture
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(shade)


func _build_menu() -> void:
	_menu = VBoxContainer.new()
	_menu.anchor_bottom = 1.0
	_menu.offset_left = 72
	_menu.offset_right = 72 + 420
	_menu.offset_top = 28
	_menu.offset_bottom = -24
	_menu.alignment = BoxContainer.ALIGNMENT_CENTER
	_menu.add_theme_constant_override("separation", 10)
	add_child(_menu)
	var heading := UiKit.title("100 DAYS", 66 if GameSettings.is_mobile() else 92)
	heading.add_theme_constant_override("line_spacing", -20)
	_menu.add_child(heading)
	_menu.add_child(UiKit.title("The Last Survivors", 32))
	var gap := Control.new()
	gap.custom_minimum_size.y = 14
	_menu.add_child(gap)

	for index in range(Campaign.reached, -1, -1):        # the furthest stage first
		var newest := index == Campaign.reached
		var name_: String = Campaign.STAGES[index]["name"]
		var button := UiKit.button(("Continue: %s" if index > 0 else "Play: %s") % name_, func() -> void: _on_play(index), newest)
		_menu.add_child(button)
		if newest:
			_play = button
	_menu.add_child(UiKit.button("Play with friends", func() -> void: _show_rooms()))
	_menu.add_child(UiKit.button("Settings", _on_settings))
	if not OS.has_feature("web") and not OS.has_feature("mobile"):
		_menu.add_child(UiKit.button("Quit", get_tree().quit))

	var note := UiKit.label("Still to come", 17, UiKit.MUTED)
	_menu.add_child(note)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	_menu.add_child(grid)
	for entry: Array in LATER:
		var button := UiKit.button("%s  ·  M%d" % entry, func() -> void: pass)
		button.disabled = true
		button.focus_mode = Control.FOCUS_NONE
		button.custom_minimum_size.y = 42
		button.add_theme_font_size_override("font_size", 17)
		button.tooltip_text = "Arrives with Milestone %d" % entry[1]
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(button)

	var version := UiKit.label("Quiet forest update  ·  v%s" % ProjectSettings.get_setting("application/config/version"), 15, UiKit.MUTED)
	version.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	version.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	version.grow_vertical = Control.GROW_DIRECTION_BEGIN
	version.offset_right = -24
	version.offset_bottom = -16
	version.offset_left = -24
	version.offset_top = -16
	add_child(version)


func _on_play(index: int) -> void:
	Net.stop()
	Campaign.start(index)
	var fade := create_tween()
	fade.tween_property(_music, "volume_db", -40.0, 0.4)
	SceneLoader.go_to(SceneLoader.FOREST_STAGE)


func _on_settings() -> void:
	_menu.hide()
	var panel := SettingsPanel.new()
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.add_child(panel)
	add_child(center)
	panel.closed.connect(func() -> void:
		center.queue_free()
		_menu.show()
		_play.grab_focus())
