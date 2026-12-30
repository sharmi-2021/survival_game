class_name WorldSync
extends Node
## Keeps the stage the same on every device.
##
## Three kinds of messages:
##  - snapshots (host to all, 10 a second): animals, enemies, time, gate
##  - states (every player to all, 15 a second): body, weapon, aim
##  - events (reliable, always through the host): taken things, dropped things,
##    buildings, chests. The host keeps the latest event per thing, and a player
##    who joins late gets that list.

const STATE_TICKS := 4
const SNAPSHOT_TICKS := 6
const LOST_AFTER := 3.0
const MAX_DAMAGE := 260.0

var stage: ForestStage
var world: SurvivalWorld
var remotes: Dictionary[int, PlayerController] = {}
var silent := 0.0                      ## Client: seconds without news from the host.

var _targets: Dictionary[int, Dictionary] = {}
var _ready_peers: Array[int] = []
var _log: Dictionary[String, Array] = {}
var _applying := false
var _tick := 0
var _next_id := 0
var _seen: Dictionary[int, int] = {}   ## Client: animal or enemy id -> last snapshot.
var _snapshot := 0
var _items: Array = ItemDb.ITEMS.keys()
var _animal_kinds: Array = Animal.KINDS.keys()
var _enemy_kinds: Array = Enemy.KINDS.keys()
var _down_things: Dictionary[int, Interactable] = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


# --- Start and end -------------------------------------------------------------------

## The stage is built on this device.
func open(stage_: ForestStage) -> void:
	close()
	if not Net.is_active():
		return
	stage = stage_
	world = stage.world
	stage.player.visual.action_played.connect(func(clip: String, speed: float) -> void: _action.rpc(clip, speed))
	if Net.is_client():
		_im_ready.rpc_id(1)


func close() -> void:
	for id: int in remotes.keys():
		forget(id)
	stage = null
	world = null
	_ready_peers.clear()
	_log.clear()
	_seen.clear()
	_targets.clear()
	_down_things.clear()
	_next_id = 0
	silent = 0.0


func is_open() -> bool:
	return stage != null and is_instance_valid(stage) and Net.is_active()


func forget(id: int) -> void:
	_ready_peers.erase(id)
	_targets.erase(id)
	_clear_down(id)
	if remotes.has(id):
		if is_instance_valid(remotes[id]):
			remotes[id].queue_free()
		remotes.erase(id)


@rpc("any_peer", "call_remote", "reliable")
func _im_ready() -> void:
	var id := multiplayer.get_remote_sender_id()
	if not Net.is_host() or not Net.players.has(id):
		return
	if not is_open():                    # the host is still loading
		while Net.is_running and not is_open():
			await get_tree().process_frame
		if not is_open() or not Net.players.has(id):
			return
	for key: String in _log:
		_event.rpc_id(id, _log[key][0], _log[key][1])
	if not id in _ready_peers:
		_ready_peers.append(id)
	tell_all("%s joined" % Net.name_of(id))


# --- Events --------------------------------------------------------------------------

func new_id() -> String:
	_next_id += 1
	return "d%d_%d" % [Net.my_id(), _next_id]


## Something changed here: tell everybody. `key` names what it is about.
func event(kind: String, args: Array) -> void:
	if _applying or not is_open():
		return
	if Net.is_client():
		_event.rpc_id(1, kind, args)
	else:
		_remember(kind, args)
		for id in _ready_peers:
			_event.rpc_id(id, kind, args)


@rpc("any_peer", "call_remote", "reliable")
func _event(kind: String, args: Array) -> void:
	var from := multiplayer.get_remote_sender_id()
	if not is_open() or (Net.is_client() and from != 1) or not _is_sound(kind, args):
		return
	if Net.is_host():
		_remember(kind, args)
		for id in _ready_peers:
			if id != from:
				_event.rpc_id(id, kind, args)
	_applying = true
	match kind:
		"left":
			world.set_left(args[0], args[1])
		"drop":
			world.place_drop(args[0], args[1], args[2], args[3], args[4])
		"build":
			world.build(args[1], args[2], args[3], args[0])
		"chest":
			world.set_chest(args[0], args[1])
		"fuel":
			world.set_fuel(args[0], args[1])
		"supply":
			world.make_drop(args[1], args[2])
		"wall":
			world.set_wall(args[0], args[1])
		"key":
			stage.player.survivor.collect("gate_key", 1)
	_applying = false


