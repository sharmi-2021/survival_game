class_name SkyCycle
extends Node3D
## Time of day and weather: sun, moon, sky colours, fog, rain, snow and the
## lamps that light the forest at night.

signal night_fell
signal morning_came
signal weather_changed(kind: Weather)

enum Weather { CLEAR, CLOUDY, RAIN, STORM, FOG }

const DAY_SECONDS := 300.0            ## From 6:00 to 20:00.
const NIGHT_SECONDS := 180.0          ## From 20:00 to 6:00.
const SKY_STEP := 2.5                 ## Seconds between changes of the sky picture.
const LAMP_RANGE := 45.0
const DROPS := 320

var hour := 9.5
var running := true
var weather: Weather = Weather.CLEAR
var snow := 0.0
var gloom := 0.0                      ## 0..1, how covered the sky is.
var rain := 0.0                       ## 0..1
var mist := 0.0                       ## 0..1
var world: SurvivalWorld
var player: PlayerController

var _sun: DirectionalLight3D
var _env: Environment
var _sky: ShaderMaterial
var _weather_left := 70.0
var _sky_wait := 0.0
var _flash := 0.0
var _thunder_wait := 9.0
var _was_night := false
var _drops: CPUParticles3D
var _rain_sound := AudioStreamPlayer.new()
var _night_sound := AudioStreamPlayer.new()


func setup(sun: DirectionalLight3D, environment: Environment, start_hour: float, snow_: float) -> void:
	_sun = sun
	_env = environment
	sun.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	_sky = environment.sky.sky_material
	hour = start_hour
	snow = snow_
	_was_night = is_night()
	_make_drops()
	for entry: Array in [[_rain_sound, "amb_rain"], [_night_sound, "amb_night"]]:
		var player_: AudioStreamPlayer = entry[0]
		player_.stream = SoundBank.stream(entry[1], true)
		player_.volume_db = -60.0
		player_.bus = &"Ambience"
		add_child(player_)
		player_.play()
	apply()
	_step_sky()


func is_night() -> bool:
	return hour >= 20.0 or hour < 5.8


## 0 in daylight, 1 deep in the night.
func darkness() -> float:
	return smoothstep(18.6, 20.6, hour) if hour > 12.0 else 1.0 - smoothstep(4.8, 6.6, hour)


## How far people can see now, as a share of a clear day.
func sight() -> float:
	return lerpf(1.0, 0.42, darkness()) * lerpf(1.0, 0.5, mist) * lerpf(1.0, 0.78, rain)


## Body temperature the air pulls towards.
func air_temperature() -> float:
	return 37.0 - 2.5 * darkness() - 1.3 * rain


func clock_text() -> String:
	return "%d:%02d" % [int(hour), int(fmod(hour, 1.0) * 60.0) / 10 * 10]


func skip_to(new_hour: float) -> void:
	hour = new_hour
	apply()
	_step_sky()


## Client: the host's time and weather.
func follow(hour_: float, weather_: Weather) -> void:
	var off := absf(wrapf(hour_ - hour, -12.0, 12.0))
	if off > 1.0:
		skip_to(hour_)
	elif off > 0.04:
		hour = hour_
	set_weather(weather_, 60.0)


func set_weather(kind: Weather, seconds := -1.0) -> void:
	_weather_left = seconds if seconds > 0.0 else randf_range(60.0, 120.0)
	if kind == weather:
		return
	weather = kind
	weather_changed.emit(kind)


func _process(delta: float) -> void:
	if _sun == null:
		return
	if running:
		var day := hour >= 6.0 and hour < 20.0
		hour = fmod(hour + delta * (14.0 / DAY_SECONDS if day else 10.0 / NIGHT_SECONDS), 24.0)
		_weather_left -= delta
		if _weather_left <= 0.0:
			set_weather([Weather.CLEAR, Weather.CLEAR, Weather.CLOUDY, Weather.RAIN, Weather.STORM, Weather.FOG].pick_random())
	if is_night() != _was_night:
		_was_night = is_night()
		if _was_night:
			night_fell.emit()
		else:
			morning_came.emit()
	var goals: Array = [[0.0, 0.0, 0.0], [0.65, 0.0, 0.15], [0.9, 0.7, 0.35], [1.0, 1.0, 0.45], [0.55, 0.0, 1.0]][weather]
	var ease := 1.0 - exp(-delta * 0.35)
	gloom = lerpf(gloom, goals[0], ease)
	rain = lerpf(rain, goals[1], ease)
	mist = lerpf(mist, goals[2], ease)
	_update_storm(delta)
	_sky_wait -= delta
	if _sky_wait <= 0.0:
		_sky_wait = SKY_STEP
		_step_sky()
	apply()
	_update_lamps()
	_update_drops()
	_rain_sound.volume_db = linear_to_db(maxf(0.0001, rain * 0.55 * (0.0 if snow > 0.5 else 1.0)))
	_night_sound.volume_db = linear_to_db(maxf(0.0001, darkness() * 0.30 * (1.0 - rain * 0.8) * (0.15 if snow > 0.5 else 1.0)))


