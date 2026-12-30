class_name PictureKeeper
extends Node
## Keeps the game smooth: with "Automatic" sharpness it draws fewer lines when
## the frame rate is low, and more again when there is time to spare.

const WINDOW := 2.0                  ## Seconds measured before every decision.
const SLOW := 42.0                   ## Frames per second.
const FAST := 56.0
const FAST_WINDOWS := 5              ## This long fast before trying a sharper picture.
const HELPS := 1.08                  ## A softer picture must bring this much speed.

var stage: ForestStage               ## Set while a forest is being played.
var _time := 0.0
var _frames := 0
var _rest := 0.0                     ## Seconds to wait before measuring.
var _slow := 0
var _fast := 0
var _ceiling := 99                   ## Level that proved too slow.
var _before := 0.0                   ## Frame rate before the last step down, 0 = none.


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE


func watch(new_stage: ForestStage) -> void:
	stage = new_stage
	_rest = 4.0
	_ceiling = 99
	_before = 0.0
	_slow = 0
	_fast = 0
	_clear()


func _process(delta: float) -> void:
	if is_instance_valid(stage) and GameSettings.picture == GameSettings.Picture.AUTO:
		feed(delta)


func feed(delta: float) -> void:
	if _rest > 0.0 or delta > 0.6:       # a hidden tab or a loading moment says nothing
		_rest -= minf(delta, 0.6)
		_clear()
		return
	_time += delta
	_frames += 1
	if _time < WINDOW:
		return
	var rate := _frames / _time
	_clear()
	_judge(rate)


func _judge(rate: float) -> void:
	_slow = _slow + 1 if rate < SLOW else 0
	_fast = _fast + 1 if rate > FAST else 0
	var level := GameSettings.auto_level
	if _before > 0.0:
		var helped := rate > _before * HELPS
		_before = 0.0
		if not helped:                     # the picture is not what is slow: keep it sharp
			_ceiling = level + 1
			_lighten()
			_set_level(level + 1)
			return
	if _slow >= 2 and level > 0:
		_before = rate
		_ceiling = level
		_set_level(level - 1)
	elif _fast >= FAST_WINDOWS and level + 1 < mini(_ceiling, GameSettings.LINES.size()):
		_set_level(level + 1)


## The processor is the slow part, so it gets fewer game steps.
func _lighten() -> void:
	_rest = 20.0 if Engine.physics_ticks_per_second > 30 else 180.0      # nothing left to try: leave it alone
	Engine.physics_ticks_per_second = 30


func _set_level(level: int) -> void:
	GameSettings.auto_level = level
	GameSettings.apply_picture()
	GameSettings.save_to_disk()
	_slow = 0
	_fast = 0
	_rest = maxf(_rest, 1.0)


func _clear() -> void:
	_time = 0.0
	_frames = 0
