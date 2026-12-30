class_name RoomPanel
extends PanelContainer
## Play with friends: open a room and share its number, or type one in. All
## buttons are large, and no keyboard is needed on a phone.

signal closed

var _body := VBoxContainer.new()
var _entry := ""
var _status := ""

static var _last_code := ""            ## To try the same room again after a problem.


func _init() -> void:
	add_theme_stylebox_override("panel", UiKit.box(Color(UiKit.INK, 0.94), Color(UiKit.BONE, 0.2), 1, 20))
	custom_minimum_size.x = 620


func _ready() -> void:
	_body.add_theme_constant_override("separation", 10)
	add_child(_body)
	Net.room_opened.connect(_show_room)
	Net.changed.connect(_on_changed)
	Net.ended.connect(_on_ended)
	if Net.is_active():
		_show_room()
	else:
		_show_choice()


func _clear() -> void:
	for child in _body.get_children():
		child.queue_free()
		_body.remove_child(child)


func _line(text: String, size_ := 19, color := UiKit.BONE) -> Label:
	var label := UiKit.label(text, size_, color)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.add_child(label)
	return label


func _show_choice() -> void:
	_clear()
	_body.add_child(UiKit.title("Play with friends", 38))
	if _status != "":
		_line(_status, 19, Color("ff9d85"))
	_line("Up to %d players. One of you opens a room and keeps the game open. The others join with the link or the number." % Net.MAX_PLAYERS, 18, UiKit.MUTED)
	var name_row := HBoxContainer.new()
	name_row.add_theme_constant_override("separation", 10)
	_body.add_child(name_row)
	var name_label := UiKit.label("Your name: %s" % Net.my_name, 20)
	name_label.size_flags_horizontal = SIZE_EXPAND_FILL
	name_row.add_child(name_label)
	name_row.add_child(UiKit.button("Other name", func() -> void:
		Net.my_name = "%s %d" % [Net.NAMES.pick_random(), randi_range(1, 99)]
		name_label.text = "Your name: %s" % Net.my_name))
	var again := _status != "" and _last_code != ""
	if again:
		_body.add_child(UiKit.button("Try room %s again" % _last_code, func() -> void: join(_last_code), true))
	var open := UiKit.button("Create room", _open_room, not again)
	_body.add_child(open)
	_body.add_child(UiKit.button("Join room", func() -> void:
		_entry = ""
		_show_keypad()))
	_body.add_child(UiKit.button("Back", _close))
	(func() -> void:
		if is_instance_valid(open) and open.is_inside_tree():
			open.grab_focus()).call_deferred()


func _open_room() -> void:
	_status = ""
	_clear()
	_body.add_child(UiKit.title("Opening a room", 38))
	_line("One moment", 19, UiKit.MUTED)
	_body.add_child(UiKit.button("Cancel", _leave))
	Net.open_room()


func _show_keypad() -> void:
	_clear()
	_body.add_child(UiKit.title("Room number", 34))
	var shown := UiKit.title((_entry + "_____").left(5), 44)
	shown.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_body.add_child(shown)
	var grid := GridContainer.new()
	grid.columns = 5
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	_body.add_child(grid)
	for digit in ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"]:
		var key := UiKit.button(digit, func() -> void: _type(digit))
		key.size_flags_horizontal = SIZE_EXPAND_FILL
		key.alignment = HORIZONTAL_ALIGNMENT_CENTER
		grid.add_child(key)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_body.add_child(row)
	for entry: Array in [["Delete", func() -> void:
			_entry = _entry.left(-1)
			_show_keypad()], ["Back", _show_choice]]:
		var button := UiKit.button(entry[0], entry[1])
		button.size_flags_horizontal = SIZE_EXPAND_FILL
		row.add_child(button)


func _type(digit: String) -> void:
	_entry += digit
	if _entry.length() >= 5:
		join(_entry)
	else:
		_show_keypad()


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key and key.pressed and not key.echo and not Net.is_active() and key.unicode >= 48 and key.unicode <= 57:
		get_viewport().set_input_as_handled()
		_type(String.chr(key.unicode))


func join(code: String) -> void:
	_status = ""
	_last_code = code
	_clear()
	_body.add_child(UiKit.title("Joining room %s" % code, 38))
	_line("Looking for your friend. This can take some seconds.", 19, UiKit.MUTED)
	_body.add_child(UiKit.button("Cancel", _leave))
	Net.join_room(code)


func _on_changed() -> void:
	if Net.is_active() and not Net.is_running:
		_show_room()


func _show_room() -> void:
	_clear()
	_body.add_child(UiKit.title("Room %s" % Net.code, 44))
	if Net.is_host():
		var told := _line("Send the link to your friends. They only have to tap it.", 18, UiKit.MUTED)
		_body.add_child(UiKit.button("Share the link", func() -> void: told.text = Net.share_room(), Net.players.size() == 1))
	for id: int in Net.players:
		var tag := " (you)" if id == Net.my_id() else ""
		_line("%s%s%s" % [Net.name_of(id), tag, ", host" if id == 1 else ""], 21, Net.color_of(id))
	if Net.is_host():
		for index in range(Campaign.reached, -1, -1):
			_body.add_child(UiKit.button("Start: %s" % Campaign.STAGES[index]["name"], func() -> void: Net.start_stage(index),
				index == Campaign.reached and Net.players.size() > 1))
		_line("Friends can also join after the start. Keep this page open and in front, because your device runs the world.", 16, UiKit.MUTED)
	else:
		_line("Waiting for the host to start.", 19, UiKit.MUTED)
	_body.add_child(UiKit.button("Leave the room", _leave))


func _on_ended(why: String) -> void:
	_status = why
	_show_choice()


func _leave() -> void:
	_last_code = ""
	Net.stop()
	_show_choice()


func _close() -> void:
	closed.emit()
