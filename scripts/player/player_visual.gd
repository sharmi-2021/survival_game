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

const HAND_BONES: Array[String] = ["Spine", "Chest", "Neck", "Head", "Shoulder", "UpperArm", "LowerArm", "Hand", "Fingers1", "Fingers2", "Thumb", "Grip"]

signal action_played(clip: String, speed: float)

var stepped := false
var _tree := AnimationTree.new()
var _action := AnimationNodeAnimation.new()
var _aim_mode := AnimationNodeTransition.new()
var _hands: Dictionary[String, Node3D] = {}     # "R"/"L" -> holder on the grip bone
var _held := ""
var _held_nodes: Array[Node3D] = []
var _worn: Dictionary[String, Node3D] = {}
var _bow_meshes: Array[MeshInstance3D] = []     # relaxed bow, drawn bow, arrow
var _skeleton: Skeleton3D
var _toes := [-1, -1]
var _last_reach := [0.0, 0.0]
var _was_reaching := [false, false]
var _land_timer := 0.0
var _state := ""
var _step_player := AudioStreamPlayer3D.new()

var outfit: Color = Color.WHITE        ## Tint of the clothes, for enemies and other players.
var _model: Node3D

## A PlayerController, an Enemy or a RemotePlayer: anything with the same few functions.
@onready var _body: Node3D = get_parent()


func _ready() -> void:
	var model := (load(MODEL_PATH) as PackedScene).instantiate()
	model.name = "Model"
	model.rotation.y = PI      # glTF characters face +Z, Godot's forward is -Z
	add_child(model)
	_model = model
	_skeleton = model.find_children("*", "Skeleton3D", true, false)[0]
	_toes = [_skeleton.find_bone("Toes_L"), _skeleton.find_bone("Toes_R")]
	if _toes[0] < 0:
		_toes = [_skeleton.find_bone("Toes.L"), _skeleton.find_bone("Toes.R")]
	var animations: AnimationPlayer = model.find_children("*", "AnimationPlayer", true, false)[0]
	for clip: String in ["idle", "walk", "run", "fall", "crouch_idle", "crouch_walk", "prone_idle", "prone_rifle", "prone_pistol", "prone_crawl"]:
		animations.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	_style_materials(model)
	_make_hands()
	_build_tree(model, animations)
	_step_player.bus = &"Effects"
	_step_player.unit_size = 5.0
	add_child(_step_player)
	_body.jumped.connect(_on_jumped)
	_body.landed.connect(_on_landed)


func _style_materials(model: Node) -> void:
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		for i in mesh.mesh.get_surface_count():
			var original := mesh.mesh.surface_get_material(i)
			if original is BaseMaterial3D:
				mesh.set_surface_override_material(i, Materials.survivor(original.resource_name, outfit))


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
	for state: String in ["ground", "jump", "fall", "land", "die", "crouch", "prone"]:
		states.add_input(state)

	var root := AnimationNodeBlendTree.new()
	root.add_node(&"idle", _clip(&"idle"))
	root.add_node(&"gait", gait)
	root.add_node(&"cadence", AnimationNodeTimeScale.new())
	root.add_node(&"moving", AnimationNodeBlend2.new())
	root.add_node(&"jump", _clip(&"jump"))
	root.add_node(&"fall", _clip(&"fall"))
	root.add_node(&"land", _clip(&"land"))
	root.add_node(&"die", _clip(&"die"))
	root.add_node(&"state", states)
	root.connect_node(&"cadence", 0, &"gait")
	root.connect_node(&"moving", 0, &"idle")
	root.connect_node(&"moving", 1, &"cadence")
	root.connect_node(&"state", 0, &"moving")
	root.connect_node(&"state", 1, &"jump")
	root.connect_node(&"state", 2, &"fall")
	root.connect_node(&"state", 3, &"land")
	root.connect_node(&"state", 4, &"die")
	# crouching and lying: a still pose that blends into moving
	var lie := AnimationNodeTransition.new()
	lie.xfade_time = 0.2
	for pose: String in ["idle", "rifle", "pistol"]:
		lie.add_input(pose)
		root.add_node("prone_" + pose, _clip("prone_" + pose))
	root.add_node(&"lie", lie)
	for i in 3:
		root.connect_node(&"lie", i, "prone_" + ["idle", "rifle", "pistol"][i])
	root.add_node(&"crouch_idle", _clip(&"crouch_idle"))
	for low: Array in [["crouch", "crouch_idle", "crouch_walk", 5], ["prone", "lie", "prone_crawl", 6]]:
		root.add_node(low[2], _clip(low[2]))
		root.add_node(low[0] + "_speed", AnimationNodeTimeScale.new())
		root.add_node(low[0] + "_moving", AnimationNodeBlend2.new())
		root.connect_node(low[0] + "_speed", 0, low[2])
		root.connect_node(low[0] + "_moving", 0, low[1])
		root.connect_node(low[0] + "_moving", 1, low[0] + "_speed")
		root.connect_node(&"state", low[3], low[0] + "_moving")
	_add_hand_layers(root, animations)
	_tree.tree_root = root
	model.add_child(_tree)
	_tree.anim_player = _tree.get_path_to(animations)
	_tree.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL if stepped else AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_PHYSICS
	set_physics_process(not stepped)
	_tree.active = true


