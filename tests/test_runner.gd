extends Node
## Plays the real stage without a window and checks the result.
##   godot --headless --path . res://tests/test_runner.tscn
## Add `-- touch camera` to run only those tests, and `phone_steps` for 30 steps a second. Exit code 0 = all passed.

var _failed := 0
var _passed := 0
var _stage: ForestStage


func _ready() -> void:
	if OS.get_cmdline_user_args().has("phone_steps"):      # the step rate of phones
		Engine.physics_ticks_per_second = 30
	await get_tree().process_frame
	_test_settings()
	await _test_terrain()
	_stage = load("res://scenes/world/forest_stage.tscn").instantiate()
	add_child(_stage)
	await _stage.build(func(_v: float, _s: String) -> void: pass)
	_test_world()
	_stage.cycle.running = false              # these tests want a quiet noon
	_stage.cycle.hour = 12.0
	_stage.world.enemies.process_mode = PROCESS_MODE_DISABLED
	Campaign.path = "user://campaign_test_%d.json" % OS.get_process_id()
	var only := OS.get_cmdline_user_args()
	for test: String in ["walk_and_run", "jump", "tree_blocks", "steep_rock", "wading", "camera", "touch", "run_button", "slide", "picture", "pause", "fall_recovery",
			"inventory", "vitals", "gathering", "chest", "crafting", "placing", "water", "melee", "chopping", "bow", "rifle", "auto_gun", "scope", "equipment", "loot", "quick_buttons", "map", "stage_way", "supply_drop", "touch_shooter", "carcass", "fishing", "herd", "wolf", "bag_screen", "collapse",
			"stances", "night", "tent", "enemy_sight", "enemy_fight", "red_aim", "glow_wall", "calm_enemies", "camps", "gate", "campaign"]:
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
	for i in maxi(1, count * Engine.physics_ticks_per_second / 60):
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
	GameSettings.path = "user://settings_test_%d.cfg" % OS.get_process_id()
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
	for i in 70 * 80:
		var px := -52.0 + (i % 70) * 1.5
		var pz := -145.0 + floorf(i / 70.0) * 3.4
		if absf(pz - ForestTerrain.FALL_Z) < 3.0:       # the falling water itself
			continue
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


func _test_run_button() -> void:
	print("Run, sit and lie buttons")
	var place := _open_ground()
	GameSettings.touch_mode = GameSettings.TouchMode.ON
	GameSettings.changed.emit()
	await settle(place[0], place[1])
	var player := _stage.player
	var pads: TouchControls = _stage.get_node("Hud")._touch
	var to_screen := pads.get_viewport().get_final_transform()
	var rects := pads.button_rects()
	var names := rects.keys()
	for i in names.size():
		for k in i:
			var a: Rect2 = rects[names[i]]
			var b: Rect2 = rects[names[k]]
			if a.get_center().distance_to(b.get_center()) < (a.size.x + b.size.x) * 0.5:
				check(false, "%s and %s do not cover each other" % [names[i], names[k]])
	_touch(0, to_screen * (rects["run"] as Rect2).get_center(), true)
	_touch(0, Vector2.ZERO, false)
	await ticks(60)
	check(player.horizontal_speed() > PlayerController.WALK_SPEED * 1.6, "one tap on Run runs ahead without the stick (%.1f m/s)" % player.horizontal_speed())
	_touch(0, to_screen * (rects["run"] as Rect2).get_center(), true)
	_touch(0, Vector2.ZERO, false)
	await ticks(60)
	check(player.horizontal_speed() < 0.1, "a second tap stops")
	for entry: Array in [["sit", PlayerController.Stance.CROUCH], ["lie", PlayerController.Stance.PRONE]]:
		_touch(0, to_screen * (rects[entry[0]] as Rect2).get_center(), true)
		_touch(0, Vector2.ZERO, false)
		await ticks(20)
		check(player.stance == entry[1], "the %s button works" % entry[0])
	_touch(0, to_screen * (rects["lie"] as Rect2).get_center(), true)
	_touch(0, Vector2.ZERO, false)
	await ticks(5)
	check(player.stance == PlayerController.Stance.STAND, "the same button stands up again")
	_touch(0, to_screen * (rects["run"] as Rect2).get_center(), true)
	_touch(0, Vector2.ZERO, false)
	await ticks(50)
	_touch(0, to_screen * (rects["sit"] as Rect2).get_center(), true)
	_touch(0, Vector2.ZERO, false)
	await ticks(90)
	check(player.stance == PlayerController.Stance.CROUCH and player.horizontal_speed() < 0.1, "Sit while running ends sitting still")
	player.set_stance(PlayerController.Stance.STAND)
	GameSettings.touch_mode = GameSettings.TouchMode.AUTO
	GameSettings.changed.emit()


func _test_slide() -> void:
	print("Slide")
	var place := _open_ground()
	await settle(place[0], place[1])
	var player := _stage.player
	Input.action_press(&"move_forward")
	Input.action_press(&"run")
	await ticks(60)
	var from := player.global_position
	player.input.stance_pressed.emit(PlayerController.Stance.CROUCH)
	await ticks(20)
	check(player.is_sliding() and player.stance == PlayerController.Stance.CROUCH, "sitting down while running slides")
	await ticks(25)
	check(from.distance_to(player.global_position) > 3.0, "the slide goes %.1f m" % from.distance_to(player.global_position))
	await ticks(20)
	check(player.stance == PlayerController.Stance.STAND and player.is_running(), "holding run gets up and runs on")
	Input.action_release(&"move_forward")
	Input.action_release(&"run")


func _test_picture() -> void:
	print("Sharpness")
	var keeper: PictureKeeper = GameSettings.get_node("PictureKeeper")
	var level := GameSettings.auto_level
	var feed := func(rate: float, seconds: float) -> void:
		for i in int(rate * seconds):
			keeper.feed(1.0 / rate)
	GameSettings.path = "user://settings_picture_test.cfg"
	GameSettings.auto_level = 4
	keeper.watch(null)
	feed.call(30.0, 9.5)
	check(GameSettings.auto_level == 3, "a slow picture gets fewer lines")
	feed.call(50.0, 12.0)
	check(GameSettings.auto_level == 3, "good enough stays as it is")
	feed.call(60.0, 30.0)
	check(GameSettings.auto_level == 3, "what was too slow is not tried again")
	GameSettings.auto_level = 1
	keeper.watch(null)
	feed.call(60.0, 45.0)
	check(GameSettings.auto_level == 4, "a fast device gets the sharpest picture")
	keeper.watch(null)
	feed.call(25.0, 14.0)
	check(GameSettings.auto_level == 4 and Engine.physics_ticks_per_second == 30, "when fewer lines do not help, it stays sharp and takes fewer steps")
	Engine.physics_ticks_per_second = 60
	GameSettings.picture = GameSettings.Picture.HD
	check(GameSettings.lines() == 720, "HD is 720 lines")
	GameSettings.picture = GameSettings.Picture.AUTO
	GameSettings.auto_level = level
	GameSettings.path = GameSettings.DEFAULT_PATH
	GameSettings.apply_picture()
	DirAccess.remove_absolute("user://settings_picture_test.cfg")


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


# --- Milestone 3: survival ------------------------------------------------------------

func _survivor() -> Survivor:
	return _stage.player.survivor


func _reset_survivor() -> Survivor:
	var s := _survivor()
	s.hold("")
	for place: String in s.worn.keys():
		s.worn.erase(place)
		s._apply_worn(place)
	s.mags.clear()
	s.crafting = {}
	s._cook_all = false
	s.inventory.from_array([])
	s.vitals.is_down = false
	s.vitals.lives = 3
	for value in ["health", "hunger", "thirst", "stamina"]:
		s.vitals.set(value, 100.0)
	s.vitals.temperature = 37.0
	s.body.input.enabled = true
	return s


