class_name ForestAmbience
extends Node3D
## Wind, river, waterfall and birds. The river sound follows the listener along
## the bank, so one emitter covers the whole river.

const BIRDS: Array[String] = ["bird_1", "bird_2", "bird_3", "bird_4", "bird_5"]

var cycle: SkyCycle
var _terrain: ForestTerrain
var _river: AudioStreamPlayer3D
var _bird: AudioStreamPlayer3D
var _next_bird := 2.0


func setup(terrain: ForestTerrain) -> void:
	_terrain = terrain
	var wind := AudioStreamPlayer.new()
	wind.stream = SoundBank.stream("amb_wind", true)
	wind.volume_db = -13.0
	wind.bus = &"Ambience"
	add_child(wind)
	wind.play()
	_river = _emitter("amb_river", true, -5.0, 5.0, 42.0)
	_river.play()
	var fall := _emitter("amb_waterfall", true, 2.0, 9.0, 120.0)
	fall.position = Vector3(terrain.river_x(ForestTerrain.FALL_Z), 4.0, ForestTerrain.FALL_Z + 4.0)
	fall.play()
	_bird = _emitter("bird_1", false, -7.0, 14.0, 90.0)


func _emitter(sound: String, looped: bool, volume: float, unit: float, reach: float) -> AudioStreamPlayer3D:
	var player := AudioStreamPlayer3D.new()
	player.stream = SoundBank.stream(sound, looped)
	player.volume_db = volume
	player.unit_size = unit
	player.max_distance = reach
	player.bus = &"Ambience"
	add_child(player)
	return player


func _process(delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null or _terrain == null:
		return
	var ear := camera.global_position
	var z := clampf(ear.z, -150.0, ForestTerrain.LAKE_Z)
	_river.position = Vector3(_terrain.river_x(z), _terrain.water_level(z), z)
	_next_bird -= delta
	if _next_bird <= 0.0:
		_next_bird = randf_range(3.5, 11.0)
		var angle := randf() * TAU
		_bird.position = ear + Vector3(cos(angle) * 22.0, 8.0, sin(angle) * 22.0)
		var night := cycle != null and cycle.is_night()
		if cycle and (cycle.rain > 0.4 or cycle.snow > 0.5) or night and randf() < 0.55:
			return
		_bird.stream = SoundBank.stream("owl" if night else BIRDS.pick_random())
		_bird.pitch_scale = randf_range(0.92, 1.08)
		_bird.play()
