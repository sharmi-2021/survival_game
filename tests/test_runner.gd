extends Node
## Plays the real stage without a window and checks the result.
##   godot --headless --path . res://tests/test_runner.tscn
## Add `-- touch camera` to run only those tests. Exit code 0 = all passed.

var _failed := 0
var _passed := 0
var _stage: ForestStage


func _ready() -> void:
	await get_tree().process_frame
	_test_settings()
	await _test_terrain()
	_stage = load("res://scenes/world/forest_stage.tscn").instantiate()
	add_child(_stage)
	await _stage.build(func(_v: float, _s: String) -> void: pass)
	_test_world()
	var only := OS.get_cmdline_user_args()
	for test: String in ["walk_and_run", "jump", "tree_blocks", "steep_rock", "wading", "camera", "touch", "pause", "fall_recovery"]:
		if only.is_empty() or test in only:
			await call("_test_" + test)
	print("\n%d passed, %d failed" % [_passed, _failed])
	get_tree().quit(1 if _failed else 0)


func check(ok: bool, what: String) -> void:
	if ok:
		_passed += 1
		print("  ok    ", what)
	else:
		_failed += 1
		printerr("  FAIL  ", what)


func ticks(count: int) -> void:
	for i in count:
		await get_tree().physics_frame


func release() -> void:
	for action in ["move_forward", "move_back", "move_left", "move_right", "run"]:
		Input.action_release(action)


func settle(at: Vector3, look: Vector3) -> void:
	release()
	_stage.player.teleport(at, look)
	await ticks(20)


# --- Tests ------------------------------------------------------------------------

func _test_settings() -> void:
	print("Settings")
	var kept := [GameSettings.path, GameSettings.quality, GameSettings.look_sensitivity, GameSettings.invert_y]
	GameSettings.path = "user://settings_test.cfg"
	GameSettings.quality = GameSettings.Quality.LOW
	GameSettings.look_sensitivity = 1.7
	GameSettings.invert_y = true
	GameSettings.save_to_disk()
	GameSettings.quality = GameSettings.Quality.HIGH
	GameSettings.look_sensitivity = 1.0
	GameSettings.invert_y = false
	GameSettings.load_from_disk()
	check(GameSettings.quality == GameSettings.Quality.LOW and is_equal_approx(GameSettings.look_sensitivity, 1.7) and GameSettings.invert_y, "options survive a save and load")
	var file := ConfigFile.new()
	file.set_value("video", "quality", 99)
	file.set_value("controls", "look_sensitivity", -5.0)
	file.save(GameSettings.path)
	GameSettings.load_from_disk()
	check(GameSettings.quality == GameSettings.Quality.HIGH and GameSettings.look_sensitivity >= 0.2, "broken values in the file are clamped")
	DirAccess.remove_absolute(GameSettings.path)
	GameSettings.path = kept[0]
	GameSettings.quality = kept[1]
	GameSettings.look_sensitivity = kept[2]
	GameSettings.invert_y = kept[3]


func _test_terrain() -> void:
	print("Terrain")
	var a := ForestTerrain.new()
	var b := ForestTerrain.new()
	a.setup(77)
	await a.compute_heights()
	b.setup(77)
	await b.compute_heights()
	var same := true
	for i in 200:
		var x := randf_range(-155, 155)
		var z := randf_range(-155, 155)
		same = same and a.height_at(x, z) == b.height_at(x, z)
	check(same, "the same seed gives the same land")
	b.setup(78)
	await b.compute_heights()
	check(a.height_at(40, 40) != b.height_at(40, 40), "another seed gives other land")
	var dry := true
	for z in range(-140, 90, 5):
		var x := a.river_x(z)
		dry = dry and a.height_at(x, z) < a.water_level(z) - 0.5
	check(not absf(ForestTerrain.FALL_Z) > 200 and dry, "the river bed lies below the water along its whole length")
	a.free()
	b.free()


func _test_world() -> void:
	print("World")
	var spawn := _stage.spawn_point()
	check(_stage.terrain.water_surface_at(spawn.x, spawn.z) == ForestTerrain.NO_WATER, "the player starts on dry land")
	check(_stage.vegetation.tree_positions.size() > 500, "forest has %d trees" % _stage.vegetation.tree_positions.size())
	var wet := 0
	for tree in _stage.vegetation.tree_positions:
		if _stage.terrain.shore_distance(tree.x, tree.z) < 1.0:
			wet += 1
	check(wet == 0, "no tree stands in the river")
	var space := _stage.get_world_3d().direct_space_state
	var worst := 0.0
	for i in 60:
		var x := randf_range(-120, 120)
		var z := randf_range(-120, 120)
		var from := Vector3(x, 100, z)
		var exclude: Array[RID] = [_stage.vegetation.get_node("Trunks").get_rid(), _stage.vegetation.get_node("Rocks").get_rid()]
		var query := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 140, Layers.WORLD, exclude)
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			worst = INF
		elif hit["collider"].is_in_group(&"ground"):
			worst = maxf(worst, absf(hit["position"].y - _stage.terrain.height_at(x, z)))
	check(worst < 0.05, "collision matches the height function (worst gap %.3f m)" % worst)