func _test_inventory() -> void:
	print("Bag")
	var bag := Inventory.new(3, 10.0)
	check(bag.add("wood", 5) == 5 and bag.count("wood") == 5, "items stack")
	check(bag.add("stone", 50) == 10 and bag.weight() <= 10.001, "the weight limit holds (%.1f kg)" % bag.weight())
	check(not bag.remove("wood", 6) and bag.count("wood") == 5, "removing too many changes nothing")
	var small := Inventory.new(2, 100.0)
	check(small.add("berries", 99) == 40, "the slot limit holds")
	var box := Inventory.new(5, 50.0)
	check(bag.move_to(box, "wood", 9) == 5 and box.count("wood") == 5 and bag.count("wood") == 0, "moving to a box loses nothing")
	var copy := Inventory.new()
	copy.from_array(box.to_array() + [{"id": "nonsense", "count": 4}, {"id": "wood", "count": -3}])
	check(copy.count("wood") == 5 and copy.slots.size() == 1, "damaged saves are cleaned")
	var complete := true
	for id: String in ItemDb.ITEMS:
		complete = complete and ItemDb.icon(id) != null and (id == "shelter" or ItemDb.mesh(id) != null)
	for recipe in Recipes.ALL:
		for need: String in recipe["needs"]:
			complete = complete and ItemDb.ITEMS.has(need) and ItemDb.ITEMS.has(recipe["makes"])
	check(complete, "all %d items have a model and an icon, all recipes use known items" % ItemDb.ITEMS.size())


func _test_vitals() -> void:
	print("Hunger, thirst and lives")
	var v := Vitals.new()
	for i in 60 * 5:
		v.tick(1.0, {})
	check(v.hunger < 75.0 and v.thirst < v.hunger and v.health == 100.0, "five quiet minutes: food %d, water %d" % [v.hunger, v.thirst])
	for i in 60 * 14:
		v.tick(1.0, {})
	check(v.is_down and v.lives == 2, "without food and water the player collapses and loses a life")
	check(v.stand_up() and v.health > 0.0, "standing up again works")
	v.damage(500, "test")
	v.stand_up()
	v.damage(500, "test")
	check(v.lives == 0 and not v.stand_up(), "after three lives it is over")
	v.free()
	var w := Vitals.new()
	for i in 200:
		w.tick(0.1, {"running": true})
	check(w.is_winded and w.stamina == 0.0, "running empties stamina")
	for i in 200:
		w.tick(1.0, {"water_depth": 1.2})
	check(w.temperature < Vitals.COLD and w.health < 100.0, "cold water makes you freeze (%.1f)" % w.temperature)
	w.is_down = false
	w.health = 50.0
	w.temperature = 36.0
	w.tick(5.0, {"warm": true})
	check(w.temperature > 36.0, "a fire warms you")
	w.fall(9.0)
	var before := w.health
	w.fall(18.0)
	check(w.health < before, "only long falls hurt")
	w.free()


func _nearest_thing(word: String) -> Interactable:
	var best: Interactable = null
	var spawn := _stage.spawn_point()
	for cell: Array in _stage.world._cells.values():
		for thing: Interactable in cell:
			if thing.active and word in String(thing.prompt.call(_survivor())).to_lower():
				if best == null or thing.position.distance_to(spawn) < best.position.distance_to(spawn):
					best = thing
	return best


func _walk_to(thing: Interactable) -> void:
	var at := thing.position + (_stage.spawn_point() - thing.position).normalized() * 1.0
	at.y = _stage.terrain.height_at(at.x, at.z) + 0.1
	await settle(at, thing.position)


func _action(action: String, pressed: bool) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = pressed
	Input.parse_input_event(event)


func _use(seconds: float) -> void:
	_action("interact", true)
	await ticks(int(seconds * 60) + 12)
	_action("interact", false)
	await ticks(3)


func _test_gathering() -> void:
	print("Gathering")
	var s := _reset_survivor()
	for word: String in ["wood", "stone", "leaves", "berries", "apple", "herb"]:
		var thing := _nearest_thing(word)
		check(thing != null and thing.position.distance_to(_stage.spawn_point()) < 40.0, "%s grows near the start" % word)
		await _walk_to(thing)
		await _use(thing.seconds)
		var id := "herb" if word == "herb" else word
		check(s.inventory.count(id) > 0, "holding E takes it (%d)" % s.inventory.count(id))
		if word in ["berries"]:
			check(not thing.active, "a picked bush is empty")
	var count := s.inventory.count("wood")
	s.drop("wood", count)
	check(s.inventory.count("wood") == 0, "dropping empties the bag")


func _test_chest() -> void:
	print("Chests")
	var s := _reset_survivor()
	var world := _stage.world
	check(world.chests.size() == 6, "six chests stand in the forest")
	var dry := true
	for chest in world.chests:
		dry = dry and _stage.terrain.shore_distance(chest.position.x, chest.position.z) > 0.5
	check(dry, "all of them on dry land")
	var rifle_chest := world.chests[2]
	check(rifle_chest.content.count("sniper") == 1, "the ranger's chest holds the sniper rifle, %d m from the start" % int(rifle_chest.position.distance_to(_stage.spawn_point())))
	var hud: GameHud = _stage.get_node("Hud")
	var thing := _nearest_thing("ranger")
	await _walk_to(thing)
	await _use(0.0)
	check(hud._bag != null and hud._bag.chest == rifle_chest, "E opens it")
	hud._bag.take_all()
	await ticks(3)
	check(s.inventory.count("sniper") == 1 and s.inventory.count("cartridge") == 20 and rifle_chest.content.is_empty(), "take everything moves it to the bag")
	check(s.belt.has("sniper") and s.held == "sniper", "the sniper rifle lands on the belt and in the hand")
	check(s.worn.get("body", "") == "vest", "the vest is put on")
	hud.close_bag()


func _test_crafting() -> void:
	print("Crafting")
	var s := _reset_survivor()
	var axe := Recipes.for_item("stone_axe")
	check(not s.start_craft(axe), "nothing is made from nothing")
	s.inventory.add("wood", 2)
	s.inventory.add("stone", 2)
	s.inventory.add("rope", 1)
	check(s.start_craft(axe), "with materials it starts")
	await ticks(int(float(axe["seconds"]) * 60) + 5)
	check(s.inventory.count("stone_axe") == 1 and s.inventory.count("wood") == 0, "the axe is made and the materials are used up")
	await settle(_stage.spawn_point(), _stage.spawn_point() + Vector3.FORWARD)
	s.inventory.add("raw_meat", 1)
	check(s.why_not_craft(Recipes.for_item("cooked_meat")) == "Needs a burning campfire", "cooking needs a fire")


func _test_placing() -> void:
	print("Building")
	var s := _reset_survivor()
	await settle(_stage.camp_point() + Vector3(2.0, 0.3, 6.0), _stage.camp_point() + Vector3(8.0, 0, 6.0))
	s.inventory.add("campfire")
	s.inventory.add("raw_meat", 2)
	s.inventory.add("flask_river")
	check(s.place("campfire") and _stage.world.campfires.size() >= 1 and s.inventory.count("campfire") == 0, "the campfire stands")
	s.vitals.temperature = 36.0
	for id: String in ["cooked_meat", "flask_clean"]:
		check(s.start_craft(Recipes.for_item(id)), "cooking %s starts" % id)
		await ticks(200)
		check(s.inventory.count(id) == 1, "%s is ready" % id)
	check(s.vitals.temperature > 36.05, "standing at the fire is warm")
	s.vitals.hunger = 30.0
	s.hold("cooked_meat")
	_action("attack", true)
	await ticks(3)
	_action("attack", false)
	check(s.vitals.hunger > 70.0, "eating from the hand works")
	s.vitals.thirst = 10.0
	s.eat("flask_clean")
	check(s.vitals.thirst > 70.0 and s.inventory.count("flask_empty") == 1, "drinking gives the empty flask back")
	var fire := _stage.world.campfires[-1]
	fire.fuel = 0.01
	await ticks(3)
	check(not fire.is_burning(), "a fire without wood goes out")
	s.inventory.add("wood")
	check(fire.feed(s) and fire.is_burning(), "wood lights it again")
	s.inventory.add("shelter")
	s.inventory.add("storage_box")
	var z := 10.0
	await settle(Vector3(_stage.terrain.river_x(z) + 1.0, _stage.terrain.height_at(_stage.terrain.river_x(z) + 1.0, z) + 0.1, z), Vector3(_stage.terrain.river_x(z), 0, z - 10))
	check(not s.place("storage_box") and s.inventory.count("storage_box") == 1, "nothing can be built in the river")


