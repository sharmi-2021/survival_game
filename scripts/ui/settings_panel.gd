class_name SettingsPanel
extends PanelContainer
## Options screen, shared by the main menu and the pause menu.

signal closed

var _rows: VBoxContainer


func _init() -> void:
	theme = UiKit.theme()
	add_theme_stylebox_override("panel", UiKit.box(UiKit.PANEL, UiKit.LINE, 1, 20))
	custom_minimum_size = Vector2(600, 0)


func _ready() -> void:
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 14)
	add_child(outer)
	outer.add_child(UiKit.title("Settings", 34))
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 410)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	outer.add_child(scroll)
	_rows = VBoxContainer.new()
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rows.add_theme_constant_override("separation", 12)
	scroll.add_child(_rows)

	_choice("Graphics quality", ["Low", "Medium", "High"], GameSettings.quality, func(i: int) -> void: GameSettings.quality = i)
	_choice("Sharpness", ["Automatic", "Smooth", "HD", "Full HD"], GameSettings.picture, func(i: int) -> void: GameSettings.picture = i)
	_toggle("Show frame rate", GameSettings.show_fps, func(on: bool) -> void: GameSettings.show_fps = on)
	_choice("Touch controls", ["Automatic", "Always on", "Off"], GameSettings.touch_mode, func(i: int) -> void: GameSettings.touch_mode = i)
	_slider("Look sensitivity", 0.2, 3.0, GameSettings.look_sensitivity, func(v: float) -> void: GameSettings.look_sensitivity = v)
	_toggle("Invert vertical look", GameSettings.invert_y, func(on: bool) -> void: GameSettings.invert_y = on)
	var names := {"Master": "Overall volume", "Music": "Music", "Effects": "Effects", "Ambience": "Nature sounds"}
	for bus in GameSettings.BUSES:
		_slider(names[bus], 0.0, 1.0, GameSettings.volumes[bus], func(v: float) -> void: GameSettings.volumes[bus] = v)
	_rows.add_child(UiKit.title("Controls", 24))
	var help := UiKit.label(
		"Keyboard: WASD or arrows to move, Shift to run, Space to jump, mouse to look, wheel to zoom, Esc to pause.\n" +
		"Gamepad: left stick to move, right stick to look, B or left stick press to run, A to jump, Start to pause.\n" +
		"Touch: left thumb to move, drag on the right to look, pinch on the right to zoom.", 17, UiKit.MUTED)
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_rows.add_child(help)

	var done := UiKit.button("Done", close, true)
	outer.add_child(done)
	done.grab_focus.call_deferred()


func close() -> void:
	GameSettings.save_to_disk()
	closed.emit()
	queue_free()


func _row(text: String, control: Control) -> void:
	var row := HBoxContainer.new()
	row.custom_minimum_size = Vector2(0, 44)
	var name_label := UiKit.label(text)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(name_label)
	control.custom_minimum_size.x = 250
	control.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(control)
	_rows.add_child(row)


func _choice(text: String, options: Array[String], selected: int, on_change: Callable) -> void:
	var button := OptionButton.new()
	for option in options:
		button.add_item(option)
	button.select(selected)
	button.item_selected.connect(func(i: int) -> void:
		on_change.call(i)
		GameSettings.apply())
	_row(text, button)


func _toggle(text: String, value: bool, on_change: Callable) -> void:
	var button := CheckButton.new()
	button.button_pressed = value
	button.toggled.connect(func(on: bool) -> void:
		on_change.call(on)
		GameSettings.apply())
	_row(text, button)


func _slider(text: String, low: float, high: float, value: float, on_change: Callable) -> void:
	var slider := HSlider.new()
	slider.min_value = low
	slider.max_value = high
	slider.step = 0.05
	slider.value = value
	slider.custom_minimum_size.y = 30
	slider.value_changed.connect(func(v: float) -> void:
		on_change.call(v)
		GameSettings.apply_audio())
	_row(text, slider)