## The right number and kinds of values, and only items that exist.
func _is_sound(kind: String, args: Array) -> bool:
	var shapes := {"left": [TYPE_STRING, TYPE_INT], "drop": [TYPE_STRING, TYPE_STRING, TYPE_INT, TYPE_VECTOR3, TYPE_BOOL],
		"build": [TYPE_STRING, TYPE_STRING, TYPE_VECTOR3, TYPE_FLOAT], "chest": [TYPE_STRING, TYPE_DICTIONARY],
		"fuel": [TYPE_STRING, TYPE_FLOAT], "wall": [TYPE_STRING, TYPE_FLOAT], "supply": [TYPE_STRING, TYPE_VECTOR3, TYPE_INT], "key": []}
	if not shapes.has(kind) or args.size() != shapes[kind].size():
		return false
	for i in args.size():
		if typeof(args[i]) != shapes[kind][i] or (args[i] is Vector3 and not (args[i] as Vector3).is_finite()):
			return false
	if kind == "chest":
		for id: Variant in args[1]:
			if not ItemDb.ITEMS.has(id) or not args[1][id] is int:
				return false
	return kind != "drop" and kind != "build" or (ItemDb.ITEMS.has(args[1]) and (kind == "drop" or ItemDb.ITEMS[args[1]]["kind"] == "camp"))


func _remember(kind: String, args: Array) -> void:
	if kind == "key":
		return
	if kind == "left" and int(args[1]) <= 0 and _log.has("drop" + str(args[0])):
		_log.erase("drop" + str(args[0]))        # came and went
		_log.erase("left" + str(args[0]))
		return
	if kind == "wall" and float(args[1]) <= 0.0:
		_log.erase("build" + str(args[0]))
		_log.erase("wall" + str(args[0]))
		return
	_log[kind + str(args[0])] = [kind, args]


## Host: a plant or crate grew back, so late players need not hear about it.
func grown(id: String) -> void:
	_log.erase("left" + id)


# --- Players ---------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if not is_open() or stage.player == null:
		return
	_tick += 60 / Engine.physics_ticks_per_second    # as many messages at every step rate
	if _tick % STATE_TICKS == 0 and (Net.is_host() and not _ready_peers.is_empty() or Net.is_client()):
		_state.rpc(_my_state())
	if Net.is_host():
		if _tick % SNAPSHOT_TICKS == 0 and not _ready_peers.is_empty():
			var data := _pack()
			for id in _ready_peers:
				_world_state.rpc_id(id, data)
	else:
		silent += delta
	for id: int in remotes:
		_move_remote(id, delta)


func _my_state() -> Array:
	var body := stage.player
	var s := body.survivor
	var flags := int(s.vitals.is_down) | int(body.grounded()) << 1 | int(s.light_on) << 2 | int(s.hidden_left > 0.0) << 3 | int(body.is_running()) << 4
	var worn: Array[int] = []
	for place: String in ["head", "body", "back"]:
		worn.append(_items.find(s.worn.get(place, "")))
	return [body.global_position, body.velocity, body.visual.rotation.y, body.camera_rig.pitch, int(body.stance), _items.find(s.held),
		s.combat.aim, s.combat.draw, flags, int(s.vitals.health), worn[0], worn[1], worn[2]]


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _state(data: Array) -> void:
	var id := multiplayer.get_remote_sender_id()
	if not is_open() or stage.player == null or not Net.players.has(id) or data.size() != 13 or not data[0] is Vector3 or not (data[0] as Vector3).is_finite():
		return
	if not remotes.has(id):
		_add_remote(id, data[0])
	var before: Dictionary = _targets.get(id, {})
	_targets[id] = {"at": data[0], "velocity": data[1], "yaw": float(data[2]), "pitch": float(data[3]), "aim": float(data[6]), "draw": float(data[7])}
	var body := remotes[id]
	var s := body.survivor
	body.set_stance(clampi(int(data[4]), 0, 2) as PlayerController.Stance)
	var held: String = _items[data[5]] if int(data[5]) >= 0 and int(data[5]) < _items.size() else ""
	if held != s.held:
		s.held = held
		body.visual.set_held(held)
	var flags := int(data[8])
	s.light_on = bool(flags & 4)
	s.hidden_left = 1.0 if flags & 8 else 0.0
	body.remote_floor = bool(flags & 2)
	body.remote_runs = bool(flags & 16)
	s.vitals.health = clampf(float(data[9]), 0.0, 100.0)
	var down := bool(flags & 1)
	if down != s.vitals.is_down:
		s.vitals.is_down = down
		if down:
			_offer_help(id)
		else:
			_clear_down(id)
	for i in 3:
		var place: String = ["head", "body", "back"][i]
		var item: String = _items[data[10 + i]] if int(data[10 + i]) >= 0 and int(data[10 + i]) < _items.size() else ""
		if s.worn.get(place, "") != item:
			s.worn[place] = item
			if item == "":
				s.worn.erase(place)
			body.visual.set_worn(place, item)
	if before.is_empty():
		body.global_position = data[0]


