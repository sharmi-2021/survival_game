extends Node
## Loads and plays short sounds. Autoload name: SoundBank.

const FOLDER := "res://assets/audio/"

var _cache: Dictionary[String, AudioStream] = {}
var _ui_player: AudioStreamPlayer


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_ui_player = AudioStreamPlayer.new()
	_ui_player.bus = &"Effects"
	add_child(_ui_player)


func stream(sound: String, looped := false) -> AudioStream:
	var key := sound + ("#loop" if looped else "")
	if not _cache.has(key):
		var source: AudioStreamWAV = load(FOLDER + sound + ".wav")
		if looped:
			source = source.duplicate()
			source.loop_mode = AudioStreamWAV.LOOP_FORWARD
			source.loop_begin = 0
			source.loop_end = int(source.get_length() * source.mix_rate)
		_cache[key] = source
	return _cache[key]


func ui_click() -> void:
	_ui_player.stream = stream("ui_click")
	_ui_player.play()
