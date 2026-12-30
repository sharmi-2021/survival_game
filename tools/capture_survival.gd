extends Node
## Saves pictures of the survival features: weapons in the hand, animals, screens.
##   godot --fixed-fps 60 --path . res://tools/capture_survival.tscn -- <folder> [shot,shot,...] [quality 0-2] [touch]

const ALL := "pistol,pistol_side,smg_side,shotgun_side,assault_rifle,assault_rifle_side,machine_gun_side,sniper_side,scope,worn,loot,reload,hud,spear,axe,chop,rifle,rifle_side,bow,bow_side,torch,eat,deer,boar,wolf,rabbit,fire,camp,berries,bag,craft,chest,sit,lie,dusk,night,flashlight,torch_night,rain,fog,outpost,camp_life,fight,wall,aim_red,gate,gate_open,tent,done,down"

var stage: ForestStage
var s: Survivor


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var folder: String = args[0]
	var wanted: PackedStringArray = (args[1] if args.size() > 1 and args[1] != "all" else ALL).split(",")
	GameSettings.quality = int(args[2]) if args.size() > 2 else 1
	if args.has("touch"):
		GameSettings.touch_mode = GameSettings.TouchMode.ON
	GameSettings.apply()
	if args.has("touch"):
		get_window().content_scale_factor = 1.25
	await get_tree().process_frame
	RenderingServer.render_loop_enabled = false
	Campaign.path = "user://campaign_capture.json"
	if args.has("stage2"):
		Campaign.start(1)
	stage = load("res://scenes/world/forest_stage.tscn").instantiate()
	add_child(stage)
	await stage.build(func(_v: float, _t: String) -> void: pass)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	s = stage.player.survivor
	s.inventory.max_weight = 190.0
	s.inventory.max_slots = 60
	for id: String in ["torch", "spear", "stone_axe", "bow", "rifle", "ak47", "m4", "mp40", "svd", "double_barrel", "assault_rifle", "shotgun", "smg", "revolver", "machine_gun", "sniper", "big_pack", "torch", "helmet", "vest"]:
		s.collect(id, 1)
	s.inventory.max_weight = 190.0
	s.inventory.max_slots = 60
	for entry: Array in [["arrow", 12], ["cartridge", 9], ["medium_ammo", 90], ["shell", 20], ["medkit", 1], ["wood", 8], ["stone", 5], ["leaves", 14], ["berries", 6], ["apple", 3], ["raw_meat", 2], ["cooked_meat", 1], ["flask_river", 1], ["herb", 3]]:
		s.inventory.add(entry[0], entry[1])
	stage.world.enemies.give_truce(9999.0)
	hud_hint()
	await _wait(420)
	for shot in wanted:
		await _shoot(folder, shot)
	get_tree().quit()


func hud_hint() -> void:
	(stage.get_node("Hud") as GameHud)._hint.hide()


func _wait(ticks: int) -> void:
	for i in ticks:
		await get_tree().physics_frame


func _view(yaw_offset: float, pitch: float, zoom: float) -> void:
	var rig := stage.player.camera_rig
	rig.yaw = stage.player.visual.rotation.y + yaw_offset
	rig.pitch = pitch
	rig.zoom = zoom
	rig._zoom_now = zoom