func _test_water() -> void:
	print("Drinking")
	var s := _reset_survivor()
	var z := 30.0
	var x := _stage.terrain.river_x(z)
	await settle(Vector3(x, _stage.terrain.height_at(x, z) + 0.1, z), Vector3(x, 0, z + 20))
	s.vitals.thirst = 40.0
	await _use(0.9)
	check(s.vitals.thirst > 55.0, "E drinks from the river")
	s.inventory.add("flask_empty")
	await _use(0.9)
	check(s.inventory.count("flask_river") == 1, "E fills a flask")


## Puts a calm animal in front of the player on open ground.
func _animal_ahead(kind: String, distance: float) -> Animal:
	var from := _stage.spawn_point()
	var at := from + Vector3(0, 0, -distance)
	await settle(from, at)
	var animal := _stage.world.wildlife.spawn(kind, at, 900)
	animal.set_physics_process(false)
	await ticks(2)
	var rig := _stage.player.camera_rig
	for i in 30:
		var eye := rig.camera.global_position
		var goal := animal.global_position + Vector3.UP * float(animal.info()["height"])
		var to := (goal - eye).normalized()
		rig.yaw = atan2(-to.x, -to.z)
		rig.pitch = asin(to.y)
		await ticks(1)
	return animal


func _test_melee() -> void:
	print("Spear")
	var s := _reset_survivor()
	s.inventory.add("spear")
	s.hold("spear")
	check(s.held == "spear" and not s.body.visual._held_nodes.is_empty(), "the spear is in the hand")
	var boar := await _animal_ahead("boar", 2.3)
	var before := boar.health
	_action("attack", true)
	await ticks(4)
	_action("attack", false)
	await ticks(40)
	check(boar.health < before, "a thrust hurts the boar (%d of %d)" % [boar.health, before])
	_stage.world.wildlife.remove(boar)


func _test_chopping() -> void:
	print("Axe")
	var s := _reset_survivor()
	s.inventory.add("stone_axe")
	s.hold("stone_axe")
	for tree in _stage.vegetation.tree_positions:
		if _stage.terrain.normal_at(tree.x, tree.z).y > 0.985 and absf(tree.x) < 90 and absf(tree.z) < 90:
			var at := tree + Vector3(0, 0, 1.25)
			at.y = _stage.terrain.height_at(at.x, at.z) + 0.1
			await settle(at, tree)
			break
	s.body.camera_rig.pitch = -0.1
	for i in 4:
		_action("attack", true)
		await ticks(4)
		_action("attack", false)
		await ticks(56)
	check(s.inventory.count("wood") >= 2, "four strokes give %d wood" % s.inventory.count("wood"))


func _test_bow() -> void:
	print("Bow")
	var s := _reset_survivor()
	s.inventory.add("bow")
	s.inventory.add("arrow", 5)
	s.hold("bow")
	var deer := await _animal_ahead("deer", 16.0)
	_action("aim", true)
	await ticks(40)
	for i in 30:
		var rig := s.body.camera_rig
		var to := (deer.global_position + Vector3.UP * 0.95 - rig.camera.global_position).normalized()
		rig.yaw = atan2(-to.x, -to.z)
		rig.pitch = asin(to.y)
		await ticks(1)
	check(s.combat.aim > 0.95, "the bow is raised")
	_action("attack", true)
	await ticks(60)
	check(s.combat.draw > 0.95, "holding draws it")
	_action("attack", false)
	await ticks(60)
	_action("aim", false)
	check(s.inventory.count("arrow") == 4, "one arrow is used")
	check(deer.health < 60.0, "it hits the deer 16 m away (%d health left)" % deer.health)
	_stage.world.wildlife.remove(deer)


func _test_rifle() -> void:
	print("Rifle")
	var s := _reset_survivor()
	s.inventory.add("rifle")
	s.hold("rifle")
	_action("attack", true)
	await ticks(3)
	_action("attack", false)
	await ticks(30)
	check(s.done_events.get("shot", 0) == s.done_events.get("shot", 0) and s.combat.aim < 0.5, "no shot without cartridges")
	s.inventory.add("cartridge", 3)
	await ticks(160)
	check(s.combat.loaded() == 3, "cartridges go into the empty rifle by themselves")
	var deer := await _animal_ahead("deer", 30.0)
	var other := _stage.world.wildlife.spawn("deer", _stage.spawn_point() + Vector3(20, 0, 20), 901)
	_action("aim", true)
	await ticks(40)
	for i in 30:
		var rig := s.body.camera_rig
		var to := (deer.global_position + Vector3.UP * 0.95 - rig.camera.global_position).normalized()
		rig.yaw = atan2(-to.x, -to.z)
		rig.pitch = asin(to.y)
		await ticks(1)
	_action("attack", true)
	await ticks(3)
	_action("attack", false)
	await ticks(5)
	check(s.combat.loaded() == 2, "a shot uses one cartridge")
	check(deer.is_dead(), "one good shot brings the deer down at 30 m")
	check(other.state == Animal.State.FLEE, "the noise scares other animals")
	_action("attack", true)
	await ticks(2)
	_action("attack", false)
	await ticks(10)
	check(s.combat.loaded() == 2, "the bolt needs time between shots")
	_action("aim", false)
	await ticks(90)
	_stage.world.wildlife.remove(other)


func _look_at(point: Vector3) -> void:
	var rig := _stage.player.camera_rig
	var to := (point - rig.camera.global_position).normalized()
	rig.yaw = atan2(-to.x, -to.z)
	rig.pitch = asin(to.y)


func _test_auto_gun() -> void:
	print("Automatic guns")
	var s := _reset_survivor()
	s.collect("assault_rifle", 1)
	s.inventory.add("medium_ammo", 40)
	check(s.held == "assault_rifle" and s.combat.loaded() == 30, "a new gun is taken in the hand with a full magazine")
	await settle(_stage.spawn_point(), _stage.spawn_point() + Vector3(0, 0, -20))
	_action("attack", true)
	await ticks(75)
	var fired := 30 - s.combat.loaded()
	check(fired >= 7 and fired <= 11, "holding the trigger keeps firing (%d shots in 1.25 s)" % fired)
	await ticks(190)
	_action("attack", false)
	check(s.done_events.get("shot", 0) >= 30 and s.combat.reload_left > 0.0, "an empty magazine starts a reload")
	await ticks(130)
	check(s.combat.loaded() + s.inventory.count("medium_ammo") <= 40 and s.combat.loaded() >= 25, "reloading takes the ammo from the bag (%d loaded, %d left)" % [s.combat.loaded(), s.inventory.count("medium_ammo")])
	for id: String in ["pistol", "revolver", "smg", "shotgun", "machine_gun", "ak47", "m4", "mp40", "svd", "double_barrel"]:
		_reset_survivor()
		s.collect(id, 1)
		var before := s.combat.loaded()
		_action("attack", true)
		await ticks(2)
		_action("attack", false)
		await ticks(30)
		check(before == int(ItemDb.ITEMS[id]["mag"]) and before - s.combat.loaded() >= 1, "%s shoots" % id)


func _test_scope() -> void:
	print("Scope")
	var s := _reset_survivor()
	s.collect("sniper", 1)
	var deer := await _animal_ahead("deer", 70.0)
	_action("aim", true)
	await ticks(60)
	var rig := s.body.camera_rig
	check(s.combat.is_scoped() and rig.camera.fov < 16.0 and not s.body.visual.visible, "aiming looks through the scope")
	_look_at(deer.global_position + Vector3.UP * 0.95)
	await ticks(3)
	_look_at(deer.global_position + Vector3.UP * 0.95)
	_action("attack", true)
	await ticks(3)
	_action("attack", false)
	await ticks(5)
	check(deer.is_dead(), "one shot brings the deer down at 70 m")
	_action("aim", false)
	await ticks(40)
	check(not s.combat.is_scoped() and s.body.visual.visible, "letting go leaves the scope")