func _add_remote(id: int, at: Vector3) -> void:
	var body: PlayerController = ForestStage.PLAYER_SCENE.instantiate()
	body.is_remote = true
	body.name = "Friend%d" % id
	body.terrain = stage.terrain
	body.position = at
	(body.get_node("Visual") as PlayerVisual).outfit = Color.WHITE.lerp(Net.color_of(id), 0.75)
	(body.get_node("CameraRig/SpringArm3D/Camera3D") as Camera3D).current = false      # keep our own eyes
	stage.players.add_child(body)
	body.survivor.world = world
	remotes[id] = body


func _move_remote(id: int, delta: float) -> void:
	var body := remotes[id]
	var goal: Dictionary = _targets.get(id, {})
	if goal.is_empty():
		return
	goal["at"] += (goal["velocity"] as Vector3) * delta * 0.9
	var away: Vector3 = goal["at"] - body.global_position
	body.global_position = goal["at"] if away.length() > 5.0 else body.global_position + away * (1.0 - exp(-14.0 * delta))
	body.velocity = goal["velocity"]
	body.air_time = 0.0 if body.remote_floor else body.air_time + delta
	body.visual.rotation.y = lerp_angle(body.visual.rotation.y, goal["yaw"], 1.0 - exp(-14.0 * delta))
	var aim := move_toward(body.combat.aim, goal["aim"], delta * 5.0)
	body.combat.aim = aim
	body.visual.set_aim(ItemDb.get_item(body.survivor.held).get("ranged", "") if body.survivor.held != "" else "", aim, goal["pitch"], goal["draw"])


@rpc("any_peer", "call_remote", "reliable")
func _action(clip: String, speed: float) -> void:
	var id := multiplayer.get_remote_sender_id()
	if is_open() and remotes.has(id) and clip in ["chop", "stab", "gather", "eat", "reload"]:
		remotes[id].visual.play_action(clip, clampf(speed, 0.2, 3.0))


# --- Helping a friend up -----------------------------------------------------------------

func _offer_help(id: int) -> void:
	var body := remotes[id]
	tell_here("%s is down. Go there and help them up" % Net.name_of(id))
	var thing := Interactable.new(_targets[id]["at"], func(_s: Survivor) -> String: return "Help %s up" % Net.name_of(id),
		func(s: Survivor) -> void:
			_clear_down(id)
			s.notice.emit("You saved %s" % Net.name_of(id), "medkit")
			_stand_up.rpc_id(id), 3.0, 2.6)
	_down_things[id] = world.register(thing)
	body.survivor.vitals.is_down = true


func _clear_down(id: int) -> void:
	if _down_things.has(id) and is_instance_valid(world):
		world.unregister(_down_things[id])
	_down_things.erase(id)


@rpc("any_peer", "call_remote", "reliable")
func _stand_up() -> void:
	var id := multiplayer.get_remote_sender_id()
	if is_open() and remotes.has(id) and remotes[id].global_position.distance_to(stage.player.global_position) < 8.0:
		stage.player.survivor.helped_up.emit(Net.name_of(id))


# --- Fighting -----------------------------------------------------------------------------

## A gun was fired here: the others see and hear it.
func shot(held: String, from: Vector3, direction: Vector3) -> void:
	if is_open():
		_shot.rpc(_items.find(held), from, direction)


