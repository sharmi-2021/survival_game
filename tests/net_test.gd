extends Node
## Several headless games play together over a local connection. Every process
## runs this scene; the first one hosts and starts the others:
##   godot --headless --fixed-fps 60 --path . res://tests/net_test.tscn
## Exit code 0 = all passed in every game.

const PORT := 28460

var _failed := 0
var _role := "host"
var _stage: ForestStage
var _port := PORT + OS.get_process_id() % 500
var _kids: Array[int] = []
var _marks: Dictionary[String, bool] = {}     ## Reached by the other side.


func _ready() -> void:
	name = "NetTest"
	Engine.max_fps = 60                       # --fixed-fps would run the games at different speeds
	await get_tree().process_frame
	Campaign.path = "user://campaign_net_%d.json" % OS.get_process_id()
	var args := OS.get_cmdline_user_args()
	if args.size() > 1:
		_role = args[0]
		_port = int(args[1])
	get_tree().create_timer(85.0).timeout.connect(func() -> void:
		check(false, "finished in time")
		_end())
	Net.my_name = _role
	Net.opens_scenes = false
	if _role == "host":
		await _host()
	else:
		await _client()
	_end()


func check(ok: bool, what: String) -> void:
	print("%s %s: %s" % ["  ok  " if ok else "  FAIL", _role, what])
	if not ok:
		_failed += 1


func _end() -> void:
	print("%s done, %d failed" % [_role, _failed])
	for pid in _kids:
		if OS.is_process_running(pid) and _failed > 0:
			OS.kill(pid)
	get_tree().quit(1 if _failed else 0)


func until(what: Callable, seconds := 12.0) -> bool:
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < end:
		if what.call():
			return true
		await get_tree().physics_frame
	return what.call()


func wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


@rpc("any_peer", "call_remote", "reliable")
func _mark(text: String) -> void:
	_marks[text] = true


func say(text: String) -> void:
	_mark.rpc(text)


func heard(text: String, seconds := 25.0) -> void:
	if not await until(func() -> bool: return _marks.has(text), seconds):
		check(false, "waited for '%s'" % text)


func _spawn(role: String) -> void:
	_kids.append(OS.create_process(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"),
		"--log-file", "/tmp/nt/%s.log" % role, "res://tests/net_test.tscn", "--", role, str(_port)]))


## In this test every game builds the stage itself, without the loading screen.
func _build() -> void:
	_stage = load("res://scenes/world/forest_stage.tscn").instantiate()
	add_child(_stage)
	await _stage.build(func(_v: float, _s: String) -> void: pass)
	_stage.cycle.running = false


func _me() -> Survivor:
	return _stage.player.survivor


func _friend(role: String) -> PlayerController:
	for id: int in Net.players:
		if Net.name_of(id) == role and Net.sync.remotes.has(id):
			return Net.sync.remotes[id]
	return null


func _shoot_at(target: Node3D, gun: String, seconds: float) -> void:
	var s := _me()
	s.inventory.add(gun, 1)
	s.hold(gun)
	s.mags[gun] = 30
	var body := _stage.player
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < end and not target.is_dead():
		var rig := body.camera_rig
		var to := (target.global_position + Vector3.UP * 1.1 - rig.camera.global_position).normalized()
		rig.yaw = atan2(-to.x, -to.z)
		rig.pitch = asin(to.y)
		body.input.aim_held = true
		body.input.attack_held = body.combat.aim > 0.9
		await get_tree().physics_frame
	body.input.release_hands()


func _open_spot(from: Vector3, distance: float) -> Vector3:
	for i in 48:
		var at := _stage.world.ground(from + Vector3.FORWARD.rotated(Vector3.UP, i * TAU / 48.0) * distance)
		if _stage.world.is_free(at, 0.6, 0.8) and _stage.world.enemies.clear_line(from + Vector3.UP * 1.2, at + Vector3.UP * 1.2):
			return at
	return from


# --- Host --------------------------------------------------------------------------------

