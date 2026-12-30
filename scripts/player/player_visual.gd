class_name PlayerVisual
extends Node3D
## Plays the survivor's animations and footsteps from the controller's state.
##
## The walk and run clips have the same length, so they blend in step. The
## playback rate follows the real speed, which keeps the feet from sliding.

const MODEL_PATH := "res://assets/models/survivor.glb"
const WALK_CLIP_SPEED := 1.7
const RUN_CLIP_SPEED := 4.6
const WALK_STRIDE := 1.7 * 0.96    ## Metres per walk cycle.
const RUN_STRIDE := 4.6 * 0.66
const CLIP_LENGTH := 0.8           ## Seconds: 24 frames at 30 fps.
const FADE := 0.14

var _tree := AnimationTree.new()
var _skeleton: Skeleton3D
var _toes := [-1, -1]
var _last_reach := [0.0, 0.0]
var _was_reaching := [false, false]
var _land_timer := 0.0
var _state := ""
var _step_player := AudioStreamPlayer3D.new()

@onready var _body: PlayerController = get_parent()


func _ready() -> void:
	var model := (load(MODEL_PATH) as PackedScene).instantiate()
	model.name = "Model"
	model.rotation.y = PI      # glTF characters face +Z, Godot's forward is -Z
	add_child(model)
	_skeleton = model.find_children("*", "Skeleton3D", true, false)[0]
	_toes = [_skeleton.find_bone("Toes_L"), _skeleton.find_bone("Toes_R")]
	if _toes[0] < 0:
		_toes = [_skeleton.find_bone("Toes.L"), _skeleton.find_bone("Toes.R")]
	var animations: AnimationPlayer = model.find_children("*", "AnimationPlayer", true, false)[0]
	for clip: String in ["idle", "walk", "run", "fall"]:
		animations.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	_style_materials(model)
	_build_tree(model, animations)
	_step_player.bus = &"Effects"
	_step_player.unit_size = 5.0
	add_child(_step_player)
	_body.jumped.connect(_on_jumped)
	_body.landed.connect(_on_landed)


func _style_materials(model: Node) -> void:
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		for i in mesh.mesh.get_surface_count():
			var material := mesh.mesh.surface_get_material(i) as StandardMaterial3D
			if material == null:
				continue
			material.vertex_color_use_as_albedo = true
			if material.resource_name != "Skin" and material.resource_name != "Eye":
				material.albedo_color = Color(1.9, 1.9, 1.9)   # lifts the dark clothing
			if material.resource_name in ["Cloth", "Canvas"]:
				material.normal_enabled = true
				material.normal_texture = load("res://assets/textures/cloth_n.png")
				material.normal_scale = 0.3


func _clip(clip: StringName) -> AnimationNodeAnimation:
	var node := AnimationNodeAnimation.new()
	node.animation = clip
	return node


func _build_tree(model: Node, animations: AnimationPlayer) -> void:
	var gait := AnimationNodeBlendSpace1D.new()
	gait.min_space = WALK_CLIP_SPEED
	gait.max_space = RUN_CLIP_SPEED
	gait.sync = true
	gait.add_blend_point(_clip(&"walk"), WALK_CLIP_SPEED, -1, &"walk")
	gait.add_blend_point(_clip(&"run"), RUN_CLIP_SPEED, -1, &"run")

	var states := AnimationNodeTransition.new()
	states.xfade_time = FADE
	for state: String in ["ground", "jump", "fall", "land"]:
		states.add_input(state)

	var root := AnimationNodeBlendTree.new()
	root.add_node(&"idle", _clip(&"idle"))
	root.add_node(&"gait", gait)
	root.add_node(&"cadence", AnimationNodeTimeScale.new())
	root.add_node(&"moving", AnimationNodeBlend2.new())
	root.add_node(&"jump", _clip(&"jump"))
	root.add_node(&"fall", _clip(&"fall"))
	root.add_node(&"land", _clip(&"land"))
	root.add_node(&"state", states)
	root.connect_node(&"cadence", 0, &"gait")
	root.connect_node(&"moving", 0, &"idle")
	root.connect_node(&"moving", 1, &"cadence")
	root.connect_node(&"state", 0, &"moving")
	root.connect_node(&"state", 1, &"jump")
	root.connect_node(&"state", 2, &"fall")
	root.connect_node(&"state", 3, &"land")
	root.connect_node(&"output", 0, &"state")
	_tree.tree_root = root
	model.add_child(_tree)
	_tree.anim_player = _tree.get_path_to(animations)
	_tree.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_PHYSICS
	_tree.active = true


func _physics_process(delta: float) -> void:
	var speed := _body.horizontal_speed()
	var blend := clampf(inverse_lerp(WALK_CLIP_SPEED, RUN_CLIP_SPEED, speed), 0.0, 1.0)
	var stride := lerpf(WALK_STRIDE, RUN_STRIDE, blend)
	_tree["parameters/gait/blend_position"] = clampf(speed, WALK_CLIP_SPEED, RUN_CLIP_SPEED)
	_tree["parameters/cadence/scale"] = clampf(speed / stride * CLIP_LENGTH, 0.35, 2.2)
	_tree["parameters/moving/blend_amount"] = clampf(speed / 0.9, 0.0, 1.0)

	_land_timer -= delta
	if _body.is_on_floor():
		_set_state("land" if _land_timer > 0.0 and speed < 1.2 else "ground")
	elif _body.velocity.y > 0.5:
		_set_state("jump")
	elif _body.air_time > 0.22:
		_set_state("fall")
	_update_footsteps(speed)


func _set_state(state: String) -> void:
	if state != _state:
		_state = state
		_tree["parameters/state/transition_request"] = state


## A foot lands at the moment it stops reaching forward.
func _update_footsteps(speed: float) -> void:
	for i in 2:
		if _toes[i] < 0:
			return
		var reach: float = _skeleton.get_bone_global_pose(_toes[i]).origin.z
		var reaching: bool = reach > _last_reach[i]
		if _was_reaching[i] and not reaching and _state == "ground" and speed > 0.7:
			_play_step(remap(clampf(speed, 1.0, 5.6), 1.0, 5.6, -15.0, -6.0))
		_was_reaching[i] = reaching
		_last_reach[i] = reach


func _play_step(volume: float) -> void:
	var sound := "step_ground_%d" % randi_range(1, 4)
	match _body.surface_underfoot():
		&"water":
			sound = "step_water_%d" % randi_range(1, 3)
		&"rock", &"wood":
			sound = "step_rock_%d" % randi_range(1, 3)
	_step_player.stream = SoundBank.stream(sound)
	_step_player.volume_db = volume
	_step_player.pitch_scale = randf_range(0.9, 1.1)
	_step_player.play()


func _on_jumped() -> void:
	_step_player.stream = SoundBank.stream("jump")
	_step_player.volume_db = -10.0
	_step_player.pitch_scale = 1.0
	_step_player.play()


func _on_landed(fall_speed: float) -> void:
	_land_timer = 0.28 if fall_speed > 5.0 else 0.0
	var wet := _body.surface_underfoot() == &"water"
	_step_player.stream = SoundBank.stream("step_water_1" if wet else "land")
	_step_player.volume_db = clampf(remap(fall_speed, 3.0, 14.0, -14.0, 0.0), -14.0, 0.0)
	_step_player.pitch_scale = randf_range(0.94, 1.04)
	_step_player.play()