func _open_ground() -> Array:
	var from := _stage.spawn_point()
	return [from, from + Vector3(0, 0, -30)]


func _test_walk_and_run() -> void:
	print("Walking and running")
	var place := _open_ground()
	await settle(place[0], place[1])
	var player := _stage.player
	check(player.is_on_floor(), "the player stands on the ground")
	var start := player.global_position
	Input.action_press("move_forward")
	await ticks(90)
	var walk := player.horizontal_speed()
	var moved := player.global_position - start
	check(moved.z < -1.5 and absf(walk - PlayerController.WALK_SPEED) < 0.5, "W walks towards where the camera looks (%.2f m/s)" % walk)
	Input.action_press("run")
	await ticks(60)
	var run := player.horizontal_speed()
	check(run > PlayerController.RUN_SPEED * 0.8, "Shift runs (%.2f m/s)" % run)
	release()
	await ticks(40)
	check(player.horizontal_speed() < 0.1, "the player stops when the keys are released")
	await settle(place[0], place[1])
	Input.action_press("move_forward")
	Input.action_press("move_right")
	await ticks(60)
	check(player.horizontal_speed() < PlayerController.WALK_SPEED * 1.08, "walking diagonally is not faster")
	release()


func _press_jump() -> void:
	var event := InputEventAction.new()
	event.action = "jump"
	event.pressed = true
	Input.parse_input_event(event)
	var up := InputEventAction.new()
	up.action = "jump"
	Input.parse_input_event(up)


func _test_jump() -> void:
	print("Jumping")
	var place := _open_ground()
	await settle(place[0], place[1])
	var player := _stage.player
	var ground := player.global_position.y
	var top := ground
	_press_jump()
	for i in 20:
		await ticks(1)
		top = maxf(top, player.global_position.y)
	_press_jump()          # in the air: must be ignored
	var second := top
	for i in 50:
		await ticks(1)
		second = maxf(second, player.global_position.y)
	check(absf(top - ground - PlayerController.JUMP_HEIGHT) < 0.2, "a jump reaches %.2f m" % (top - ground))
	check(second <= top + 0.25, "no double jump")
	await ticks(20)
	check(player.is_on_floor(), "the player lands again")


func _test_tree_blocks() -> void:
	print("Collision")
	var player := _stage.player
	var tested := false
	for tree in _stage.vegetation.tree_positions:
		var clear := _stage.terrain.normal_at(tree.x, tree.z).y > 0.98 and _stage.terrain.shore_distance(tree.x, tree.z) > 12.0
		if not clear or absf(tree.x) > 110 or absf(tree.z) > 110:
			continue
		var alone := true
		for other in _stage.vegetation.tree_positions:
			if other != tree and other.distance_to(tree) < 4.5:
				alone = false
		if not alone:
			continue
		var from := tree + Vector3(0, 0, 3)
		from.y = _stage.terrain.height_at(from.x, from.z) + 0.1
		await settle(from, tree)
		Input.action_press("move_forward")
		Input.action_press("run")
		await ticks(50)
		var gap := Vector2(player.global_position.x - tree.x, player.global_position.z - tree.z).length()
		release()
		check(gap > 0.4, "a trunk stops a running player (gap %.2f m)" % gap)
		tested = true
		break
	check(tested, "found a free-standing tree to run into")


func _test_steep_rock() -> void:
	var player := _stage.player
	var from := Vector3(-128, 0, 40)
	from.y = _stage.terrain.height_at(from.x, from.z) + 0.2
	await settle(from, from + Vector3(-20, 0, 0))
	Input.action_press("move_forward")
	Input.action_press("run")
	await ticks(600)
	release()
	check(absf(player.global_position.x) < ForestTerrain.PLAYABLE + 0.5, "the mountains keep the player on the map (x = %.0f)" % player.global_position.x)