func _update_storm(delta: float) -> void:
	_flash = maxf(0.0, _flash - delta * 4.0)
	if weather != Weather.STORM or rain < 0.5 or snow > 0.5:
		return
	_thunder_wait -= delta
	if _thunder_wait <= 0.0:
		_thunder_wait = randf_range(9.0, 24.0)
		_flash = 1.0
		get_tree().create_timer(randf_range(0.5, 2.2)).timeout.connect(func() -> void:
			var sound := AudioStreamPlayer.new()
			sound.stream = SoundBank.stream("thunder")
			sound.bus = &"Ambience"
			sound.volume_db = randf_range(-5.0, 0.0)
			add_child(sound)
			sound.finished.connect(sound.queue_free)
			sound.play())


## Light and fog, every frame.
func apply() -> void:
	var dark := darkness()
	var moon := hour >= 20.0 or hour < 5.4
	if moon:
		_sun.rotation_degrees = Vector3(-46.0, -52.0, 0.0)
		var up := smoothstep(20.0, 20.8, hour) if hour > 12.0 else 1.0 - smoothstep(4.9, 5.4, hour)
		_sun.light_color = Color(0.62, 0.76, 1.0)
		_sun.light_energy = 0.95 * up * (1.0 - 0.75 * gloom)
	else:
		var day := clampf((hour - 5.4) / 14.6, 0.0, 1.0)
		_sun.rotation_degrees = Vector3(-(5.0 + 49.0 * sin(PI * day)), 88.0 + day * 142.0, 0.0)
		var low := 1.0 - smoothstep(0.0, 0.42, sin(PI * day))
		_sun.light_color = Color(1.0, 0.9, 0.74).lerp(Color(1.0, 0.47, 0.20), low)
		var up := smoothstep(5.4, 6.4, hour) * (1.0 - smoothstep(19.2, 20.0, hour))
		_sun.light_energy = 1.75 * up * (1.0 - 0.72 * gloom)
	_sun.light_energy += _flash * 2.2
	_env.ambient_light_energy = lerpf(1.9, 2.3, dark) * lerpf(1.0, 0.85, gloom) + _flash * 1.5
	_env.ambient_light_color = Color(0.62, 0.70, 0.72).lerp(Color(0.30, 0.42, 0.64), dark)
	_env.adjustment_saturation = lerpf(1.06, 0.62, dark)
	_env.fog_density = 0.0062 + 0.034 * mist * mist + 0.004 * rain + 0.003 * dark
	_env.fog_light_color = Color(0.62, 0.69, 0.69).lerp(Color(0.80, 0.52, 0.38), _dusk() * 0.6).lerp(Color(0.56, 0.60, 0.62), gloom).lerp(Color(0.075, 0.11, 0.18), dark)
	RenderingServer.global_shader_parameter_set(&"weather", Vector4(maxf(dark, 0.35 * gloom), rain * (1.0 - snow), snow, 0.0))


func _dusk() -> float:
	return clampf(maxf(1.0 - absf(hour - 19.0) / 1.6, 1.0 - absf(hour - 6.2) / 1.2), 0.0, 1.0)


