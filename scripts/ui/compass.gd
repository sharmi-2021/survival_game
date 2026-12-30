class_name Compass
extends Control
## Strip compass. North is -Z, towards the waterfall.

const SPAN := deg_to_rad(150.0)
const NAMES := {0: "N", 45: "NE", 90: "E", 135: "SE", 180: "S", 225: "SW", 270: "W", 315: "NW"}

var heading := 0.0:
	set(value):
		if not is_equal_approx(value, heading):
			heading = value
			queue_redraw()


## Heading of the current goal, or INF for none.
var goal := INF
var goal_color := UiKit.EMBER


func _init() -> void:
	custom_minimum_size = Vector2(380, 40)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	var font := UiKit.title_font()
	var middle := size.x * 0.5
	draw_rect(Rect2(middle - 150, 0, 300, 28), Color(0, 0, 0, 0.22))
	for degrees in range(0, 360, 15):
		var offset := wrapf(deg_to_rad(degrees) - heading, -PI, PI)
		if absf(offset) > SPAN * 0.5:
			continue
		var x := middle + offset / SPAN * size.x
		var alpha := 1.0 - pow(absf(offset) / (SPAN * 0.5), 2.0)
		if NAMES.has(degrees):
			var text: String = NAMES[degrees]
			var main := text.length() == 1
			var font_size := 21 if main else 15
			var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
			var color := UiKit.EMBER.lightened(0.25) if text == "N" else UiKit.BONE
			for shadow: bool in [true, false]:
				draw_string(font, Vector2(x - width * 0.5, 23) + (Vector2.ONE * 1.5 if shadow else Vector2.ZERO), text,
						HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color(0, 0, 0, alpha * 0.7) if shadow else Color(color, alpha))
		else:
			draw_line(Vector2(x, 10), Vector2(x, 19), Color(UiKit.BONE, alpha * 0.6), 1.5, true)
	if goal != INF:
		var offset := clampf(wrapf(goal - heading, -PI, PI), -SPAN * 0.38, SPAN * 0.38)
		var at := Vector2(middle + offset / SPAN * size.x, 14)
		draw_colored_polygon(PackedVector2Array([at + Vector2(0, -9), at + Vector2(9, 0), at + Vector2(0, 9), at + Vector2(-9, 0)]), Color(0, 0, 0, 0.7))
		draw_colored_polygon(PackedVector2Array([at + Vector2(0, -6), at + Vector2(6, 0), at + Vector2(0, 6), at + Vector2(-6, 0)]), goal_color)
	draw_colored_polygon(PackedVector2Array([Vector2(middle - 6, 38), Vector2(middle + 6, 38), Vector2(middle, 30)]), UiKit.BONE)