@rpc("any_peer", "call_remote", "unreliable")
func _shot(item: int, from: Vector3, direction: Vector3) -> void:
	if not is_open() or item < 0 or item >= _items.size() or not from.is_finite():
		return
	var gun: Dictionary = ItemDb.ITEMS[_items[item]]
	if gun.has("mag"):
		world.play("gunshot", from, 1.0 + float(gun.get("volume", 0.0)), 24.0, gun.get("pitch", 1.0))
		world.puff(from + direction.limit_length(1.0) * 0.6, Color(2.6, 1.7, 0.7, 0.9), 4, 1.2, 0.15)


## Client: animals and enemies live on the host's device.
func noise(at: Vector3, reach: float) -> void:
	if is_open():
		_noise.rpc_id(1, at, reach)


@rpc("any_peer", "call_remote", "reliable")
func _noise(at: Vector3, reach: float) -> void:
	if is_open() and Net.is_host() and at.is_finite():
		world.loud_noise(at, minf(reach, 160.0))


func hurt(is_enemy: bool, nid: int, amount: float, head: bool, from: Vector3) -> void:
	if is_open():
		_hurt.rpc_id(1, is_enemy, nid, amount, head, from)


@rpc("any_peer", "call_remote", "reliable")
func _hurt(is_enemy: bool, nid: int, amount: float, head: bool, from: Vector3) -> void:
	if not is_open() or not Net.is_host() or not is_finite(amount) or amount <= 0.0 or not from.is_finite():
		return
	amount = minf(amount, MAX_DAMAGE)
	var id := multiplayer.get_remote_sender_id()
	if is_enemy:
		for enemy in world.enemies.enemies:
			if enemy.nid == nid and not enemy.is_dead():
				enemy.take_damage(amount, from, head)
				if enemy.is_dead():
					_credit.rpc_id(id, enemy.title(), "", head)
				return
	else:
		for animal in world.wildlife.animals:
			if animal.nid == nid and not animal.is_dead():
				animal.take_damage(amount, from)
				if animal.is_dead():
					_credit.rpc_id(id, "", animal.kind, head)
				return


@rpc("authority", "call_remote", "reliable")
func _credit(enemy: String, animal: String, head: bool) -> void:
	if is_open():
		stage.player.combat.credit(enemy, animal, head)


## Host: something on this device hurt a friend's survivor.
func hit_friend(survivor: Survivor, amount: float, cause: String, from: Vector3) -> void:
	for id: int in remotes:
		if remotes[id].survivor == survivor:
			_hit.rpc_id(id, amount, cause, from)


@rpc("authority", "call_remote", "reliable")
func _hit(amount: float, cause: String, from: Vector3) -> void:
	if is_open():
		stage.player.survivor.take_hit(amount, cause, from)


func enemy_shot(kind: String, from: Vector3, to: Vector3) -> void:
	if is_open():
		for id in _ready_peers:
			_enemy_shot.rpc_id(id, _enemy_kinds.find(kind), from, to)


@rpc("authority", "call_remote", "unreliable")
func _enemy_shot(kind: int, from: Vector3, to: Vector3) -> void:
	if is_open() and kind >= 0 and kind < _enemy_kinds.size():
		world.enemies.show_shot(ItemDb.get_item(Enemy.KINDS[_enemy_kinds[kind]]["gun"]), from, to)


# --- Requests to the host ------------------------------------------------------------------

func ask(what: String) -> void:
	if is_open():
		_ask.rpc_id(1, what)


@rpc("any_peer", "call_remote", "reliable")
func _ask(what: String) -> void:
	if not is_open() or not Net.is_host():
		return
	match what:
		"gate":
			world.gate.begin()
		"sleep":
			if world.is_night() and not world.enemies.is_anyone_fighting():
				world.sleep()


func tell_all(text: String, item := "") -> void:
	tell_here(text, item)
	if is_open() and Net.is_host():
		for id in _ready_peers:
			_tell.rpc_id(id, text, item)


@rpc("authority", "call_remote", "reliable")
func _tell(text: String, item: String) -> void:
	tell_here(text, item)


