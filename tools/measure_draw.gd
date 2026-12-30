extends Node
## Prints what one picture costs at every quality level.
##   xvfb-run -a godot --rendering-driver opengl3 --path . res://tools/measure_draw.tscn


func _ready() -> void:
	GameSettings.quality = GameSettings.Quality.LOW
	GameSettings.apply()
	await get_tree().process_frame
	RenderingServer.render_loop_enabled = false
	var stage: ForestStage = load("res://scenes/world/forest_stage.tscn").instantiate()
	add_child(stage)
	await stage.build(func(_v: float, _t: String) -> void: pass)
	for level in 3:
		GameSettings.quality = level
		GameSettings.apply()
		for i in 30:
			await get_tree().process_frame
		for turn in 4:
			stage.player.camera_rig.yaw = turn * PI * 0.5
			await get_tree().process_frame
			await get_tree().process_frame
			RenderingServer.force_draw()
			RenderingServer.force_draw()
			print("quality %d, view %d: %d draw calls, %d objects, %d thousand triangles" % [level, turn,
				Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),
				Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1000.0])
	get_tree().quit()
