extends SceneTree
## Writes the input map into project.godot. Run it again after editing BINDINGS:
##   godot --headless --path . --script tools/setup_input_map.gd

const BINDINGS := {
	"move_forward": [KEY_W, KEY_UP, [JOY_AXIS_LEFT_Y, -1.0]],
	"move_back": [KEY_S, KEY_DOWN, [JOY_AXIS_LEFT_Y, 1.0]],
	"move_left": [KEY_A, KEY_LEFT, [JOY_AXIS_LEFT_X, -1.0]],
	"move_right": [KEY_D, KEY_RIGHT, [JOY_AXIS_LEFT_X, 1.0]],
	"run": [KEY_SHIFT, "joy:%d" % JOY_BUTTON_B, "joy:%d" % JOY_BUTTON_LEFT_STICK],
	"jump": [KEY_SPACE, "joy:%d" % JOY_BUTTON_A],
	"look_left": [[JOY_AXIS_RIGHT_X, -1.0]],
	"look_right": [[JOY_AXIS_RIGHT_X, 1.0]],
	"look_up": [[JOY_AXIS_RIGHT_Y, -1.0]],
	"look_down": [[JOY_AXIS_RIGHT_Y, 1.0]],
	"zoom_in": ["mouse:%d" % MOUSE_BUTTON_WHEEL_UP, KEY_EQUAL],
	"zoom_out": ["mouse:%d" % MOUSE_BUTTON_WHEEL_DOWN, KEY_MINUS],
	"attack": ["mouse:%d" % MOUSE_BUTTON_LEFT, KEY_F, [JOY_AXIS_TRIGGER_RIGHT, 1.0]],
	"aim": ["mouse:%d" % MOUSE_BUTTON_RIGHT, [JOY_AXIS_TRIGGER_LEFT, 1.0]],
	"interact": [KEY_E, "joy:%d" % JOY_BUTTON_X],
	"bag": [KEY_TAB, KEY_I, KEY_B, "joy:%d" % JOY_BUTTON_Y],
	"belt_next": [KEY_Q, "joy:%d" % JOY_BUTTON_RIGHT_SHOULDER],
	"map": [KEY_M],
	"crouch": [KEY_V],
	"prone": [KEY_Z],
	"light": [KEY_T],
	"reload": [KEY_R],
	"quick_eat": [KEY_G],
	"quick_drink": [KEY_H],
	"quick_heal": [KEY_X],
	"quick_cook": [KEY_C],
	"quick_wall": [KEY_N, "mouse:%d" % MOUSE_BUTTON_MIDDLE],
	"belt_1": [KEY_1],
	"belt_2": [KEY_2],
	"belt_3": [KEY_3],
	"belt_4": [KEY_4],
	"belt_5": [KEY_5],
	"belt_6": [KEY_6],
	"pause": [KEY_ESCAPE, "joy:%d" % JOY_BUTTON_START],
}


func _init() -> void:
	for action: String in BINDINGS:
		var events := []
		for binding: Variant in BINDINGS[action]:
			events.append(_event(binding))
		ProjectSettings.set_setting("input/" + action, {"deadzone": 0.2, "events": events})
	print("save: ", error_string(ProjectSettings.save()))
	quit()


func _event(binding: Variant) -> InputEvent:
	var event: InputEvent
	if binding is Array:
		event = InputEventJoypadMotion.new()
		event.axis = binding[0]
		event.axis_value = binding[1]
	elif binding is String:
		var number := int(binding.get_slice(":", 1))
		if binding.begins_with("joy"):
			event = InputEventJoypadButton.new()
		else:
			event = InputEventMouseButton.new()
		event.button_index = number
	else:
		event = InputEventKey.new()
		event.physical_keycode = binding
	event.device = -1
	return event
