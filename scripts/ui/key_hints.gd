class_name KeyHints
extends Control
## With a keyboard: the most used keys in the corner. The one in use lights up.

const KEYS := [["Shift", "Run"], ["V", "Sit"], ["Z", "Lie"], ["Space", "Jump"], ["R", "Reload"]]
const WIDE := 62.0

var player: PlayerController

var _shown: Array = []


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)


func _process(_delta: float) -> void:
	if player == null or not is_visible_in_tree():
		return
	var now := _lit()
	if now != _shown:
		_shown = now
		queue_redraw()


func _lit() -> Array:
	return [player.is_running(), player.stance == PlayerController.Stance.CROUCH, player.stance == PlayerController.Stance.PRONE,
		not player.is_on_floor(), player.combat.reload_left > 0.0]


func _draw() -> void:
	if _shown.is_empty() or size.x < 1150.0:      # no room beside the belt
		return
	var font := UiKit.body_font()
	for i in KEYS.size():
		var row := i / 3
		var column := i % 3 if row == 0 else i - 3
		var box := Rect2(size.x - 24.0 - (3 - column) * (WIDE + 6.0), size.y - 72.0 - (1 - row) * 58.0, WIDE, 52.0)
		draw_style_box(UiKit.box(Color(UiKit.EMBER, 0.85) if _shown[i] else Color(0.03, 0.04, 0.03, 0.55), Color(UiKit.BONE, 0.5), 1, 0), box)
		draw_string(font, box.position + Vector2(0, 21), KEYS[i][0], HORIZONTAL_ALIGNMENT_CENTER, WIDE, 15, Color(UiKit.BONE, 0.75))
		draw_string(font, box.position + Vector2(0, 42), KEYS[i][1], HORIZONTAL_ALIGNMENT_CENTER, WIDE, 18, Color.WHITE)
