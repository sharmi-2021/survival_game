class_name PickupRow
extends Button
## One line of the pick-up list: picture, name and amount. Tap to take it.

var _thing: Interactable
var _drawn := ""


func _init() -> void:
	custom_minimum_size = Vector2(214, 44)
	focus_mode = FOCUS_NONE
	add_theme_stylebox_override("normal", UiKit.box(Color(0, 0, 0, 0.5), Color("ffffff38"), 1, 2))
	add_theme_stylebox_override("hover", UiKit.box(Color(0.1, 0.12, 0.1, 0.7), Color("ffffff70"), 1, 2))
	add_theme_stylebox_override("pressed", UiKit.box(Color(UiKit.EMBER, 0.5), UiKit.EMBER, 1, 2))


func show_thing(thing: Interactable) -> void:
	_thing = thing
	var now := "%s %d" % [thing.item, thing.state.get("left", 1)]
	if now != _drawn:
		_drawn = now
		queue_redraw()


func _draw() -> void:
	if _thing == null:
		return
	draw_texture_rect(ItemDb.icon(_thing.item), Rect2(6, 4, 36, 36), false)
	var font := UiKit.body_font()
	draw_string(font, Vector2(50, 28), ItemDb.title(_thing.item), HORIZONTAL_ALIGNMENT_LEFT, 128, 17, UiKit.BONE)
	var count: int = _thing.state.get("left", 1)
	if count > 1:
		draw_string(font, Vector2(176, 28), str(count), HORIZONTAL_ALIGNMENT_RIGHT, 30, 17, UiKit.MUTED)