func tell_here(text: String, item := "") -> void:
	if is_open() and stage.player:
		stage.player.survivor.notice.emit(text.left(120), item if ItemDb.ITEMS.has(item) else "")


func stage_done() -> void:
	for id in _ready_peers:
		_stage_done.rpc_id(id, world.enemies.kills)


@rpc("authority", "call_remote", "reliable")
func _stage_done(kills: int) -> void:
	if is_open():
		world.enemies.kills = kills
		world.gate.passed.emit()


# --- Snapshots --------------------------------------------------------------------------------

func _pack() -> PackedByteArray:
	var b := StreamPeerBuffer.new()
	b.put_float(world.cycle.hour)
	b.put_u8(world.cycle.weather)
	b.put_u8(world.gate.state)
	b.put_float(world.gate.progress)
	b.put_u16(world.enemies.kills)
	b.put_u8(world.wildlife.animals.size())
	for animal in world.wildlife.animals:
		_put_body(b, animal.nid, _animal_kinds.find(animal.kind), animal.global_position, animal._heading, animal._speed)
		b.put_u8(animal.state)
	b.put_u8(world.enemies.enemies.size())
	for enemy in world.enemies.enemies:
		_put_body(b, enemy.nid, _enemy_kinds.find(enemy.kind), enemy.global_position, enemy._heading, enemy.horizontal_speed())
		b.put_u8(enemy.state | int(enemy.stance) << 2 | int(enemy.key_holder) << 4 | int(enemy._sees or enemy._at_wall) << 5 | int(enemy._gathers) << 6)
		b.put_u8(clampi(ceili(enemy.health / float(Enemy.KINDS[enemy.kind]["health"]) * 250.0), 0, 250))
		b.put_8(clampi(int(enemy._pitch * 60.0), -120, 120))
	return b.data_array


func _put_body(b: StreamPeerBuffer, nid: int, kind: int, at: Vector3, heading: float, speed: float) -> void:
	b.put_u16(nid)
	b.put_u8(kind)
	b.put_16(int(at.x * 200.0))
	b.put_16(int(at.z * 200.0))
	b.put_u8(int(fposmod(heading, TAU) / TAU * 256.0) & 255)
	b.put_u8(clampi(int(speed * 25.0), 0, 255))


@rpc("authority", "call_remote", "unreliable_ordered")
func _world_state(data: PackedByteArray) -> void:
	if not is_open():
		return
	silent = 0.0
	_snapshot += 1
	var b := StreamPeerBuffer.new()
	b.data_array = data
	world.cycle.follow(b.get_float(), b.get_u8() as SkyCycle.Weather)
	world.gate.follow(b.get_u8() as Gate.State, b.get_float())
	world.enemies.kills = b.get_u16()
	for i in b.get_u8():
		var nid := b.get_u16()
		var kind: String = _animal_kinds[b.get_u8()]
		var at := world.ground(Vector3(b.get_16() / 200.0, 0.0, b.get_16() / 200.0))
		var heading := b.get_u8() / 256.0 * TAU
		var speed := b.get_u8() / 25.0
		var state := b.get_u8() as Animal.State
		var animal := world.wildlife.puppet(nid, kind, at)
		animal.follow(at, heading, speed, state)
		_seen[nid] = _snapshot
	for i in b.get_u8():
		var nid := b.get_u16()
		var kind: String = _enemy_kinds[b.get_u8()]
		var at := world.ground(Vector3(b.get_16() / 200.0, 0.0, b.get_16() / 200.0))
		var heading := b.get_u8() / 256.0 * TAU
		var speed := b.get_u8() / 25.0
		var flags := b.get_u8()
		var share := b.get_u8() / 250.0
		var pitch := b.get_8() / 60.0
		var enemy := world.enemies.puppet(nid, kind, at)
		enemy.follow(at, heading, speed, flags, share, pitch)
		_seen[nid] = _snapshot
		if kind == "commander" and not enemy.is_dead():
			world.gate.commander = enemy
	for animal in world.wildlife.animals.duplicate():
		if _seen.get(animal.nid, 0) != _snapshot:
			world.wildlife.remove(animal)
	for enemy in world.enemies.enemies.duplicate():
		if _seen.get(enemy.nid, 0) != _snapshot:
			world.enemies.remove(enemy)