func _host() -> void:
	var peer := ENetMultiplayerPeer.new()
	check(peer.create_server(_port, 3) == OK, "opens a room")
	Net.begin_hosting(peer)
	Net.is_running = true
	_spawn("anna")
	await _build()
	var world := _stage.world
	world.enemies.process_mode = PROCESS_MODE_DISABLED
	for enemy in world.enemies.enemies.duplicate():
		world.enemies.remove(enemy)
	check(await until(func() -> bool: return _friend("anna") != null, 30.0), "anna appears")
	var anna := _friend("anna")
	if anna == null:
		return
	await heard("moved")
	check(await until(func() -> bool: return anna.global_position.distance_to(_stage.spawn_point() + Vector3(3, 0, 3)) < 1.2), "anna is where she went")
	check(await until(func() -> bool: return anna.stance == PlayerController.Stance.PRONE and anna.survivor.held == "stone_knife"), "lying down, with her knife")
	# things taken, built, stored
	await heard("took")
	check(not _thing_active(_text("thing")), "what anna took is gone here too")
	check(world.campfires.any(func(f: Campfire) -> bool: return f.global_position.distance_to(anna.global_position) < 4.0), "anna's campfire stands here")
	check(await until(func() -> bool: return world.walls.size() == 1), "so does her glow wall")
	world.walls[0].take(200.0, world.walls[0].global_position)
	var chest := world.chests[0]
	chest.content.add("rope", 7)
	world.drop("shell", 5, _stage.spawn_point())
	await get_tree().process_frame
	_told["chest"] = chest.id
	_tell_value.rpc("chest", chest.id)
	# animals and enemies
	for animal in world.wildlife.animals.duplicate():
		if animal.global_position.distance_to(_stage.spawn_point()) < 30.0:
			world.wildlife.remove(animal)
	var spot := _open_spot(anna.global_position, 9.0)
	var bandit := world.enemies.spawn("soldier", spot)
	_tell_value.rpc("bandit", str(bandit.nid))
	say("bandit")
	check(await until(func() -> bool: return bandit.is_dead(), 15.0), "anna's shots bring the bandit down")
	# enemies hurt friends
	await heard("ready to be hit")
	anna.survivor.take_hit(30.0, "a soldier", spot)
	await heard("was hit")
	check(await until(func() -> bool: return anna.vitals.health < 90.0), "her health shows here")
	# somebody joins late
	_spawn("ben")
	check(await until(func() -> bool: return _friend("ben") != null, 30.0), "ben joins during the game")
	await heard("ben ok")
	# anna goes down, the host helps
	say("go down")
	check(await until(func() -> bool: return anna.vitals.is_down), "anna is down")
	_stage.player.teleport(anna.global_position + Vector3(1.0, 0.3, 0.0), anna.global_position)
	await wait(0.6)
	var id: int = Net.sync.remotes.find_key(anna)
	check(Net.sync._down_things.has(id), "the host can help her")
	if Net.sync._down_things.has(id):
		Net.sync._down_things[id].use.call(_me())
	check(await until(func() -> bool: return not anna.vitals.is_down), "she stands again")
	# time, gate and the end of the stage
	_stage.cycle.hour = 23.0
	for s: Survivor in [_me()]:
		s.inventory.add("gate_key", 3)
	world.gate.start(_me())
	await heard("anna gate")
	Net.sync.stage_done()
	await heard("anna finished")
	say("leave")
	check(await until(func() -> bool: return Net.players.size() == 1, 10.0), "both left")
	check(Net.sync.remotes.is_empty(), "and nobody is left standing here")
	for i in _kids.size():
		var pid := _kids[i]
		await until(func() -> bool: return not OS.is_process_running(pid), 8.0)
		check(OS.get_process_exit_code(pid) == 0, "%s passed all checks" % ["anna", "ben"][i])


var _told: Dictionary[String, String] = {}


@rpc("any_peer", "call_remote", "reliable")
func _tell_value(key: String, value: String) -> void:
	_told[key] = value


func _text(key: String) -> String:
	return _told.get(key, "")


func _note(key: String) -> float:
	return float(_text(key))


func _thing_active(id: String) -> bool:
	return _stage.world._things.has(id) and _stage.world._things[id].active


# --- Clients ---------------------------------------------------------------------------------

func _client() -> void:
	var peer := ENetMultiplayerPeer.new()
	peer.create_client("127.0.0.1", _port)
	multiplayer.multiplayer_peer = peer
	check(await until(func() -> bool: return Net.players.size() >= 2), "is in the room")
	Net.is_running = true
	await _build()
	if _role == "ben":
		await _ben()
	else:
		await _anna()
	await heard("leave")
	Net.stop()
	await wait(0.3)