## The sky picture also gives the soft light from all sides, so it changes in steps.
func _step_sky() -> void:
	var dark := darkness()
	_sky.set_shader_parameter("sun_at", _sun.global_basis.z if _sun.is_inside_tree() else _sun.basis.z)
	var dusk := clampf(_dusk(), 0.0, 1.0) * (1.0 - gloom)
	var zenith := Color(0.17, 0.34, 0.60).lerp(Color(0.36, 0.41, 0.45), gloom).lerp(Color(0.03, 0.05, 0.11), dark)
	var horizon := Color(0.70, 0.76, 0.76).lerp(Color(0.96, 0.55, 0.32), dusk * 0.8).lerp(Color(0.52, 0.56, 0.58), gloom).lerp(Color(0.10, 0.14, 0.22), dark)
	_sky.set_shader_parameter("zenith", zenith)
	_sky.set_shader_parameter("horizon", horizon)
	_sky.set_shader_parameter("sun_tint", Color(1.0, 0.86, 0.62).lerp(Color(1.0, 0.45, 0.18), dusk).lerp(Color(0.20, 0.24, 0.32), smoothstep(0.5, 1.0, dark)) * (1.0 - 0.8 * gloom))
	_sky.set_shader_parameter("cloud_cover", lerpf(0.52, 0.16, gloom))
	_sky.set_shader_parameter("dark", snappedf(dark, 0.01))
	_sky.set_shader_parameter("gloom", snappedf(gloom, 0.01))


# --- Lamps -------------------------------------------------------------------------

func _update_lamps() -> void:
	var lamps: Array[Vector4] = []
	if world and player and darkness() + gloom > 0.05:
		var here := player.global_position
		var flicker := 1.0 + 0.05 * sin(Time.get_ticks_msec() * 0.013) + 0.04 * sin(Time.get_ticks_msec() * 0.031)
		for survivor: Survivor in world.wildlife.survivors():
			var body := survivor.body
			if survivor.held == "torch" and not body.is_down():
				lamps.append(_lamp(body.global_position + body.facing() * 0.45 + Vector3.UP * (body.eye_height() + 0.1), 11.0 * flicker))
		var near: Array[Array] = []
		for place in world.lamp_places():
			var distance := place.distance_to(here)
			if distance < LAMP_RANGE:
				near.append([distance, place])
		near.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
		for entry in near:
			lamps.append(_lamp(entry[1], 10.0 * flicker))
	for i in 3:
		RenderingServer.global_shader_parameter_set([&"lamp_a", &"lamp_b", &"lamp_c"][i], lamps[i] if i < lamps.size() else Vector4.ZERO)
	var beam := Vector4.ZERO
	if player and player.survivor.light_on and not player.is_down():
		var look := -player.camera_rig.camera.global_basis.z
		var at := player.global_position + Vector3.UP * (player.eye_height() - 0.1) + look * 0.3
		beam = Vector4(at.x, at.y, at.z, 1.0)
		RenderingServer.global_shader_parameter_set(&"beam_to", Vector4(look.x, look.y, look.z, 0.0))
	RenderingServer.global_shader_parameter_set(&"beam_at", beam)


func _lamp(at: Vector3, reach: float) -> Vector4:
	return Vector4(at.x, at.y, at.z, reach)


# --- Rain and snow ---------------------------------------------------------------------

func _make_drops() -> void:
	_drops = CPUParticles3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(0.05, 0.05) if snow > 0.5 else Vector2(0.014, 0.55)
	quad.material = Materials.soft_particle()
	_drops.mesh = quad
	_drops.amount = DROPS
	_drops.lifetime = 3.2 if snow > 0.5 else 0.6
	_drops.preprocess = _drops.lifetime
	_drops.local_coords = false
	_drops.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_drops.emission_box_extents = Vector3(9.0, 3.0, 9.0)
	_drops.direction = Vector3.DOWN
	_drops.spread = 14.0 if snow > 0.5 else 1.5
	_drops.gravity = Vector3.ZERO
	_drops.initial_velocity_min = 1.6 if snow > 0.5 else 15.0
	_drops.initial_velocity_max = 2.6 if snow > 0.5 else 18.0
	_drops.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_drops.emitting = false
	_drops.top_level = true
	_drops.visible = false
	add_child(_drops)


func _update_drops() -> void:
	# in the snow stage a few flakes always fall
	var strength := maxf(rain, 0.35 if snow > 0.5 else 0.0)
	var on := strength > 0.06
	if on != _drops.emitting:
		_drops.emitting = on
		_drops.visible = on
	if not on:
		return
	var camera := get_viewport().get_camera_3d()
	if camera:
		var ahead := -camera.global_basis.z
		_drops.global_position = camera.global_position + Vector3(ahead.x, 0.0, ahead.z) * 5.0 + Vector3.UP * 4.0
	var light := lerpf(0.75, 0.22, darkness())
	_drops.color = Color(light, light * 1.04, light * 1.1, (0.85 if snow > 0.5 else 0.42) * smoothstep(0.0, 0.8, strength))