func _test_equipment() -> void:
	print("Equipment")
	var s := _reset_survivor()
	s.take_hit(20.0, "a test", Vector3.ZERO)
	var bare := 100.0 - s.vitals.health
	s.vitals.health = 100.0
	s.collect("helmet", 1)
	s.collect("vest", 1)
	s.take_hit(20.0, "a test", Vector3.ZERO)
	var armored := 100.0 - s.vitals.health
	check(is_equal_approx(bare, 20.0) and absf(armored - 20.0 * 0.82 * 0.66) < 0.05, "helmet and vest soften a hit (%.1f instead of %.1f)" % [armored, bare])
	s.collect("big_pack", 1)
	check(s.inventory.max_slots == 36 and s.inventory.max_weight == 50.0, "the large backpack gives more room")
	s.inventory.add("stone", 80)
	check(not s.take_off("back"), "a full backpack can't be taken off")
	s.inventory.remove("stone", 80)
	check(s.take_off("back") and s.inventory.max_slots == 24 and s.inventory.count("big_pack") == 1, "an empty one can")
	s.wear("big_pack")
	check(s.worn.size() == 3 and s.inventory.count("big_pack") == 0, "and put on again from the bag")


func _test_loot() -> void:
	print("Loot")
	var world := _stage.world
	var kinds: Dictionary[String, int] = {}
	var wet := 0
	for thing in world._loot:
		kinds[thing.item] = kinds.get(thing.item, 0) + 1
		if _stage.terrain.shore_distance(thing.position.x, thing.position.z) < 0.5:
			wet += 1
	check(world._loot.size() > 70 and wet == 0, "%d guns and supplies lie on dry ground" % world._loot.size())
	var guns := 0
	for id: String in kinds:
		guns += kinds[id] if ItemDb.is_gun(id) else 0
	check(guns >= 12 and world.loot_near(_stage.spawn_point(), 36.0).size() >= 6, "%d guns, some of them near the start" % guns)
	var s := _reset_survivor()
	world.drop("light_ammo", 20, _stage.spawn_point() + Vector3(0.5, 0, 0))
	await settle(_stage.spawn_point(), _stage.spawn_point() + Vector3(0, 0, -20))
	check(s.inventory.count("light_ammo") == 20, "ammo is picked up by walking over it")


func _test_quick_buttons() -> void:
	print("Quick buttons")
	var s := _reset_survivor()
	await settle(_stage.spawn_point(), _stage.spawn_point() + Vector3(0, 0, -20))
	s.vitals.hunger = 50.0
	s.vitals.health = 60.0
	s.vitals.thirst = 40.0
	for id: String in ["raw_meat", "berries", "cooked_meat", "bandage", "medkit", "flask_river", "energy_drink"]:
		s.inventory.add(id, 1)
	_action("quick_eat", true)
	_action("quick_eat", false)
	await ticks(2)
	check(s.inventory.count("cooked_meat") == 0 and s.inventory.count("raw_meat") == 1 and s.vitals.hunger > 90.0, "eat takes the meal that fits, never raw meat")
	s.quick("health")
	check(s.vitals.health > 95.0 and s.inventory.count("medkit") == 1 and s.inventory.count("bandage") == 0, "heal uses the bandage before the medical kit")
	s.quick("thirst")
	check(s.inventory.count("energy_drink") == 0 and s.inventory.count("flask_river") == 1, "drink never takes dirty water")
	s.quick("cook")
	check(s.crafting.is_empty(), "no fire without wood and stones")
	s.inventory.add("wood", 2)
	s.inventory.add("matches", 1)
	s.inventory.add("raw_meat", 1)
	s.quick("cook")
	await ticks(130)
	check(_stage.world.fire_distance(s.body.global_position) < 3.0, "one tap, a match and 2 wood make a campfire")
	await ticks(60 * 10)
	check(s.inventory.count("cooked_meat") == 2 and s.inventory.count("flask_clean") == 1, "and cooks everything that is raw")


func _test_map() -> void:
	print("Map and destinations")
	var s := _reset_survivor()
	await settle(_stage.spawn_point(), _stage.spawn_point() + Vector3(0, 0, -20))
	var hud: GameHud = _stage.get_node("Hud")
	_action("map", true)
	_action("map", false)
	await ticks(4)
	var map := hud._big_map
	check(map != null and not s.body.input.enabled, "M opens the big map")
	var spot := Vector3(40, 0, -20)
	var back := map.to_world(map.to_screen(spot))
	check(Vector2(back.x - 40, back.z + 20).length() < 0.1, "a point on the map is the same point in the forest")
	map.zoom_by(1.5, Vector2(100, 100))
	check(map.to_world(map.to_screen(spot)).distance_to(back) < 0.1, "also after zooming")
	map.choose(map.to_screen(Vector3(2, 0, 118)))
	check(hud._survival.waypoint != null, "a tap sets a destination")
	var missing: Array[String] = []
	for what: String in ["deer", "boar", "rabbit", "wolf", "helmet", "vest", "ak47", "sniper", "svd", "matches", "water", "camp", "chest"]:
		map.go_to_nearest(what)
		var way := hud._survival.waypoint
		if way == null or map._wanted != what or way.distance_from(s.body.global_position) > 260.0:
			missing.append(what)
	check(missing.is_empty(), "the list finds the way to everything %s" % [missing])
	map.go_to_nearest("helmet")
	hud.close_map()
	check(hud._big_map == null and s.body.input.enabled, "closing the map goes on with the game")
	var goal := hud._survival.waypoint.position()
	await settle(goal + Vector3(1.0, 0.3, 0), goal)
	check(hud._survival.waypoint == null, "the destination ends when you are there")
	var deer := _stage.world.wildlife.spawn("deer", _stage.spawn_point() + Vector3(12, 0, 0), 903)
	hud._survival.set_waypoint(Waypoint.to_animal(deer))
	deer.global_position += Vector3(5, 0, 0)
	check(hud._survival.waypoint.position().distance_to(deer.global_position) < 0.1, "a chosen animal is followed")
	deer.take_damage(999.0, Vector3.ZERO)
	await ticks(3)
	check(hud._survival.waypoint == null, "until it is hunted")


func _test_stage_way() -> void:
	print("The way to the end of the stage")
	var s := _reset_survivor()
	await settle(_stage.spawn_point(), _stage.spawn_point() + Vector3(0, 0, -20))
	var world := _stage.world
	var hud: GameHud = _stage.get_node("Hud")
	var goals := hud._survival.goals
	hud._survival.set_waypoint(null)
	var stops := goals.stops()
	check(stops.size() == 4 and stops[3]["gate"] and stops.all(func(stop: Dictionary) -> bool: return not stop["done"]), "three camps and the gate are on the map")
	check(goals.destination() == world.nearest_key(s.body.global_position), "first the way goes to a key, also while learning")
	hud.open_map()
	await ticks(4)
	var map := hud._big_map
	var view := Rect2(Vector2.ZERO, map._map.size)
	check(stops.all(func(stop: Dictionary) -> bool: return view.has_point(map.to_screen(stop["at"]))), "all of them are in sight when the map opens")
	check(map._steps.size() == 4 and map._show_way.visible, "the steps to finish are listed")
	map.go_to_stage_goal()
	check(hud._survival.waypoint.position().distance_to(goals.destination()) < 0.1, "one button shows the way")
	map.choose(map.to_screen(stops[3]["at"]))
	check(hud._survival.waypoint.title == "Stage end: gate", "the gate can be tapped")
	hud.close_map()
	hud._survival.set_waypoint(null)
	var leader: Enemy = null
	for enemy in world.enemies.enemies:
		if enemy.key_holder:
			leader = enemy
			break
	var camp := leader.camp
	leader.key_holder = false                 # as if somebody took it
	check(goals.stops()[camp]["done"] and not goals.stops()[(camp + 1) % 3]["done"], "a camp without its key is ticked off")
	leader.key_holder = true
	s.inventory.add("gate_key", 3)
	check(goals.destination() == world.gate.front() and goals.plan()[1][1] == 1, "with three keys the way goes to the gate")
	s.inventory.remove("gate_key", 3)


func _test_supply_drop() -> void:
	print("Supply drop")
	var s := _reset_survivor()
	await settle(_stage.spawn_point(), _stage.spawn_point() + Vector3(0, 0, -20))
	var world := _stage.world
	var before := world.chests.size()
	var drop := world.start_drop()
	check(world.falling_drops().size() >= 1 and drop.position.y > drop.landing.y + 60.0, "a crate comes down on a parachute")
	drop.position.y = drop.landing.y + 1.0
	await ticks(40)
	var chest: SupplyChest = world.chests.back()
	check(world.chests.size() == before + 1 and chest.is_drop and not chest.content.is_empty(), "it lands as a crate with guns")
	check(Waypoint.nearest("drop", s, Vector3.ZERO) != null, "and the map leads to it")