func _shoot(folder: String, shot: String) -> void:
	var player := stage.player
	var at := stage.spawn_point()
	var hud: GameHud = stage.get_node("Hud")
	player.set_stance(PlayerController.Stance.STAND)
	player.teleport(at, at + Vector3(0, 0, -20))
	s.hold("")
	player.input.release_hands()
	var animal: Animal = null
	_view(0.0, -0.12, 3.2)
	await _wait(10)
	match shot:
		"spear", "axe", "torch":
			s.hold({"spear": "spear", "axe": "stone_axe", "torch": "torch"}[shot])
			_view(0.9, -0.08, 2.4)
			await _wait(60)
		"chop":
			s.hold("stone_axe")
			_view(0.0, -0.08, 2.4)
			player.visual.play_action("chop")
			await _wait(20)
			_view(1.1, -0.08, 2.4)
		"reload":
			s.hold("assault_rifle")
			s.mags["assault_rifle"] = 3
			_view(1.2, -0.05, 2.2)
			await _wait(5)
			s.combat.reload()
			await _wait(26)
		"worn":
			_view(2.5, -0.05, 2.2)
			await _wait(20)
		"loot":
			player.teleport(stage.world.ground(stage.world._loot[0].position + Vector3(0.6, 0, 1.6)) + Vector3.UP * 0.1, stage.world._loot[0].position)
			_view(0.0, -0.35, 2.6)
			await _wait(40)
		"scope":
			s.hold("sniper")
			animal = stage.world.wildlife.spawn("deer", at + Vector3(2, 0, -48), 990)
			animal._think = 99.0
			player.input.aim_held = true
			await _wait(50)
			var to := (animal.global_position + Vector3.UP * 0.9 - player.camera_rig.camera.global_position).normalized()
			player.camera_rig.yaw = atan2(-to.x, -to.z)
			player.camera_rig.pitch = asin(to.y)
			await _wait(20)
		"rifle", "bow", "rifle_side", "bow_side", "pistol", "pistol_side", "smg_side", "shotgun_side", "assault_rifle", "assault_rifle_side", "machine_gun_side", "sniper_side", "ak47_side", "m4_side", "mp40_side", "svd_side", "double_barrel_side":
			s.hold(shot.trim_suffix("_side"))
			player.input.aim_held = true
			if shot.begins_with("bow"):
				player.input.attack_held = true
			await _wait(70)
			if shot.ends_with("side"):
				s.set_physics_process(false)
				s.combat.set_physics_process(false)
				player.set_physics_process(false)
				player.camera_rig.aim = 0.0
				_view(1.45, -0.02, 2.0)
				await _wait(3)
		"eat":
			_view(2.5, -0.05, 1.8)
			player.visual.play_action("eat")
			await _wait(16)
		"deer", "boar", "wolf", "rabbit":
			var distance: float = {"deer": 6.0, "boar": 4.4, "wolf": 4.2, "rabbit": 2.4}[shot]
			animal = stage.world.wildlife.spawn(shot, at + Vector3(0.6, 0, -distance), 990)
			animal._heading = 1.1
			animal._want_heading = 1.1
			animal._state_time = 99.0
			animal._think = 99.0
			animal.state = Animal.State.GRAZE if shot == "deer" else Animal.State.IDLE
			if shot == "deer":
				var second := stage.world.wildlife.spawn(shot, at + Vector3(-2.2, 0, -7.4), 990)
				second._heading = -0.8
				second._want_heading = -0.8
				second._think = 99.0
				second.state = Animal.State.IDLE
			_view(0.0, -0.16 if shot != "rabbit" else -0.35, 2.4)
			await _wait(40)
		"fire", "camp":
			var spot := stage.camp_point() + Vector3(2.0, 0.0, 7.0)
			player.teleport(stage.world.ground(spot) + Vector3.UP * 0.1, stage.camp_point() + Vector3(5, 0, 0))
			await _wait(10)
			if stage.world.campfires.is_empty():
				s.inventory.add("campfire")
				s.place("campfire")
				s.inventory.add("storage_box")
				stage.world.build("storage_box", spot + Vector3(-2.2, 0, -2.0), 0.6)
			_view(0.5 if shot == "fire" else 0.0, -0.28, 3.0)
			await _wait(170)
		"berries":
			var bush: Interactable = null
			for cell: Array in stage.world._cells.values():
				for thing: Interactable in cell:
					if String(thing.prompt.call(s)) == "Pick wild berries" and (bush == null or thing.position.distance_to(at) < bush.position.distance_to(at)):
						bush = thing
			player.teleport(stage.world.ground(bush.position + Vector3(0, 0, 1.7)) + Vector3.UP * 0.1, bush.position)
			_view(0.0, -0.3, 2.2)
			await _wait(20)
		"bigmap":
			hud.open_map()
			await _wait(4)
			hud._big_map.go_to_nearest("ak47")
			hud._big_map.zoom_by(0.1, Vector2.ZERO)
			await _wait(4)
		"map", "way":
			hud.open_map()
			await _wait(4)
			if shot == "way":
				hud._big_map.go_to_nearest("helmet")
			await _wait(4)
			if shot == "way":
				hud.close_map()
				await _wait(10)
		"drop":
			var falling := stage.world.start_drop()
			falling.position = at + Vector3(3, 9, -20)
			falling.set_physics_process(false)
			_view(0.0, 0.1, 3.0)
			await _wait(10)
		"bag", "craft":
			hud.open_bag()
			hud._bag._selected = "rifle"
			if shot == "craft":
				hud._bag.tab = BagPanel.Tab.CRAFT
			hud._bag._rebuild()
			await _wait(4)
		"chest":
			hud.open_bag(stage.world.chests[0])
			await _wait(4)
		"sit", "lie":
			s.hold("ak47")
			player.set_stance(PlayerController.Stance.CROUCH if shot == "sit" else PlayerController.Stance.PRONE)
			await _wait(60)
			_view(1.1, -0.2, 3.0)
			await _wait(20)
		"dusk", "night", "flashlight", "torch_night", "rain", "fog", "storm", "morning":
			s.hold("torch" if shot == "torch_night" else "ak47")
			stage.cycle.running = false
			stage.cycle._was_night = shot != "dusk"
			stage.cycle.skip_to({"dusk": 19.2, "night": 0.0, "flashlight": 0.0, "torch_night": 0.0, "morning": 6.6}.get(shot, 13.0))
			var kinds := {"rain": SkyCycle.Weather.RAIN, "storm": SkyCycle.Weather.STORM, "fog": SkyCycle.Weather.FOG}
			if kinds.has(shot):
				stage.cycle.set_weather(kinds[shot], 999.0)
			s.light_on = shot == "flashlight"
			await _wait(700 if kinds.has(shot) else 40)
		"outpost", "outpost_night", "outpost2", "outpost3":
			stage.cycle.running = false
			stage.cycle.skip_to(23.0 if shot == "outpost_night" else 11.0)
			var camp := stage.outposts[{"outpost2": 1, "outpost3": 2}.get(shot, 0)]
			s.hold("ak47")
			player.teleport(stage.world.enemies.free_spot(camp + Vector3(-10, 0, 13), 0.0, 3.0), camp)
			stage.world.enemies.give_truce(99.0)
			_view(0.0, -0.18, 3.4)
			await _wait(40)
		"fight", "fight_lie":
			s.hold("ak47")
			stage.cycle.running = false
			stage.cycle.skip_to(11.0)
			for enemy in stage.world.enemies.enemies.duplicate():
				stage.world.enemies.remove(enemy)
			stage.world.enemies.give_truce(0.0)
			for i in 4:
				var enemy := stage.world.enemies.spawn(["soldier", "raider", "leader", "scout"][i], player.global_position + player.facing() * (7.0 + i * 1.2) + Vector3(i * 2.4 - 1.0, 0, 0))
				enemy.hear(player.global_position)
			if shot == "fight_lie":
				player.set_stance(PlayerController.Stance.PRONE)
			_view(0.0, -0.1, 3.2)
			for i in 75:
				s.vitals.health = maxf(s.vitals.health, 70.0)
				await _wait(1)
		"wall", "wall_front", "aim_red":
			s.hold("ak47")
			s.mags["ak47"] = 30
			stage.cycle.running = false
			stage.cycle.skip_to(11.0)
			s.inventory.add("glow_wall", 3)
			for old in stage.world.walls.duplicate():
				old.free()
			for enemy in stage.world.enemies.enemies.duplicate():
				stage.world.enemies.remove(enemy)
			var bandit := stage.world.enemies.spawn("soldier", player.global_position + player.facing() * 9.0)
			bandit.set_physics_process(false)
			var rig := player.camera_rig
			await _wait(20)
			for i in 34:
				if shot != "aim_red":
					break
				var to := (bandit.global_position + Vector3.UP * 1.2 - rig.camera.global_position).normalized()
				rig.yaw = atan2(-to.x, -to.z)
				rig.pitch = asin(to.y)
				player.input.aim_held = true
				player.input.attack_held = i > 26
				await _wait(1)
			if shot != "aim_red":
				stage.world.enemies.remove(bandit)
				_view(0.0, -0.08, 3.4)
				await _wait(2)
				s.throw_wall()
				await _wait(30)
				_view(2.5 if shot == "wall_front" else 0.35, -0.12, 4.6)
				await _wait(10)
		"camp_life":
			stage.cycle.running = false
			stage.cycle.skip_to(11.0)
			var place := stage.outposts[0]
			var force := stage.world.enemies
			var jobs := [Enemy.Job.SIT, Enemy.Job.SLEEP, Enemy.Job.GATHER]
			for enemy in force.enemies.duplicate():
				force.remove(enemy)
			for job: Enemy.Job in jobs:
				var enemy := force.spawn(["leader", "scout", "soldier"][job - 1], place + Vector3(3, 0, 0))
				enemy.home = place
				enemy.camp = 0
				enemy.roam = 8.0
				for attempt in 200:
					enemy._job_left = 0.0
					enemy._find_job()
					if enemy.job == job:
						break
				enemy.global_position = enemy.job_at
				enemy._job_left = 60.0
			player.teleport(stage.world.ground(place - force.tents[0].basis.z * 9.0 + Vector3(2, 0, 0)), place)
			_view(0.0, -0.22, 3.6)
			await _wait(100)
		"gate", "gate_night", "gate_open":
			stage.cycle.running = false
			stage.cycle.skip_to(22.0 if shot == "gate_night" else 11.0)
			var gate := stage.world.gate
			s.hold("ak47")
			player.teleport(stage.world.ground(gate.front() + Vector3(2.5, 0, 9.0)), gate.global_position)
			_view(0.0, -0.05, 3.4)
			if shot != "gate":
				s.inventory.add("gate_key", 3)
				gate.start(s)
				await _wait(260)
			if shot == "gate_open":
				gate.open()
				await _wait(220)
			await _wait(30)
		"tent":
			s.inventory.add("tent", 1)
			s.hold("")
			s.place("tent")
			player.teleport(player.global_position, stage.world.home.global_position)
			_view(0.5, -0.2, 3.6)
			await _wait(40)
		"done":
			s.world.gate.passed.emit()
			await get_tree().create_timer(1.2).timeout
		"down":
			s.take_hit(500, "a wolf", Vector3.ZERO)
			_view(1.2, -0.25, 3.4)
			await _wait(140)
	stage.grass.clear()
	await stage.grass.fill(player.global_position)
	RenderingServer.render_loop_enabled = true
	for i in 3:
		await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(folder.path_join(shot + ".png"))
	RenderingServer.render_loop_enabled = false
	hud.close_bag()
	hud.close_map()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	for node: Node in [s, s.combat, player]:
		node.set_physics_process(true)
	if animal:
		for other in stage.world.wildlife.animals.duplicate():
			if other.herd == 990:
				stage.world.wildlife._remove(other)