func _anna() -> void:
	var world := _stage.world
	var s := _me()
	check(await until(func() -> bool: return _friend("host") != null), "sees the host")
	check(await until(func() -> bool: return world.wildlife.animals.size() > 5), "sees the animals (%d)" % world.wildlife.animals.size())
	var goal := world.ground(_stage.spawn_point() + Vector3(3, 0, 3))
	_stage.player.teleport(goal + Vector3.UP * 0.2, goal + Vector3.FORWARD)
	s.hold("stone_knife")
	await wait(0.4)
	_stage.player.set_stance(PlayerController.Stance.PRONE)
	say("moved")
	await wait(1.0)
	_stage.player.set_stance(PlayerController.Stance.STAND)
	var thing: Interactable = null
	for other in world.nearby(_stage.player.global_position, 14.0):
		if other.item in ["wood", "stone", "leaves"]:
			thing = other
			break
	check(thing != null, "finds something to take")
	if thing:
		var before := s.inventory.count(thing.item)
		thing.use.call(s)
		check(s.inventory.count(thing.item) > before, "takes it")
		_tell_value.rpc("thing", thing.id)
	s.inventory.add("campfire", 1)
	check(s.place("campfire"), "makes a fire")
	_stage.player.camera_rig.yaw += PI
	await wait(0.2)
	check(s.throw_wall(), "puts up a glow wall")
	await wait(0.3)
	say("took")
	await heard("bandit")
	check(await until(func() -> bool: return world.walls.size() == 1 and is_equal_approx(world.walls[0].health, GlowWall.HEALTH - 200.0)), "sees the damage on the wall")
	check(await until(func() -> bool: return world._boxes[_text("chest")].content.count("rope") >= 7), "sees what the host put in the crate")
	check(world.nearby(_stage.spawn_point(), 5.0).any(func(t: Interactable) -> bool: return t.item == "shell"), "sees what the host dropped")
	var nid := int(_text("bandit"))
	var found := {"enemy": null}
	check(await until(func() -> bool:
		for e in world.enemies.enemies:
			if e.nid == nid:
				found["enemy"] = e
		return found["enemy"] != null), "sees the bandit")
	var kills := {"count": 0}
	s.progress_made.connect(func(what: String) -> void:
		if what == "enemy_down":
			kills["count"] += 1)
	if found["enemy"]:
		world.walls[0].show_health(0.0)
		await _shoot_at(found["enemy"], "ak47", 12.0)
		check((found["enemy"] as Enemy).is_dead(), "the bandit falls here too")
		check(await until(func() -> bool: return kills["count"] == 1, 4.0), "and it counts for anna")
	s.vitals.health = 100.0
	say("ready to be hit")
	check(await until(func() -> bool: return s.vitals.health < 95.0), "feels a shot from the host's bandits")
	say("was hit")
	await heard("go down", 40.0)
	var lives := s.vitals.lives
	s.vitals.damage(500.0, "a test")
	check(s.vitals.is_down, "is down")
	check(await until(func() -> bool: return not s.vitals.is_down, 12.0), "a friend helps her up")
	check(s.vitals.lives == lives and s.vitals.health > 10.0, "without losing a life (%d of %d)" % [s.vitals.lives, lives])
	check(_stage.player.input.enabled, "and she can move")
	check(await until(func() -> bool: return absf(_stage.cycle.hour - 23.0) < 0.2), "it is night here too")
	check(await until(func() -> bool: return world.gate.state == Gate.State.OPENING), "the gate opens here too")
	var passed := {"yes": false}
	world.gate.passed.connect(func() -> void: passed["yes"] = true)
	say("anna gate")
	check(await until(func() -> bool: return passed["yes"], 8.0), "reaches the end with the others")
	say("anna finished")


func _ben() -> void:
	var world := _stage.world
	check(await until(func() -> bool: return _friend("host") != null and _friend("anna") != null), "sees both friends")
	check(await until(func() -> bool: return not _thing_active(_text("thing")) or _text("thing") == ""), "hears late what was taken")
	check(world.campfires.any(func(f: Campfire) -> bool: return f.global_position.distance_to(_stage.spawn_point()) < 12.0), "sees the campfire that was made before")
	check(world.chests[0].content.count("rope") >= 7, "and what is in the crate")
	say("ben ok")