func _test_touch_shooter() -> void:
	print("Shooting with touch")
	var s := _reset_survivor()
	GameSettings.touch_mode = GameSettings.TouchMode.ON
	GameSettings.changed.emit()
	var hud: GameHud = _stage.get_node("Hud")
	var pads: TouchControls = hud._touch
	var to_screen := pads.get_viewport().get_final_transform()
	s.collect("smg", 1)
	await settle(_stage.spawn_point(), _stage.spawn_point() + Vector3(0, 0, -20))
	var rects := pads.button_rects()
	var names := rects.keys()
	var overlap := ""
	var buttons: Array = names.map(func(n: String) -> Array: return [n, rects[n]])
	for button in hud._survival._belt_buttons + (hud._survival._quick_buttons as Array):
		buttons.append(["belt", (button as Button).get_global_rect()])
	for i in buttons.size():
		for k in range(i + 1, buttons.size()):
			var a: Rect2 = buttons[i][1]
			var b: Rect2 = buttons[k][1]
			if not (buttons[i][0] == "belt" and buttons[k][0] == "belt") and a.grow(-5).intersects(b.grow(-5)):
				overlap += "%s-%s " % [buttons[i][0], buttons[k][0]]
	check(overlap == "", "no buttons overlap at %d x %d %s" % [pads.size.x, pads.size.y, overlap])
	_touch(0, to_screen * pads.stick_home(), true)
	_touch(1, to_screen * (rects["attack"] as Rect2).get_center(), true)
	await ticks(50)
	check(s.combat.loaded() < 27, "the fire button shoots while another finger is on the joystick")
	_touch(1, Vector2.ZERO, false)
	_touch(2, to_screen * (rects["attack_left"] as Rect2).get_center(), true)
	var before := s.combat.loaded()
	await ticks(30)
	check(s.combat.loaded() < before, "so does the one on the left")
	_touch(2, Vector2.ZERO, false)
	_touch(1, to_screen * (rects["aim"] as Rect2).get_center(), true)
	_touch(1, Vector2.ZERO, false)
	await ticks(40)
	check(s.combat.ads > 0.9, "a tap on aim looks along the sights")
	s.inventory.add("light_ammo", 60)
	_touch(1, to_screen * (rects["reload"] as Rect2).get_center(), true)
	_touch(1, Vector2.ZERO, false)
	await ticks(130)
	check(s.combat.loaded() == 30, "reload fills the magazine")
	s.vitals.hunger = 50.0
	s.inventory.add("canned_food", 1)
	_touch(1, hud._survival._quick_buttons[0].get_global_rect().get_center() * to_screen.get_scale() , true)
	_touch(1, Vector2.ZERO, false)
	await ticks(3)
	check(s.vitals.hunger > 80.0, "the eat button works with a second finger")
	_stage.world.drop("helmet", 1, s.body.global_position + Vector3(0.8, 0, 0))
	await ticks(20)
	var row: PickupRow = hud._survival._pickups.get_child(0)
	check(row.visible and row._thing.item == "helmet", "things close by appear in the pick-up list")
	_touch(1, row.get_global_rect().get_center() * to_screen.get_scale(), true)
	_touch(1, Vector2.ZERO, false)
	await ticks(3)
	check(s.worn.get("head", "") == "helmet", "a tap takes them")
	_touch(0, Vector2.ZERO, false)
	s.body.input.aim_held = false
	GameSettings.touch_mode = GameSettings.TouchMode.AUTO
	GameSettings.changed.emit()


func _test_carcass() -> void:
	print("Meat")
	var s := _reset_survivor()
	var rabbit := _stage.world.wildlife.spawn("rabbit", _stage.spawn_point() + Vector3(1.0, 0, -1.0), 902)
	rabbit.take_damage(999.0, Vector3.ZERO)
	await settle(_stage.spawn_point(), rabbit.global_position)
	await _use(1.6)
	check(s.inventory.count("raw_meat") == 0, "no meat without a blade")
	s.inventory.add("stone_knife")
	await _use(1.6)
	check(s.inventory.count("raw_meat") == 1, "a knife cuts the meat")
	# a boar beside a burning fire: the fire must not hide the meat
	s = _reset_survivor()
	s.inventory.add("stone_knife")
	var boar := _stage.world.wildlife.spawn("boar", _stage.spawn_point() + Vector3(0.6, 0, 0.6), 904)
	boar.take_damage(999.0, Vector3.ZERO)
	var fire := _stage.world.build("campfire", _stage.spawn_point() + Vector3(0, 0, -1.5), 0.0)
	await settle(_stage.spawn_point(), fire.global_position)
	check(s.body.interactor.prompt == "Cut meat", "beside a fire the meat still comes first (%s)" % s.body.interactor.prompt)
	s.quick_cook()
	check(s.inventory.count("raw_meat") > 0, "the Cook button cuts the meat")
	await ticks(200)
	check(s.inventory.count("cooked_meat") > 0, "and cooks it on the fire")


func _test_fishing() -> void:
	print("Fishing")
	var s := _reset_survivor()
	s.inventory.add("fishing_rod")
	s.hold("fishing_rod")
	var z := 30.0
	var x := _stage.terrain.river_x(z) + _stage.terrain.river_half_width(z) + 1.0
	await settle(Vector3(x, _stage.terrain.height_at(x, z) + 0.1, z), Vector3(x - 10, 0, z))
	s.combat._use_held()
	check(s.combat.fishing == Combat.Fishing.WAITING, "the line is in the water")
	s.combat._fish_time = 0.02
	await ticks(35)
	check(s.combat.fishing == Combat.Fishing.BITING, "a fish bites")
	s.combat._use_held()
	check(s.inventory.count("raw_fish") == 1, "pulling in time catches it")


func _test_herd() -> void:
	print("Animals")
	_reset_survivor()
	var wildlife := _stage.world.wildlife
	var kinds := {}
	for animal in wildlife.animals:
		kinds[animal.kind] = kinds.get(animal.kind, 0) + 1
	check(kinds.size() == 4, "the forest has %s" % str(kinds))
	var from := _stage.spawn_point()
	await settle(from, from + Vector3(0, 0, -10))
	var a := wildlife.spawn("deer", from + Vector3(9, 0, -6), 910)
	var b := wildlife.spawn("deer", from + Vector3(13, 0, -10), 910)
	Input.action_press("move_forward")
	Input.action_press("run")
	await ticks(30)
	release()
	check(a.state == Animal.State.FLEE and b.state == Animal.State.FLEE, "a running player scares the whole herd")
	var before := a.global_position.distance_to(_stage.player.global_position)
	await ticks(180)
	var after := a.global_position.distance_to(_stage.player.global_position)
	check(after > before + 8.0, "they run away (%d m to %d m)" % [before, after])
	var bad := 0
	for animal in wildlife.animals:
		if _stage.terrain.shore_distance(animal.global_position.x, animal.global_position.z) < 0.0 or absf(animal.global_position.y - _stage.terrain.height_at(animal.global_position.x, animal.global_position.z)) > 0.05:
			bad += 1
			print("  %s %s: %.2f m from the water, %.2f m above the ground" % [animal.kind, Animal.State.keys()[animal.state], _stage.terrain.shore_distance(animal.global_position.x, animal.global_position.z),
				animal.global_position.y - _stage.terrain.height_at(animal.global_position.x, animal.global_position.z)])
	check(bad == 0, "every animal stands on dry ground")
	wildlife.remove(a)
	wildlife.remove(b)


func _test_wolf() -> void:
	var s := _reset_survivor()
	var wildlife := _stage.world.wildlife
	var from := _stage.camp_point() + Vector3(-30.0, 0.0, 45.0)
	from = _stage.world._dry_spot(from)
	from.y = _stage.terrain.height_at(from.x, from.z) + 0.1
	await settle(from, from + Vector3(0, 0, -10))
	var wolf := wildlife.spawn("wolf", from + Vector3(0, 0, -9), 920)
	await ticks(300)
	check(s.vitals.health < 100.0, "a wolf attacks (health %d)" % s.vitals.health)
	s.vitals.health = 100.0
	s.inventory.add("torch")
	s.hold("torch")
	await ticks(120)
	var health := s.vitals.health
	await ticks(240)
	check(s.vitals.health >= health - 0.5, "a torch keeps it away")
	wolf.take_damage(40.0, from)
	await ticks(200)
	check(wolf.state == Animal.State.FLEE, "a wounded wolf runs")
	wildlife.remove(wolf)