func _test_wading() -> void:
	print("Water")
	var player := _stage.player
	var z := 30.0
	var x := _stage.terrain.river_x(z)
	await settle(Vector3(x, _stage.terrain.height_at(x, z) + 0.1, z), Vector3(x, 0, z + 20))
	check(player.water_depth > 0.6, "the river is %.2f m deep" % player.water_depth)
	check(player.surface_underfoot() == &"water", "footsteps know about water")
	Input.action_press("move_forward")
	Input.action_press("run")
	await ticks(50)
	check(player.horizontal_speed() < PlayerController.RUN_SPEED * 0.75, "wading is slow (%.2f m/s)" % player.horizontal_speed())
	release()
	var deepest := 0.0
	for i in 400:
		var px := randf_range(-60, 60)
		var pz := randf_range(-145, 130)
		var surface := _stage.terrain.water_surface_at(px, pz)
		if surface != ForestTerrain.NO_WATER:
			deepest = maxf(deepest, surface - _stage.terrain.height_at(px, pz))
	check(deepest < 1.45, "water never goes over the head (deepest %.2f m)" % deepest)


func _test_camera() -> void:
	print("Camera")
	var place := _open_ground()
	await settle(place[0], place[1])
	var rig := _stage.player.camera_rig
	rig.add_look(Vector2(0, 99999), 1.0)
	check(rig.pitch >= CameraRig.PITCH_MIN - 0.001, "looking down is limited")
	rig.add_look(Vector2(0, -99999), 1.0)
	check(rig.pitch <= CameraRig.PITCH_MAX + 0.001, "looking up is limited")
	var before := rig.zoom
	for i in 50:
		rig.add_zoom(0.4)
	check(rig.zoom == CameraRig.ZOOM_MAX, "zoom out is limited")
	rig.zoom = before
	await ticks(10)
	var lowest := INF
	for i in 24:
		rig.yaw = i * TAU / 24.0
		await ticks(3)
		var at := rig.camera.global_position
		lowest = minf(lowest, at.y - _stage.terrain.height_at(at.x, at.z))
	check(lowest > 0.0, "the camera never sinks into the ground (lowest %.2f m)" % lowest)


func _touch(finger: int, at: Vector2, pressed: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = finger
	event.position = at
	event.pressed = pressed
	Input.parse_input_event(event)


func _drag(finger: int, at: Vector2, relative: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.index = finger
	event.position = at
	event.relative = relative
	event.screen_relative = relative
	Input.parse_input_event(event)


func _test_touch() -> void:
	print("Touch controls")
	var place := _open_ground()
	GameSettings.touch_mode = GameSettings.TouchMode.ON
	GameSettings.changed.emit()
	await settle(place[0], place[1])
	var player := _stage.player
	var pads: TouchControls = _stage.get_node("Hud").find_children("*", "TouchControls", true, false)[0]
	check(pads.is_visible_in_tree(), "touch controls are shown")
	var to_screen := pads.get_viewport().get_final_transform()
	var thumb := pads.stick_home()
	_touch(0, to_screen * thumb, true)
	_drag(0, to_screen * (thumb + Vector2(0, -50)), Vector2(0, -50))
	await ticks(50)
	var speed := player.horizontal_speed()
	check(speed > 0.8 and speed < PlayerController.WALK_SPEED * 0.85, "pushing the stick half way walks slowly (%.2f m/s)" % speed)
	var yaw := player.camera_rig.yaw
	var look := Vector2(pads.size.x * 0.6, pads.size.y * 0.4)
	_touch(1, to_screen * look, true)
	_drag(1, to_screen * (look + Vector2(60, 0)), Vector2(60, 0))
	await ticks(3)
	check(player.camera_rig.yaw < yaw, "a second finger turns the camera while walking")
	var height := player.global_position.y
	_touch(2, to_screen * (pads.button_rects()["jump"] as Rect2).get_center(), true)
	await ticks(12)
	check(player.global_position.y > height + 0.5, "a third finger jumps")
	for finger in 3:
		_touch(finger, Vector2.ZERO, false)
	await ticks(60)
	check(player.horizontal_speed() < 0.1, "letting go stops the player")
	GameSettings.touch_mode = GameSettings.TouchMode.AUTO
	GameSettings.changed.emit()


func _test_pause() -> void:
	print("Pause")
	var hud: GameHud = _stage.get_node("Hud")
	var player := _stage.player
	Input.action_press("move_forward")
	await ticks(20)
	hud.pause()
	await get_tree().process_frame
	var at := player.global_position
	for i in 20:
		await get_tree().process_frame
	check(get_tree().paused and player.global_position == at, "the world stands still while paused")
	hud.resume()
	check(not get_tree().paused, "the game continues")
	release()


func _test_fall_recovery() -> void:
	print("Safety")
	_stage.player.global_position = Vector3(0, -60, 0)
	await ticks(30)
	check(_stage.player.global_position.distance_to(_stage.spawn_point()) < 2.0, "falling out of the world returns the player to the camp")
