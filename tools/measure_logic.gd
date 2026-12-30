extends Node
## Prints how long one game step takes with and without enemies.
##   godot --headless --fixed-fps 60 --path . res://tools/measure_logic.tscn


func _ready() -> void:
	await get_tree().process_frame
	var stage: ForestStage = load("res://scenes/world/forest_stage.tscn").instantiate()
	add_child(stage)
	await stage.build(func(_v: float, _t: String) -> void: pass)
	var force := stage.world.enemies
	print("calm, %d enemies: %.2f ms" % [force.enemies.size(), await _measure()])
	force.raid(["soldier", "scout", "raider", "soldier", "scout", "raider", "soldier", "scout"], stage.player.global_position, 20.0)
	for i in 120:
		stage.player.vitals.health = 100.0
		await get_tree().physics_frame
	print("fight, %d enemies: %.2f ms" % [force.enemies.size(), await _measure(stage)])
	force.process_mode = Node.PROCESS_MODE_DISABLED
	print("without enemies: %.2f ms" % await _measure())
	stage.world.wildlife.process_mode = Node.PROCESS_MODE_DISABLED
	print("and without animals: %.2f ms" % await _measure())
	stage.world.process_mode = Node.PROCESS_MODE_DISABLED
	print("and without the world: %.2f ms" % await _measure())
	stage.cycle.process_mode = Node.PROCESS_MODE_DISABLED
	print("and without the sky: %.2f ms" % await _measure())
	stage.player.process_mode = Node.PROCESS_MODE_DISABLED
	print("and without the player: %.2f ms" % await _measure())
	get_tree().quit()


func _measure(stage: ForestStage = null) -> float:
	var started := Time.get_ticks_usec()
	for i in 200:
		if stage:
			stage.player.vitals.health = 100.0
		await get_tree().physics_frame
	return (Time.get_ticks_usec() - started) / 200000.0