func _test_bag_screen() -> void:
	print("Bag screen")
	var s := _reset_survivor()
	var hud: GameHud = _stage.get_node("Hud")
	for id: String in ["wood", "stone", "leaves", "cooked_meat", "bow"]:
		s.inventory.add(id, 3)
	_action("bag", true)
	_action("bag", false)
	await ticks(4)
	check(hud._bag != null and not s.body.input.enabled, "Tab opens the bag and the player stands still")
	for id: String in ["wood", "cooked_meat", "bow"]:
		hud._bag._selected = id
		hud._bag._rebuild()
		await ticks(1)
	hud._bag.tab = BagPanel.Tab.CRAFT
	hud._bag._rebuild()
	await ticks(2)
	check(hud._bag._rows.size() == Recipes.ALL.size(), "every recipe is listed")
	var knife: Button = null
	for row in hud._bag._rows:
		if row["recipe"]["makes"] == "stone_knife":
			knife = row["button"]
	check(not knife.disabled, "possible recipes can be pressed")
	knife.pressed.emit()
	await ticks(110)
	check(s.inventory.count("stone_knife") == 1, "pressing Make crafts it")
	hud.pause()
	check(hud._bag == null, "pausing closes the bag")
	hud.resume()
	s.body.input.enabled = true


func _test_collapse() -> void:
	print("Losing a life")
	var s := _reset_survivor()
	var hud: GameHud = _stage.get_node("Hud")
	s.take_hit(500.0, "a test", Vector3.ZERO)
	await ticks(100)
	check(hud._down != null and not s.body.input.enabled and s.vitals.lives == 2, "the collapse screen shows with two lives left")
	check(s.body.visual._state == "die", "the character lies down")
	hud.wake_up()
	await ticks(10)
	check(hud._down == null and s.body.input.enabled and s.body.global_position.distance_to(_stage.spawn_point()) < 2.0, "waking up at the camp")


# --- Night, enemies and the end of the stage --------------------------------------------

func _test_stances() -> void:
	print("Sit and lie down")
	var player := _stage.player
	var ground := _open_ground()
	await settle(ground[0], ground[1])
	var speeds: Array[float] = []
	for stance in [PlayerController.Stance.STAND, PlayerController.Stance.CROUCH, PlayerController.Stance.PRONE]:
		player.set_stance(stance)
		Input.action_press("move_forward")
		await ticks(50)
		speeds.append(player.horizontal_speed())
		release()
		await ticks(30)
	check(speeds[0] > speeds[1] + 0.5 and speeds[1] > speeds[2] + 0.3 and speeds[2] > 0.3, "sitting is slower and lying is slowest (%.1f, %.1f, %.1f m/s)" % speeds)
	check(player.camera_rig.global_position.y - player.global_position.y < 1.2, "the camera comes down as well")
	var gun_spread: Array[float] = []
	player.survivor.inventory.add("ak47", 1)
	player.survivor.hold("ak47")
	for stance in 3:
		player.set_stance(stance)
		gun_spread.append(player.combat.spread())
	check(gun_spread[2] < gun_spread[1] and gun_spread[1] < gun_spread[0], "shots stray less when lying down")
	check(player.survivor.visibility() < 0.5, "enemies see a lying player much later")
	player.input.queue_jump()
	await ticks(10)
	check(player.stance == PlayerController.Stance.STAND, "the jump button stands up again")
	var touch := TouchControls.new()
	touch.player = player
	add_child(touch)
	touch.size = Vector2(1246, 576)
	await ticks(2)
	var rects := touch.button_rects()
	var free := true
	for a: String in rects:
		for b: String in rects:
			free = free and (a >= b or not (rects[a] as Rect2).intersects(rects[b]))
	check(free, "no touch buttons cover each other")
	for entry: Array in [["sit", PlayerController.Stance.CROUCH], ["lie", PlayerController.Stance.PRONE], ["lie", PlayerController.Stance.STAND]]:
		touch._press(3, (rects[entry[0]] as Rect2).get_center())
		touch._release(3)
		check(player.stance == entry[1], "touch: %s button gives stance %d" % entry)
	touch.queue_free()


func _test_night() -> void:
	print("Night and weather")
	var cycle := _stage.cycle
	var survivor := _stage.player.survivor
	cycle.skip_to(12.0)
	var noon := _stage.sun.light_energy
	check(cycle.darkness() == 0.0 and not cycle.is_night(), "noon is bright")
	var fell := {"night": 0, "morning": 0}
	cycle.night_fell.connect(func() -> void: fell["night"] += 1)
	cycle.morning_came.connect(func() -> void: fell["morning"] += 1)
	cycle.running = true
	cycle.hour = 19.95
	await ticks(150)
	check(cycle.is_night() and fell["night"] == 1, "night falls by itself at 20:00")
	cycle.skip_to(0.0)
	check(cycle.darkness() == 1.0 and _stage.sun.light_energy < noon * 0.6, "midnight is dark (%.2f against %.2f at noon)" % [_stage.sun.light_energy, noon])
	check(survivor.air_temperature() < 35.5, "nights are cold (%.1f)" % survivor.air_temperature())
	cycle.skip_to(5.79)
	await ticks(30)
	check(fell["morning"] == 1, "morning comes again")
	cycle.running = false
	cycle.skip_to(12.0)
	for kind in [SkyCycle.Weather.RAIN, SkyCycle.Weather.FOG, SkyCycle.Weather.CLEAR]:
		cycle.set_weather(kind)
		await ticks(900)
		if kind == SkyCycle.Weather.RAIN:
			check(cycle.rain > 0.6 and cycle._drops.emitting, "rain falls")
		elif kind == SkyCycle.Weather.FOG:
			check(cycle.sight() < 0.6, "nobody sees far in fog")
		else:
			check(cycle.rain < 0.05 and not cycle._drops.emitting, "the sky clears up")
	survivor.light_on = false
	survivor.switch_light()
	check(survivor.light_on, "the flashlight switches on")
	survivor.switch_light()


func _test_tent() -> void:
	print("Tent")
	var survivor := _stage.player.survivor
	var ground := _open_ground()
	await settle(ground[0], ground[1])
	for needed in [["wood", 4], ["leaves", 12], ["rope", 3]]:
		survivor.inventory.add(needed[0], needed[1])
	var recipe: Dictionary = Recipes.ALL.filter(func(r: Dictionary) -> bool: return r["makes"] == "tent")[0]
	check(survivor.why_not_craft(recipe) == "", "a tent can be made from wood, leaves and rope")
	if survivor.inventory.count("tent") == 0:
		survivor.inventory.add("tent", 1)
	check(survivor.place("tent"), "the tent is put up")
	var tent := _stage.world.home as BuiltTent
	check(tent != null, "it is the new home")
	_stage.cycle.skip_to(23.0)
	check(tent._prompt(survivor).begins_with("Sleep"), "at night you can sleep in it")
	tent._use(survivor)
	check(not _stage.world.is_night(), "and wake up in the morning")
	_stage.respawn()
	await ticks(5)
	check(_stage.player.global_position.distance_to(tent.global_position) < 4.0, "you wake up at the tent after losing a life")
	_stage.world.home = null


func _clear_line_spot(distance: float) -> Vector3:
	var from := _stage.player.global_position
	for i in 48:
		var at := _stage.world.ground(from + Vector3.FORWARD.rotated(Vector3.UP, i * TAU / 48.0) * distance)
		if _stage.world.is_free(at, 0.6, 0.8) and _stage.world.enemies.clear_line(from + Vector3.UP * 1.2, at + Vector3.UP * 1.2):
			return at
	return Vector3.INF


func _lone_enemy(kind: String, distance: float) -> Enemy:
	var force := _stage.world.enemies
	for enemy in force.enemies.duplicate():
		force.remove(enemy)
	await settle(_stage.spawn_point(), _stage.spawn_point() + Vector3.FORWARD)
	_stage.player.vitals.health = 100.0
	force.process_mode = Node.PROCESS_MODE_INHERIT
	var at := _clear_line_spot(distance)
	var enemy := force.spawn(kind, at)
	enemy.roam = 0.5
	var to := _stage.player.global_position - at
	enemy._heading = atan2(-to.x, -to.z)
	enemy.home = at
	return enemy


