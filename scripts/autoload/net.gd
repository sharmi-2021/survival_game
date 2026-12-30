extends Node
## Playing together. One player hosts: their device runs the animals, enemies,
## time and gate, and the others show what it says. Autoload name: Net.
##
## Everybody runs their own body and bag. That is fair among friends who share a
## code. It does not stop somebody from cheating in their own bag.

signal changed                         ## Players came, left or got ready.
signal room_opened
signal ended(why: String)

const MAX_PLAYERS := 4
const NAMES: Array[String] = ["Tiger", "Falcon", "Panther", "Cobra", "Eagle", "Wolf", "Rhino", "Jaguar", "Hawk", "Bison"]
const COLORS: Array[Color] = [Color("7ee081"), Color("6cc3ff"), Color("ffb84d"), Color("e58bff")]
const PUBLIC_PAGE := "https://sharmi-2021.github.io/survival_game/"

var sync := WorldSync.new()
var players: Dictionary[int, Dictionary] = {}   ## Id -> {"name", "seat"}.
var my_name := ""
var code := ""
var is_running := false                ## A stage has been started.
var opens_scenes := true               ## The tests build their stages themselves.
var last_problem := ""                 ## Why the last game ended, for the menu.

var _link: RoomLink


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	my_name = "%s %d" % [NAMES.pick_random(), randi_range(1, 99)]
	sync.name = "Sync"
	add_child(sync)
	multiplayer.connected_to_server.connect(func() -> void: _hello.rpc_id(1, my_name, version()))
	multiplayer.server_disconnected.connect(func() -> void: stop("The host left the game"))
	multiplayer.peer_disconnected.connect(_on_left)
	multiplayer.connection_failed.connect(func() -> void: stop("The connection failed"))


static func version() -> String:
	return ProjectSettings.get_setting("application/config/version")


func is_active() -> bool:
	return not players.is_empty()


func is_client() -> bool:
	return is_active() and not multiplayer.is_server()


func is_host() -> bool:
	return is_active() and multiplayer.is_server()


func my_id() -> int:
	return multiplayer.get_unique_id() if is_active() else 1


func color_of(id: int) -> Color:
	return COLORS[int(players.get(id, {}).get("seat", 0)) % COLORS.size()]


func name_of(id: int) -> String:
	return players.get(id, {}).get("name", "A friend")


# --- Rooms -------------------------------------------------------------------------

func open_room() -> void:
	stop()
	_make_link()
	_link.may_join = func(their_version: String) -> String:
		if players.size() >= MAX_PLAYERS:
			return "This room is full"
		return "" if their_version == version() else "You and your friend have different versions. Reload the page, or install the newest app"
	_link.opened.connect(func() -> void:
		code = _link.code
		if players.is_empty():
			begin_hosting(_link.peer)
		room_opened.emit())
	_link.host()


func join_room(room: String) -> void:
	stop()
	_make_link()
	code = room
	_link.join(room)
	multiplayer.multiplayer_peer = _link.peer


func _make_link() -> void:
	_link = RoomLink.new()
	var own := local_broker()
	if own != "":
		_link.broker = own
	_link.failed.connect(func(why: String) -> void: stop(why))
	add_child(_link)


## Tests on this computer may use their own broker: ?broker=9000
static func local_broker() -> String:
	var port := url_value("broker")
	return "ws://127.0.0.1:%d/peerjs" % int(port) if port.is_valid_int() else ""


## Also used by the tests, with another kind of connection.
func begin_hosting(peer: MultiplayerPeer) -> void:
	multiplayer.multiplayer_peer = peer
	players = {1: {"name": my_name, "seat": 0}}
	changed.emit()


func stop(why := "") -> void:
	var was_playing := is_running
	last_problem = why
	is_running = false
	players.clear()
	code = ""
	sync.close()
	if _link:
		_link.close()
		_link.queue_free()
		_link = null
	var old := multiplayer.multiplayer_peer
	if old and old.get_class() != "OfflineMultiplayerPeer":      # the small web engine has no such class
		multiplayer.multiplayer_peer = null
		old.close()
	if why != "":
		ended.emit(why)
	if was_playing and why != "" and opens_scenes:
		SceneLoader.go_to(SceneLoader.MAIN_MENU)


@rpc("any_peer", "call_remote", "reliable")
func _hello(their_name: String, their_version: String) -> void:
	var id := multiplayer.get_remote_sender_id()
	if not multiplayer.is_server() or players.has(id):
		return
	if players.size() >= MAX_PLAYERS or their_version != version():
		multiplayer.multiplayer_peer.disconnect_peer(id)
		return
	var seats := players.values().map(func(p: Dictionary) -> int: return p["seat"])
	var seat := 0
	while seat in seats:
		seat += 1
	players[id] = {"name": clean_name(their_name), "seat": seat}
	_roster.rpc(players)
	changed.emit()
	if is_running:
		_start.rpc_id(id, Campaign.stage)


static func clean_name(text: String) -> String:
	var kept := ""
	for letter in text.left(14):
		if letter.unicode_at(0) >= 32:
			kept += letter
	return kept.strip_edges() if kept.strip_edges() != "" else "Friend"


@rpc("authority", "call_remote", "reliable")
func _roster(list: Dictionary) -> void:
	var before := players.keys()
	players.clear()
	for id: int in list:
		players[id] = {"name": clean_name(str(list[id]["name"])), "seat": int(list[id]["seat"])}
	for id: int in before:
		if not players.has(id):
			sync.forget(id)
	changed.emit()


func _on_left(id: int) -> void:
	if not players.has(id):
		return
	sync.tell_here("%s left the game" % name_of(id))
	sync.forget(id)
	players.erase(id)
	if multiplayer.is_server():
		_roster.rpc(players)
	changed.emit()


## Host: everybody goes to a stage.
func start_stage(index: int) -> void:
	is_running = true
	_start.rpc(index)
	_enter(index)


@rpc("authority", "call_remote", "reliable")
func _start(index: int) -> void:
	is_running = true
	_enter(index)


func _enter(index: int) -> void:
	sync.close()
	Campaign.start(index)
	if not opens_scenes:
		return
	while SceneLoader.is_busy():
		await get_tree().process_frame
	SceneLoader.go_to(SceneLoader.FOREST_STAGE)


# --- Links for friends -------------------------------------------------------------

static func url_value(key: String) -> String:
	if not OS.has_feature("web"):
		return ""
	var value: Variant = JavaScriptBridge.eval("new URLSearchParams(location.search).get('%s') || ''" % key, true)
	return str(value) if value != null else ""


func room_url() -> String:
	return "%s?room=%s" % [PUBLIC_PAGE, code]


## Opens the phone's share menu, or copies the link. Returns what happened.
func share_room() -> String:
	if not OS.has_feature("web"):
		DisplayServer.clipboard_set(room_url())
		return "Link copied"
	var shared: Variant = JavaScriptBridge.eval("""(() => {
		const url = location.origin.startsWith('http') ? location.origin + location.pathname + '?room=%s' : '%s';
		if (navigator.share) { navigator.share({title: '100 Days', text: 'Play 100 Days with me. Room %s', url}).catch(() => {}); return 'share'; }
		if (navigator.clipboard) { navigator.clipboard.writeText(url).catch(() => {}); return 'copy'; }
		return '';
	})()""" % [code, room_url(), code], true)
	return {"share": "Choose who gets the link", "copy": "Link copied. Send it to your friends"}.get(str(shared), "Tell your friends the number")
