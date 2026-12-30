extends Node
## Player options, saved to user://settings.cfg. Autoload name: GameSettings.

signal changed

enum Quality { LOW, MEDIUM, HIGH }
enum Picture { AUTO, SMOOTH, HD, FULL_HD }
enum TouchMode { AUTO, ON, OFF }

const MOBILE_UI_SCALE := 1.25      ## Larger text and buttons on small screens.
## How many lines the 3D picture has. Text and buttons are always drawn sharp.
const LINES: Array[int] = [480, 600, 720, 900, 1080]
const PICTURE_LINES := {Picture.SMOOTH: 540, Picture.HD: 720, Picture.FULL_HD: 1080}
const DEFAULT_PATH := "user://settings.cfg"
const BUSES: Array[String] = ["Master", "Music", "Effects", "Ambience"]

## What each quality level means. The world reads these values.
const PRESETS := {
	Quality.LOW: {
		"msaa": Viewport.MSAA_2X, "shadow_size": 1024,
		"shadow_distance": 32.0, "shadow_splits": 1, "tree_lod_distance": 34.0,
		"grass_radius": 22.0, "grass_per_cell": 90, "plant_distance": 45.0, "glow": false,
	},
	Quality.MEDIUM: {
		"msaa": Viewport.MSAA_2X, "shadow_size": 2048,
		"shadow_distance": 50.0, "shadow_splits": 2, "tree_lod_distance": 52.0,
		"grass_radius": 34.0, "grass_per_cell": 150, "plant_distance": 70.0, "glow": true,
	},
	Quality.HIGH: {
		"msaa": Viewport.MSAA_4X, "shadow_size": 4096,
		"shadow_distance": 90.0, "shadow_splits": 4, "tree_lod_distance": 78.0,
		"grass_radius": 48.0, "grass_per_cell": 240, "plant_distance": 110.0, "glow": true,
	},
}

var path := DEFAULT_PATH
var quality: int = Quality.HIGH
var picture: int = Picture.AUTO
var auto_level := 3                  ## Index in LINES, found by PictureKeeper while playing.
var touch_mode: int = TouchMode.AUTO
var look_sensitivity := 1.0
var invert_y := false
var show_fps := false
var volumes := {"Master": 0.9, "Music": 0.7, "Effects": 1.0, "Ambience": 0.8}


func _ready() -> void:
	quality = default_quality()
	auto_level = 3 if is_mobile() else 4
	if is_mobile():
		# half the game steps, twice the time for each. Movement stays smooth,
		# because positions are interpolated between steps.
		Engine.physics_ticks_per_second = 30
	Engine.max_physics_steps_per_frame = 4      # a slow moment must not pile up more work
	get_window().size_changed.connect(apply_picture)
	var keeper := PictureKeeper.new()
	keeper.name = "PictureKeeper"
	add_child(keeper)
	load_from_disk()
	apply()


func preset() -> Dictionary:
	return PRESETS[quality]


func default_quality() -> int:
	if is_mobile():
		return Quality.LOW
	return Quality.MEDIUM if OS.has_feature("web") else Quality.HIGH


func is_mobile() -> bool:
	return OS.has_feature("mobile") or OS.has_feature("web_android") or OS.has_feature("web_ios")


func use_touch_controls() -> bool:
	match touch_mode:
		TouchMode.ON:
			return true
		TouchMode.OFF:
			return false
	return is_mobile()


## Volume only. Sliders call this while dragging, so the world is not rebuilt.
func apply_audio() -> void:
	for bus in BUSES:
		var index := AudioServer.get_bus_index(bus)
		if index >= 0:
			var volume: float = volumes[bus]
			AudioServer.set_bus_volume_db(index, linear_to_db(maxf(volume, 0.0001)))
			AudioServer.set_bus_mute(index, volume <= 0.001)


func apply() -> void:
	apply_audio()
	get_window().content_scale_factor = MOBILE_UI_SCALE if is_mobile() else 1.0
	apply_picture()
	changed.emit()


## Sharpness only. The world is not rebuilt, so this can happen while playing.
func apply_picture() -> void:
	var viewport := get_viewport()
	if viewport == null:
		return
	var window := get_window().size
	var goal := lines()
	viewport.scaling_3d_scale = clampf(float(goal) / maxf(minf(window.x, window.y), 1.0), 0.25, 1.0)
	var smooth_edges: int = preset()["msaa"] if goal > 540 else Viewport.MSAA_DISABLED
	if viewport.msaa_3d != smooth_edges:
		viewport.msaa_3d = smooth_edges as Viewport.MSAA


func lines() -> int:
	return LINES[auto_level] if picture == Picture.AUTO else PICTURE_LINES[picture]


func save_to_disk() -> void:
	var file := ConfigFile.new()
	file.set_value("video", "quality", quality)
	file.set_value("video", "picture", picture)
	file.set_value("video", "auto_level", auto_level)
	file.set_value("video", "show_fps", show_fps)
	file.set_value("controls", "touch_mode", touch_mode)
	file.set_value("controls", "look_sensitivity", look_sensitivity)
	file.set_value("controls", "invert_y", invert_y)
	for bus in BUSES:
		file.set_value("audio", bus, volumes[bus])
	var error := file.save(path)
	if error != OK:
		push_warning("Settings could not be saved: %s" % error_string(error))


func load_from_disk() -> void:
	var file := ConfigFile.new()
	if file.load(path) != OK:
		return
	quality = clampi(int(file.get_value("video", "quality", quality)), 0, Quality.size() - 1)
	picture = clampi(int(file.get_value("video", "picture", picture)), 0, Picture.size() - 1)
	auto_level = clampi(int(file.get_value("video", "auto_level", auto_level)), 0, LINES.size() - 1)
	show_fps = bool(file.get_value("video", "show_fps", show_fps))
	touch_mode = clampi(int(file.get_value("controls", "touch_mode", touch_mode)), 0, TouchMode.size() - 1)
	look_sensitivity = clampf(float(file.get_value("controls", "look_sensitivity", look_sensitivity)), 0.2, 3.0)
	invert_y = bool(file.get_value("controls", "invert_y", invert_y))
	for bus in BUSES:
		volumes[bus] = clampf(float(file.get_value("audio", bus, volumes[bus])), 0.0, 1.0)
