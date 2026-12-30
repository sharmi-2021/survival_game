extends CanvasLayer
## Changes scenes behind a loading screen. Autoload name: SceneLoader.
##
## A scene that builds itself over several frames (such as a stage) has a
## `build(progress: Callable)` coroutine. The loader awaits it before it fades in.

const MAIN_MENU := "res://scenes/ui/main_menu.tscn"
const FOREST_STAGE := "res://scenes/world/forest_stage.tscn"
const TIPS: Array[String] = [
	"Lie down in the grass and enemies see you much later.",
	"A flashlight helps you at night, and it helps your enemies too.",
	"Sleep in a tent to skip the night. You also wake up there after losing a life.",
	"Each enemy camp has a leader. The leader carries a gate key.",
	"Follow the river upstream and you will always find your way back.",
	"Running through deep water is slow. Look for a shallow crossing.",
	"Steep rock will not hold you. Go around it.",
	"The sound of the waterfall carries a long way. Use it as a compass.",
]

var _root: Control
var _bar: ProgressBar
var _status: Label
var _tip: Label
var _title: Label
var _busy := false


func _ready() -> void:
	layer = 100
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()
	_root.hide()


func is_busy() -> bool:
	return _busy


func go_to(scene_path: String) -> void:
	if _busy:
		return
	_busy = true
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_title.text = Campaign.title() if scene_path == FOREST_STAGE else "100 Days"
	_tip.text = TIPS.pick_random()
	_set_progress(0.0, "Loading")
	_root.modulate.a = 0.0
	_root.show()
	var fade := create_tween()
	fade.tween_property(_root, "modulate:a", 1.0, 0.25)
	await fade.finished

	var packed := load(scene_path) as PackedScene
	if packed == null:
		push_error("Cannot load scene: %s" % scene_path)
		_root.hide()
		_busy = false
		return
	get_tree().change_scene_to_packed(packed)
	await get_tree().scene_changed
	var scene := get_tree().current_scene
	if scene.has_method("build"):
		await scene.build(_set_progress)
	_set_progress(1.0, "Ready")
	await get_tree().process_frame
	_busy = false
	var fade_out := create_tween()
	fade_out.tween_property(_root, "modulate:a", 0.0, 0.5)
	await fade_out.finished
	_root.hide()


func _set_progress(value: float, status: String) -> void:
	_bar.value = value * 100.0
	_status.text = status


func _build_ui() -> void:
	_root = Control.new()
	_root.theme = UiKit.theme()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)
	var background := ColorRect.new()
	background.color = UiKit.INK
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.add_child(background)
	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	box.offset_left = 64
	box.offset_right = -64
	box.offset_bottom = -52
	box.add_theme_constant_override("separation", 10)
	_root.add_child(box)
	_title = UiKit.title("", 44)
	box.add_child(_title)
	_tip = UiKit.label("", 19, UiKit.MUTED)
	_tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_tip)
	_bar = ProgressBar.new()
	_bar.show_percentage = false
	_bar.custom_minimum_size = Vector2(0, 6)
	box.add_child(_bar)
	_status = UiKit.label("", 16, UiKit.MUTED)
	box.add_child(_status)
