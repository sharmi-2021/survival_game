class_name ItemButton
extends Button
## One slot: picture, amount and an optional key number.

var is_chosen := false:
	set(value):
		is_chosen = value
		queue_redraw()

var is_quick := false                 ## Round, for the quick buttons.
var caption := ""
var _count := 0
var _corner := ""
var _picture: Texture2D


func _init() -> void:
	custom_minimum_size = Vector2(76, 76)
	for state: String in ["normal", "disabled"]:
		add_theme_stylebox_override(state, UiKit.box(Color(0, 0, 0, 0.42), Color("ffffff30"), 1, 2))
	add_theme_stylebox_override("hover", UiKit.box(Color(0.1, 0.12, 0.1, 0.6), Color("ffffff70"), 1, 2))
	add_theme_stylebox_override("pressed", UiKit.box(Color(UiKit.EMBER, 0.4), UiKit.EMBER, 1, 2))


func show_item(id: String, count: int, corner := "") -> void:
	if is_quick and not has_meta("round"):
		set_meta("round", true)
		for state: String in ["normal", "hover", "pressed"]:
			(get_theme_stylebox(state) as StyleBoxFlat).set_corner_radius_all(40)
	_picture = ItemDb.icon(id) if id != "" else null
	_count = count
	_corner = corner
	tooltip_text = ItemDb.title(id) if id != "" else ""
	queue_redraw()


func _draw() -> void:
	if _picture:
		var edge := 11.0 if caption != "" else 6.0
		draw_texture_rect(_picture, Rect2(Vector2(edge, 4.0 if caption != "" else edge), size - Vector2.ONE * edge * 2.0), false)
	var font := UiKit.body_font()
	if caption != "":
		var wide := font.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
		draw_string_outline(font, Vector2((size.x - wide) * 0.5, size.y - 5), caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, 5, Color(0, 0, 0, 0.9))
		draw_string(font, Vector2((size.x - wide) * 0.5, size.y - 5), caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, UiKit.BONE)
	elif _count > 1:
		var text := str(_count)
		var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x
		draw_string_outline(font, Vector2(size.x - width - 6, size.y - 6), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, 5, Color(0, 0, 0, 0.9))
		draw_string(font, Vector2(size.x - width - 6, size.y - 6), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, UiKit.BONE)
	if _corner != "":
		draw_string_outline(font, Vector2(6, 17), _corner, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, 4, Color(0, 0, 0, 0.8))
		draw_string(font, Vector2(6, 17), _corner, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, UiKit.MUTED)
	if is_chosen:
		draw_rect(Rect2(Vector2.ONE, size - Vector2.ONE * 2), UiKit.EMBER, false, 3.0)