## On top of the walking body: an aim pose, then one-off actions such as a swing.
func _add_hand_layers(root: AnimationNodeBlendTree, animations: AnimationPlayer) -> void:
	for weapon: String in ["rifle", "bow", "pistol"]:
		var space := AnimationNodeBlendSpace1D.new()
		space.min_space = -45.0
		space.max_space = 45.0
		for entry: Array in [["down", -45.0], ["mid", 0.0], ["up", 45.0]]:
			space.add_blend_point(_clip("%s_%s" % [weapon, entry[0]]), entry[1], -1, entry[0])
		root.add_node(weapon, space)
		_aim_mode.add_input(weapon)
	_aim_mode.xfade_time = 0.0
	root.add_node(&"aim_mode", _aim_mode)
	root.connect_node(&"aim_mode", 0, &"rifle")
	root.connect_node(&"aim_mode", 1, &"bow")
	root.connect_node(&"aim_mode", 2, &"pistol")
	var aim := AnimationNodeBlend2.new()
	var act := AnimationNodeOneShot.new()
	act.fadein_time = 0.08
	act.fadeout_time = 0.18
	for layer: AnimationNode in [aim, act]:
		layer.filter_enabled = true
		var clip := animations.get_animation("chop")
		for track in clip.get_track_count():
			var path := clip.track_get_path(track)
			var bone := String(path.get_concatenated_subnames()).trim_suffix(".L").trim_suffix(".R").trim_suffix("_L").trim_suffix("_R")
			if bone in HAND_BONES:
				layer.set_filter_path(path, true)
	_action.animation = &"chop"
	root.add_node(&"aim", aim)
	root.add_node(&"action_clip", _action)
	root.add_node(&"action_speed", AnimationNodeTimeScale.new())
	root.add_node(&"action", act)
	root.connect_node(&"aim", 0, &"state")
	root.connect_node(&"aim", 1, &"aim_mode")
	root.connect_node(&"action_speed", 0, &"action_clip")
	root.connect_node(&"action", 0, &"aim")
	root.connect_node(&"action", 1, &"action_speed")
	root.connect_node(&"output", 0, &"action")


## Plays "chop", "stab", "gather", "eat" or "reload" on the upper body.
func play_action(clip: String, speed := 1.0) -> void:
	if _state == "prone":                # those clips only fit an upright body
		return
	_action.animation = clip
	action_played.emit(clip, speed)
	_tree["parameters/action_speed/scale"] = speed
	_tree["parameters/action/request"] = AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE


## Far away bodies are hidden and cost nothing.
func set_active(on: bool) -> void:
	if visible != on:
		visible = on


## `amount` 0..1 raises the weapon, `pitch` is the camera's, `draw` pulls the bow.
func set_aim(weapon: String, amount: float, pitch: float, draw: float) -> void:
	var lying: bool = _state == "prone"
	_tree["parameters/aim/blend_amount"] = 0.0 if lying else smoothstep(0.0, 1.0, amount)
	var pose := "idle" if amount < 0.5 or weapon == "" else ("pistol" if weapon == "pistol" else "rifle")
	if _tree["parameters/lie/current_state"] != pose and lying:
		_tree["parameters/lie/transition_request"] = pose
	if weapon != "":
		if amount > 0.0 and _tree["parameters/aim_mode/current_state"] != weapon:
			_tree["parameters/aim_mode/transition_request"] = weapon
		_tree["parameters/%s/blend_position" % weapon] = clampf(rad_to_deg(pitch), -45.0, 45.0)
	if _bow_meshes.size() == 3:
		_bow_meshes[0].visible = draw < 0.25
		_bow_meshes[1].visible = draw >= 0.25
		_bow_meshes[2].visible = amount > 0.5 and _body.arrows() > 0
		_bow_meshes[2].position.z = 0.16 if draw < 0.25 else 0.56


# --- The item in the hand -------------------------------------------------------------

func _make_hands() -> void:
	for side: String in ["R", "L"]:
		var bone := _skeleton.find_bone("Grip_" + side)
		if bone < 0:
			bone = _skeleton.find_bone("Grip." + side)
		var attachment := BoneAttachment3D.new()
		_skeleton.add_child(attachment)
		attachment.bone_idx = bone
		var holder := Node3D.new()
		# undo the bone's own axes, so items point where the character faces
		holder.basis = _skeleton.get_bone_global_rest(bone).basis.orthonormalized().inverse() * Basis(Vector3.UP, PI)
		attachment.add_child(holder)
		_hands[side] = holder