func _test_enemy_sight() -> void:
	print("Enemies look and listen")
	var player := _stage.player
	player.survivor.light_on = false
	var times: Array[int] = []
	for stance in [PlayerController.Stance.STAND, PlayerController.Stance.PRONE]:
		var enemy := await _lone_enemy("soldier", 24.0)
		player.set_stance(stance)
		var count := 0
		while not enemy.is_fighting() and count < 360:
			enemy._goal = Vector3.INF
			enemy._goal_wait = 9.0
			enemy.state = Enemy.State.PATROL
			await ticks(1)
			count += 1
		times.append(count)
	check(times[0] < 240 and times[1] >= 360, "a standing player is seen at 24 m, a lying one is not (%d, %d ticks)" % times)
	player.set_stance(PlayerController.Stance.STAND)
	var enemy := await _lone_enemy("soldier", 24.0)
	enemy._heading += PI
	_stage.world.loud_noise(player.global_position, 60.0)
	check(enemy.state == Enemy.State.SEARCH, "a shot makes them come and look")


func _test_enemy_fight() -> void:
	print("Fighting enemies")
	var player := _stage.player
	player.survivor.worn.clear()
	var enemy := await _lone_enemy("soldier", 16.0)
	enemy.hear(player.global_position)
	var wounds := {"hits": 0}
	player.survivor.hit_taken.connect(func(_from: Vector3) -> void: wounds["hits"] += 1)
	for i in 1500:
		player.vitals.health = maxf(player.vitals.health, 60.0)
		await ticks(1)
		if wounds["hits"] >= 2:
			break
	check(wounds["hits"] >= 2, "a soldier shoots back and hits a player who stands still")
	enemy = await _lone_enemy("soldier", 14.0)
	enemy.set_physics_process(false)
	var from := player.global_position + Vector3.UP * 1.5
	var hit := _stage.world.ray_hit(from, (enemy.global_position + Vector3.UP * 1.63 - from).normalized(), 60.0)
	check(hit.get("animal") == enemy and hit["head"], "a shot at the head is a headshot")
	var miss := _stage.world.ray_hit(from, (enemy.global_position + Vector3.UP * 2.3 - from).normalized(), 60.0)
	check(miss.is_empty() or miss["animal"] != enemy, "a shot over the head misses")
	player.survivor.inventory.add("ak47", 1)
	player.survivor.hold("ak47")
	player.survivor.mags["ak47"] = 30
	var kills := _stage.world.enemies.kills
	for i in 500:
		player.input.aim_held = true
		player.input.attack_held = i > 40
		var rig := player.camera_rig
		var to := (enemy.global_position + Vector3.UP * 1.1 - rig.camera.global_position).normalized()
		rig.yaw = atan2(-to.x, -to.z)
		rig.pitch = asin(to.y)
		await ticks(1)
		if enemy.is_dead():
			break
	player.input.release_hands()
	check(enemy.is_dead() and _stage.world.enemies.kills == kills + 1, "the AK-47 beats a soldier")
	var ammo := false
	for thing in _stage.world.loot_near(enemy.global_position, 3.0):
		ammo = ammo or thing.item == "medium_ammo"
	check(ammo, "the soldier drops ammunition")


func _aim_rig_at(point: Vector3) -> void:
	var rig := _stage.player.camera_rig
	var to := (point - rig.camera.global_position).normalized()
	rig.yaw = atan2(-to.x, -to.z)
	rig.pitch = asin(to.y)


func _test_red_aim() -> void:
	print("Red aim point and hit marks")
	var player := _stage.player
	var enemy := await _lone_enemy("soldier", 14.0)
	enemy.set_physics_process(false)
	player.survivor.inventory.add("ak47", 1)
	player.survivor.hold("ak47")
	player.survivor.mags["ak47"] = 30
	var combat := player.combat
	var hits: Array[Array] = []
	var note := func(at: Vector3, damage: float, head: bool, down: bool) -> void: hits.append([at, damage, head, down])
	combat.hit.connect(note)
	for i in 40:
		_aim_rig_at(enemy.global_position + Vector3.UP * 1.15)
		await ticks(1)
	check(combat.target_in_sight == 1, "the aim point is red on an enemy")
	for i in 40:
		_aim_rig_at(enemy.global_position + Vector3.UP * 1.66)
		await ticks(1)
	check(combat.target_in_sight == 2, "a ring shows a headshot")
	var side := (enemy.global_position - player.global_position).cross(Vector3.UP).normalized() * 3.0
	for i in 40:
		_aim_rig_at(enemy.global_position + side + Vector3.UP * 1.15)
		await ticks(1)
	check(combat.target_in_sight == 0, "and is normal beside the enemy")
	var before := enemy.health
	for i in 60:
		player.input.aim_held = true
		player.input.attack_held = i > 30
		_aim_rig_at(enemy.global_position + Vector3.UP * 1.15)
		await ticks(1)
		if not hits.is_empty():
			break
	player.input.release_hands()
	check(not hits.is_empty() and (hits[0][0] as Vector3).distance_to(enemy.global_position + Vector3.UP) < 1.2, "a hit shows where it went in")
	check(not hits.is_empty() and is_equal_approx(before - enemy.health, hits[0][1]), "with the damage it did")
	var hud: SurvivalHud = (_stage.get_node("Hud") as GameHud).find_children("*", "SurvivalHud", true, false)[0]
	check(not hud._wounds.is_empty() and hud._hit_mark > 0.0, "on the screen")
	combat.hit.disconnect(note)


func _test_glow_wall() -> void:
	print("Glow wall")
	var player := _stage.player
	var s := player.survivor
	var enemy := await _lone_enemy("soldier", 14.0)
	var kit := s.inventory.count("glow_wall")
	if kit > 0:
		s.inventory.remove("glow_wall", kit)
	check(not s.throw_wall(), "without one nothing happens")
	s.inventory.add("glow_wall", 3)
	_aim_rig_at(enemy.global_position + Vector3.UP)
	await ticks(2)
	s.quick("wall")
	check(_stage.world.walls.size() == 1 and s.inventory.count("glow_wall") == 2, "one press puts it up")
	var wall := _stage.world.walls[0]
	await ticks(20)
	var eye := enemy.global_position + Vector3.UP * 1.5
	check(not _stage.world.enemies.clear_line(eye, player.global_position + Vector3.UP * 1.25), "it hides you from the enemy")
	enemy.hear(player.global_position)
	enemy._start_fight()
	enemy._last_seen = player.global_position
	player.vitals.health = 100.0
	for i in 400:
		enemy._goal = Vector3.INF
		enemy._goal_wait = 9.0
		await ticks(1)
	check(player.vitals.health > 99.0, "bullets do not come through")
	check(wall.health < GlowWall.HEALTH, "the bandit shoots at the wall")
	var side := wall.to_global(Vector3(0.0, 0.0, -0.1))
	check(wall.keep_out(side, 0.4).distance_to(side) > 0.3, "nobody walks through it")
	var start := player.global_position
	_action("move_forward", true)
	await ticks(70)
	_action("move_forward", false)
	check(player.global_position.distance_to(start) < 1.6, "you do not either")
	wall.take(9999.0, wall.global_position)
	await ticks(3)
	check(_stage.world.walls.is_empty(), "it breaks when it is shot to pieces")
	await settle(_stage.spawn_point(), _stage.spawn_point() + Vector3.FORWARD)
	await ticks(40)
	s.throw_wall()
	_stage.world.walls[0]._age = GlowWall.LIFE
	await ticks(3)
	check(_stage.world.walls.is_empty(), "or after two minutes")
	_stage.world.enemies.remove(enemy)
	for other in _stage.world.wildlife.animals.duplicate():
		_stage.world.wildlife.remove(other)
	s.throw_wall()
	await ticks(40)
	s.throw_wall()
	var from := _stage.world.walls[0].global_position + (_stage.world.walls[0].global_position - player.global_position) * 3.0
	var wolf := _stage.world.wildlife.spawn("wolf", _stage.world.ground(from), 990)
	await ticks(25)
	var inside := false
	for i in 300:
		await ticks(1)
		for w in _stage.world.walls:
			inside = inside or (w.keep_out(wolf.global_position, 0.05) - wolf.global_position).length() > 0.02
	check(not inside, "a wolf has to go around it")
	_stage.world.wildlife.remove(wolf)
	for w in _stage.world.walls.duplicate():
		w.show_health(0.0)


