class_name Pace
## Keeps loading work from freezing the page. Call `await Pace.breathe()` inside
## long loops: it lets a frame pass whenever the current one has worked too long.

const SLICE_MSEC := 24

static var _slice_start := 0


static func breathe() -> void:
	if Time.get_ticks_msec() - _slice_start < SLICE_MSEC:
		return
	await (Engine.get_main_loop() as SceneTree).process_frame
	_slice_start = Time.get_ticks_msec()
