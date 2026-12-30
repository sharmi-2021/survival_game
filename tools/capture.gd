extends Node
## Saves pictures of the stage from fixed viewpoints. Used to check the look and
## to make the menu backdrop.
##   godot --fixed-fps 60 --path . res://tools/capture.tscn -- <folder> [shot,shot,...] [quality 0-2]
## Frames between pictures are not drawn, which needs --fixed-fps to keep time.
## Remove that switch if the stage ever uses GPU particles.

const SHOTS := {
	# name: [offset from spawn, camera yaw offset, pitch, zoom, action, seconds]
	"start": [Vector3.ZERO, 0.0, -0.10, 3.6, "", 0.5],
	"menu": [Vector3(-7.5, 0, -14), 0.10, 0.02, 4.6, "", 0.5],
	"face": [Vector3.ZERO, 2.7, -0.05, 2.0, "", 0.5],
	"run": [Vector3.ZERO, 0.9, -0.16, 3.6, "run", 1.2],
	"walk": [Vector3(3, 0, 6), 1.5, -0.10, 3.0, "walk", 1.4],
	"camp": [Vector3(3, 0, 2), -0.85, -0.12, 4.0, "", 0.4],
	"forest": [Vector3(45, 0, 30), -1.2, -0.05, 3.6, "", 0.4],
	"lake": [Vector3(-2, 0, 78), 3.0, -0.08, 4.0, "", 0.4],
	"fall": [Vector3(-9, 0, -38), 0.15, 0.10, 4.2, "", 0.4],
	"jump": [Vector3.ZERO, 1.2, -0.05, 3.2, "jump", 0.24],
	"hills": [Vector3(-70, 0, 20), 1.9, -0.06, 4.5, "", 0.4],
}


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var folder: String = args[0] if args.size() > 0 else "user://"
	var wanted: Array = Array(args[1].split(",")) if args.size() > 1 else SHOTS.keys()
	if args.size() > 2:
		GameSettings.quality = int(args[2])
		GameSettings.apply()
	await get_tree().process_frame
	RenderingServer.render_loop_enabled = false
	var stage: ForestStage = load("res://scenes/world/forest_stage.tscn").instantiate()
	add_child(stage)
	var started := Time.get_ticks_msec()
	await stage.build(func(_v: float, _s: String) -> void: pass)
	print("built in %d ms" % (Time.get_ticks_msec() - started))
	stage.get_node("Hud").hide()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var spawn := stage.spawn_point()
	for shot: String in wanted:
		var s: Array = SHOTS[shot]
		var at: Vector3 = spawn + s[0]
		at.y = stage.terrain.height_at(at.x, at.z) + 0.1
		stage.player.teleport(at, Vector3(stage.terrain.river_x(ForestTerrain.FALL_Z), 0, ForestTerrain.FALL_Z))
		var rig := stage.player.camera_rig
		rig.yaw += s[1]
		rig.pitch = s[2]
		rig.zoom = s[3]
		rig._zoom_now = s[3]
		stage.grass.clear()
		await stage.grass.fill(at)
		stage.player.visual.visible = shot != "menu"
		if s[4] in ["run", "walk"]:
			var forward := -s[1] as float
			Input.action_press("move_forward", maxf(cos(forward), 0.0))
			Input.action_press("move_right" if sin(forward) > 0 else "move_left", absf(sin(forward)))
			if s[4] == "run":
				Input.action_press("run")
		for i in 6:
			await get_tree().physics_frame
		if s[4] == "jump":
			stage.player.input.queue_jump()
		for i in int(s[5] * 60):
			await get_tree().physics_frame
		RenderingServer.render_loop_enabled = true
		for i in 3:
			await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(folder.path_join(shot + ".png"))
		RenderingServer.render_loop_enabled = false
		print("saved ", shot, "  draw calls ", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME), "  triangles ", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))
		for action in ["move_forward", "move_left", "move_right", "run"]:
			Input.action_release(action)
	get_tree().quit()