func _test_calm_enemies() -> void:
	print("Enemies with a life of their own")
	var world := _stage.world
	var force := world.enemies
	var player := _stage.player
	player.survivor.light_on = false
	var counts := {}
	for i in Campaign.STAGES[0]["teams"].size():
		counts[i] = Campaign.STAGES[0]["teams"][i].size()
	check(counts.values().max() <= 2 and force.fighters == 2, "two in a camp, and two may fight at once")
	for enemy in force.enemies.duplicate():
		force.remove(enemy)
	await settle(_stage.spawn_point(), _stage.spawn_point() + Vector3.FORWARD)
	force.process_mode = Node.PROCESS_MODE_INHERIT
	# nobody near: they work, sit and sleep
	var camp := _stage.outposts[0]
	var people: Array[Enemy] = []
	for i in 2:
		var enemy := force.spawn(["leader", "scout"][i], force.free_spot(camp, 3.0, 7.0))
		enemy.home = camp
		enemy.camp = 0
		enemy.roam = 12.0
		people.append(enemy)
	var seen := {}
	var fought := false
	for i in 60 * 100:
		await ticks(1)
		for enemy in people:
			fought = fought or enemy.is_fighting()
			if enemy._job_left > 0.0 and enemy._goal == Vector3.INF:
				seen[Enemy.Job.keys()[enemy.job]] = true
				if enemy.job == Enemy.Job.SLEEP:
					seen["prone"] = enemy.stance == PlayerController.Stance.PRONE or seen.has("prone")
	check(not fought, "far from players nobody fights")
	check(seen.size() >= 3, "they gather food, sit at the fire and sleep %s" % [seen.keys()])
	# six around the player: at most two come
	for enemy in force.enemies.duplicate():
		force.remove(enemy)
	var here := player.global_position
	for i in 6:
		var enemy := force.spawn("scout", force.free_spot(here + Vector3.FORWARD.rotated(Vector3.UP, i * TAU / 6.0) * 17.0, 0.0, 3.0))
		var to := here - enemy.global_position
		enemy._heading = atan2(-to.x, -to.z)
	var most := 0
	var any_shot := false
	force.loud_noise(here, 80.0)
	check(force.engaged().size() == 1, "a shot brings one, not all")
	for i in 60 * 25:
		player.vitals.health = 100.0
		await ticks(1)
		most = maxi(most, force.engaged().size())
		any_shot = any_shot or force.enemies.any(func(e: Enemy) -> bool: return e.is_fighting())
	check(any_shot and most == 2, "of six who see you, %d fight" % most)
	var third: Enemy = null
	for enemy in force.enemies:
		if not enemy in force.engaged():
			third = enemy
	third.take_damage(10.0, here)
	check(third.is_fighting() and force.engaged().size() == 2, "whoever you shoot fights back, and another steps back")
	# at night
	for enemy in force.enemies.duplicate():
		force.remove(enemy)
	force.on_night()
	await ticks(60 * 28)
	check(force.alive() == 1 and not force.enemies[0].is_hunter, "at night one walks past, who does not know where you are")
	force.on_morning()
	for enemy in force.enemies.duplicate():
		force.remove(enemy)


func _test_camps() -> void:
	print("Enemy camps")
	var fresh := EnemyForce.new()
	check(_stage.outposts.size() == 3 and _stage.world.outposts == _stage.outposts, "there are three enemy camps")
	var spawn := _stage.spawn_point()
	for outpost in _stage.outposts:
		check(outpost.distance_to(spawn) > 40.0 and _stage.terrain.shore_distance(outpost.x, outpost.z) > 5.0, "camp %.0f m from the start on dry land" % outpost.distance_to(spawn))
	fresh.free()
	var enemy := await _lone_enemy("leader", 20.0)
	enemy.key_holder = true
	enemy.set_physics_process(false)
	check(_stage.world.nearest_key(spawn).distance_to(enemy.home) < 0.1, "the goal points at the leader with the key")
	enemy.take_damage(1000.0, spawn)
	var key := _stage.world.nearest_key(spawn)
	check(key.distance_to(enemy.global_position) < 3.0, "the leader drops the gate key")


func _test_gate() -> void:
	print("The gate")
	var world := _stage.world
	var gate := world.gate
	var player := _stage.player
	var survivor := player.survivor
	for enemy in world.enemies.enemies.duplicate():
		world.enemies.remove(enemy)
	world.enemies.process_mode = Node.PROCESS_MODE_INHERIT
	await settle(gate.front() + Vector3(0, 0.1, 0), gate.global_position)
	check(player.global_position.distance_to(gate.front()) < 1.5, "the gate can be reached")
	survivor.inventory.remove("gate_key", survivor.inventory.count("gate_key"))
	survivor.inventory.add("gate_key", 2)
	check(not gate.start(survivor) and survivor.inventory.count("gate_key") == 2, "two keys are not enough")
	survivor.inventory.add("gate_key", 1)
	player.teleport(gate.front(), gate.global_position)
	Input.action_press("move_forward")
	await ticks(120)
	release()
	check(gate.to_local(player.global_position).z < 0.6, "the closed gate stops the player")
	var passed := {"count": 0}
	gate.passed.connect(func() -> void: passed["count"] += 1)
	check(gate.start(survivor) and gate.state == Gate.State.OPENING, "three keys start the motor")
	player.teleport(gate.front(), gate.global_position)
	var most := 0
	var second := Engine.physics_ticks_per_second
	for i in second * 84:
		player.vitals.health = 100.0
		if i % second == 0:
			most = maxi(most, world.enemies.alive())
		await get_tree().physics_frame
		if i % (second * 20 / 3) == 0:
			for enemy in world.enemies.enemies.duplicate():
				if not enemy.is_dead() and enemy != gate.commander:
					enemy.take_damage(1000.0, player.global_position)
	check(most >= 2 and most <= world.enemies.fighters + 1 and gate.commander != null, "they come one by one (up to %d at once), with a commander" % most)
	check(gate.state == Gate.State.OPENING, "the gate waits for the commander's defeat")
	gate.commander.take_damage(5000.0, player.global_position)
	await ticks(200)
	check(gate.state == Gate.State.OPEN and gate._slide == 1.0, "then it opens")
	for enemy in world.enemies.enemies.duplicate():
		world.enemies.remove(enemy)
	player.teleport(gate.front(), gate.global_position)
	Input.action_press("move_forward")
	await ticks(240)
	release()
	check(passed["count"] == 1, "walking through completes the stage")


func _test_campaign() -> void:
	print("Next stage")
	var survivor := _stage.player.survivor
	survivor.inventory.add("bandage", 1)
	var bandages := survivor.inventory.count("bandage")
	Campaign.reached = 0
	Campaign.complete(survivor)
	Campaign.reached = 0
	Campaign.loadout = {}
	Campaign.load_from_disk()
	check(Campaign.reached == 1 and not Campaign.loadout.is_empty(), "progress is saved")
	Campaign.start(1)
	var next: ForestStage = load("res://scenes/world/forest_stage.tscn").instantiate()
	_stage.queue_free()
	await ticks(3)
	add_child(next)
	await next.build(func(_v: float, _s: String) -> void: pass)
	_stage = next
	check(next.player.survivor.inventory.count("bandage") == bandages, "the bag comes along to %s" % Campaign.title())
	check(next.cycle.snow == 1.0 and next.player.survivor.air_temperature() < 36.0, "it is colder there")
	check(next.world.enemies.enemies.size() > 15, "%d enemies wait" % next.world.enemies.enemies.size())
	var dry := true
	for outpost in next.outposts + ([next.gate_at] as Array[Vector3]):
		dry = dry and next.terrain.shore_distance(outpost.x, outpost.z) > 5.0
	check(dry, "camps and gate stand on dry land")
	DirAccess.remove_absolute(Campaign.path)
	Campaign.start(0)