func set_held(id: String) -> void:
	_held = id
	for node in _held_nodes:
		if is_instance_valid(node):
			node.queue_free()
	_held_nodes.clear()
	_bow_meshes.clear()
	if id == "":
		return
	if id == "bow":
		for part: String in ["bow", "bow_drawn", "arrow"]:
			_bow_meshes.append(_hold_mesh(part, "L"))
		_bow_meshes[1].hide()
		_bow_meshes[2].hide()
		return
	var node := _hold_mesh(id, "R")
	var item := ItemDb.get_item(id)
	if item.has("tilt"):
		node.rotation.x = deg_to_rad(item["tilt"])
	if item["kind"] == "camp":
		node.scale = Vector3.ONE * (0.22 if id == "shelter" else 0.13 if id in ["tent", "glow_wall"] else 0.35)
		node.position = Vector3(0.0, -0.12, 0.0)
	if id == "torch":
		Campfire.make_flames(node, Vector3(0.0, 0.0, -0.44), 0.42)


## Shows a helmet, vest or backpack on the body. "" takes it off.
func set_worn(place: String, id: String) -> void:
	if _worn.has(place):
		_worn[place].queue_free()
		_worn.erase(place)
	if id == "":
		return
	var item := ItemDb.get_item(id)
	var attachment := BoneAttachment3D.new()
	_skeleton.add_child(attachment)
	attachment.bone_idx = _skeleton.find_bone(item["bone"])
	var node := MeshInstance3D.new()
	node.mesh = ItemDb.mesh(item.get("mesh", id))
	# "at" is measured on the standing body, so undo the bone's own place first
	node.transform = _skeleton.get_bone_global_rest(attachment.bone_idx).affine_inverse() * Transform3D(Basis(Vector3.UP, PI), item["at"])
	attachment.add_child(node)
	_worn[place] = attachment


func _hold_mesh(mesh_name: String, side: String) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = ForestKit.mesh("shelter") if mesh_name == "shelter" else ItemDb.mesh(mesh_name)
	_hands[side].add_child(node)
	_held_nodes.append(node)
	return node


func _physics_process(delta: float) -> void:
	_update(delta)


## For bodies with `stepped` on: their owner decides how often they move.
func step(delta: float) -> void:
	if visible:
		_update(delta)
		_tree.advance(delta)


func _update(delta: float) -> void:
	var speed: float = _body.horizontal_speed()
	var blend := clampf(inverse_lerp(WALK_CLIP_SPEED, RUN_CLIP_SPEED, speed), 0.0, 1.0)
	var stride := lerpf(WALK_STRIDE, RUN_STRIDE, blend)
	_tree["parameters/gait/blend_position"] = clampf(speed, WALK_CLIP_SPEED, RUN_CLIP_SPEED)
	_tree["parameters/cadence/scale"] = clampf(speed / stride * CLIP_LENGTH, 0.35, 2.2)
	_tree["parameters/moving/blend_amount"] = clampf(speed / 0.9, 0.0, 1.0)

	_tree["parameters/crouch_moving/blend_amount"] = clampf(speed / 0.7, 0.0, 1.0)
	_tree["parameters/crouch_speed/scale"] = clampf(speed / 1.3, 0.4, 1.6)
	_tree["parameters/prone_moving/blend_amount"] = clampf(speed / 0.35, 0.0, 1.0)
	_tree["parameters/prone_speed/scale"] = clampf(speed / 0.65, 0.4, 1.6)
	_lean(delta)

	_land_timer -= delta
	if _body.is_down():
		_set_state("die")
	elif _body.stance == PlayerController.Stance.CROUCH and _body.air_time < 0.22:
		_set_state("crouch")
	elif _body.stance == PlayerController.Stance.PRONE and _body.air_time < 0.22:
		_set_state("prone")
	elif _body.grounded():
		_set_state("land" if _land_timer > 0.0 and speed < 1.2 else "ground")
	elif _body.velocity.y > 0.5:
		_set_state("jump")
	elif _body.air_time > 0.22:
		_set_state("fall")
	_update_footsteps(speed)


## Lying down, the body follows the slope.
func _lean(delta: float) -> void:
	var goal := Quaternion.IDENTITY
	if _state == "prone" or _state == "die":
		var up: Vector3 = global_basis.inverse() * _body.ground_normal()
		goal = Quaternion(Vector3.UP, up.normalized())
	_model.quaternion = _model.quaternion.slerp(goal * Quaternion(Vector3.UP, PI), 1.0 - exp(-9.0 * delta))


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
		if _was_reaching[i] and not reaching and (_state == "ground" and speed > 0.7 or _state == "crouch" and speed > 0.5):
			_play_step(remap(clampf(speed, 1.0, 5.6), 1.0, 5.6, -15.0, -6.0) - (8.0 if _state == "crouch" else 0.0))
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
	var wet: bool = _body.surface_underfoot() == &"water"
	_step_player.stream = SoundBank.stream("step_water_1" if wet else "land")
	_step_player.volume_db = clampf(remap(fall_speed, 3.0, 14.0, -14.0, 0.0), -14.0, 0.0)
	_step_player.pitch_scale = randf_range(0.94, 1.04)
	_step_player.play()
