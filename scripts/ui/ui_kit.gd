class_name UiKit
## Shared colours, fonts and control factories, so every screen looks the same.

const INK := Color("0d1310")
const PANEL := Color("131b17f0")
const LINE := Color("ffffff24")
const BONE := Color("ece6d6")
const MUTED := Color("ece6d6b8")
const EMBER := Color("e07b39")

static var _theme: Theme


# load(), not preload(): on a fresh clone this script runs before the first import.
static func title_font() -> Font:
	return load("res://assets/fonts/oswald-600.woff2")


static func body_font() -> Font:
	return load("res://assets/fonts/barlow-500.woff2")


static func theme() -> Theme:
	if _theme:
		return _theme
	var t := Theme.new()
	t.default_font = body_font()
	t.default_font_size = 20
	t.set_color("font_color", "Label", BONE)
	for type in ["Button", "OptionButton", "CheckButton"]:
		t.set_color("font_color", type, BONE)
		t.set_color("font_hover_color", type, Color.WHITE)
		t.set_color("font_focus_color", type, Color.WHITE)
		t.set_color("font_pressed_color", type, Color.WHITE)
		t.set_color("font_disabled_color", type, Color(BONE, 0.42))
	for type in ["Button", "OptionButton"]:
		t.set_stylebox("normal", type, box(Color("ffffff14")))
		t.set_stylebox("hover", type, box(Color("ffffff2b")))
		t.set_stylebox("pressed", type, box(Color(EMBER, 0.85)))
		t.set_stylebox("disabled", type, box(Color("ffffff08")))
		t.set_stylebox("focus", type, box(Color.TRANSPARENT, EMBER, 2))
	for state in ["normal", "hover", "pressed", "hover_pressed"]:
		t.set_stylebox(state, "CheckButton", StyleBoxEmpty.new())
	t.set_stylebox("focus", "CheckButton", box(Color.TRANSPARENT, EMBER, 2))
	t.set_stylebox("background", "ProgressBar", box(Color("ffffff1c"), Color.TRANSPARENT, 0, 0))
	t.set_stylebox("fill", "ProgressBar", box(EMBER, Color.TRANSPARENT, 0, 0))
	var track := box(Color("ffffff2b"), Color.TRANSPARENT, 0, 3)
	track.content_margin_top = 3
	track.content_margin_bottom = 3
	var filled := track.duplicate()
	filled.bg_color = EMBER
	t.set_stylebox("slider", "HSlider", track)
	t.set_stylebox("grabber_area", "HSlider", filled)
	t.set_stylebox("grabber_area_highlight", "HSlider", filled)
	t.set_stylebox("panel", "PopupMenu", box(Color("1b2520"), LINE, 1))
	_theme = t
	return t


static func box(color: Color, border := Color.TRANSPARENT, border_width := 0, padding := 12) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color
	s.border_color = border
	s.set_border_width_all(border_width)
	s.set_corner_radius_all(4)
	s.content_margin_left = padding * 1.4
	s.content_margin_right = padding * 1.4
	s.content_margin_top = padding * 0.75
	s.content_margin_bottom = padding * 0.75
	return s


static func label(text: String, size := 20, color := BONE) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


static func title(text: String, size: int) -> Label:
	var l := label(text, size)
	l.add_theme_font_override("font", title_font())
	return l


static func button(text: String, on_press: Callable, primary := false) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 50)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	if primary:
		b.add_theme_stylebox_override("normal", box(Color("bf5a1f")))
		b.add_theme_stylebox_override("hover", box(Color("d2682a")))
	b.pressed.connect(func() -> void:
		SoundBank.ui_click()
		on_press.call())
	return b
