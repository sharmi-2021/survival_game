class_name RoomLink
extends Node
## Finds the other players of a room and connects them directly (WebRTC).
##
## A small free broker (PeerServer, the one PeerJS uses) only passes on the
## first messages, so that two devices can find each other. The game itself then
## runs from device to device. When a mobile network does not allow that, the
## relay servers in ICE carry the data. Nothing here is a secret.

signal opened                          ## Host: the room can be joined.
signal failed(why: String)

const BROKER := "wss://0.peerjs.com/peerjs"
const PREFIX := "hundred-days-survivors-"
const ICE := {"iceServers": [
	{"urls": ["stun:stun.l.google.com:19302"]},
	{"urls": ["turn:eu-0.turn.peerjs.com:3478", "turn:us-0.turn.peerjs.com:3478"], "username": "peerjs", "credential": "peerjsp"},
]}
const JOIN_SECONDS := 25.0
const HEARTBEAT := 5.0

var broker := BROKER
var code := ""
var is_host := false
var peer: WebRTCMultiplayerPeer
## Host: asked before somebody comes in. Returns "" or the reason why not.
var may_join := func(_version: String) -> String: return ""

var _socket: WebSocketPeer
var _token := "%x" % (randi() | 1)
var _my_id := ""
var _net_id := 1
var _links: Dictionary[String, WebRTCPeerConnection] = {}   ## Broker id -> connection.
var _has_room := false                 ## Host: friends already know this number, so it must stay.
var _beat := HEARTBEAT
var _retry := 0.0
var _join_left := INF
var _tries := 0


func host() -> void:
	is_host = true
	peer = WebRTCMultiplayerPeer.new()
	peer.create_server()
	_new_code()
	_connect_broker()


func join(code_: String) -> void:
	is_host = false
	code = code_
	_net_id = randi_range(2, 0x7ffffffe)
	_my_id = "%s%x" % [PREFIX, randi()] + "%x" % randi()
	_join_left = JOIN_SECONDS
	peer = WebRTCMultiplayerPeer.new()
	peer.create_client(_net_id)
	_connect_broker()


func close() -> void:
	set_process(false)
	for link: WebRTCPeerConnection in _links.values():
		link.close()
	_links.clear()
	if _socket:
		_socket.close()


func _new_code() -> void:
	code = "%05d" % randi_range(10000, 99999)
	_my_id = PREFIX + code


func _connect_broker() -> void:
	_socket = WebSocketPeer.new()
	var error := _socket.connect_to_url("%s?key=peerjs&id=%s&token=%s&version=1.5.5" % [broker, _my_id, _token])
	if error != OK:
		_socket = null
		_broker_lost()


func _broker_lost() -> void:
	_socket = null
	if not is_host and peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
		return                              # already playing, the broker is not needed any more
	_tries += 1
	if _tries > 3 and not _has_room:
		_fail("The meeting server cannot be reached. Check your internet connection and use the public page of the game")
		return
	_retry = minf(2.0 * _tries, 10.0)


func _fail(why: String) -> void:
	close()
	failed.emit(why)


func _process(delta: float) -> void:
	if _retry > 0.0:
		_retry -= delta
		if _retry <= 0.0:
			_connect_broker()
	if not is_host and _join_left < INF:
		if peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
			_join_left = INF
			if _socket:
				_socket.close()
		else:
			_join_left -= delta
			if _join_left <= 0.0:
				_fail("No connection to the room. Ask your friend to keep the game open, then try again")
				return
	if _socket == null:
		return
	_socket.poll()
	match _socket.get_ready_state():
		WebSocketPeer.STATE_OPEN:
			_beat -= delta
			if _beat <= 0.0:
				_beat = HEARTBEAT
				_socket.send_text('{"type":"HEARTBEAT"}')
			while _socket and _socket.get_available_packet_count() > 0:
				var message: Variant = JSON.parse_string(_socket.get_packet().get_string_from_utf8())
				if message is Dictionary:
					_receive(message)
		WebSocketPeer.STATE_CLOSED:
			_broker_lost()


func _send(type: String, to: String, payload: Dictionary) -> void:
	if _socket and _socket.get_ready_state() == WebSocketPeer.STATE_OPEN:
		_socket.send_text(JSON.stringify({"type": type, "dst": to, "payload": payload}))


func _receive(message: Dictionary) -> void:
	var from := str(message.get("src", ""))
	var payload: Dictionary = message["payload"] if message.get("payload") is Dictionary else {}
	match message.get("type", ""):
		"OPEN":
			_tries = 0
			if is_host:
				_has_room = true
				opened.emit()
			elif _links.is_empty():
				_call_host()
		"ID-TAKEN":
			_socket.close()
			_socket = null
			if _has_room:
				_retry = 3.0                     # our own old line is still open
			elif is_host:
				_new_code()
				_connect_broker()
		"OFFER":
			if is_host:
				_answer(from, payload)
		"ANSWER":
			if payload.has("refused"):
				_fail(str(payload["refused"]).left(120))
			elif _links.has(from):
				_links[from].set_remote_description("answer", str(payload.get("sdp", "")))
		"CANDIDATE":
			if _links.has(from):
				_links[from].add_ice_candidate(str(payload.get("mid", "")), int(payload.get("index", 0)), str(payload.get("name", "")))
		"EXPIRE":
			if not is_host and _join_left < INF:
				_fail("There is no room %s. Check the number with your friend" % code)


func _new_link(other: String) -> WebRTCPeerConnection:
	var link := WebRTCPeerConnection.new()
	link.initialize(ICE)
	link.session_description_created.connect(func(type: String, sdp: String) -> void:
		link.set_local_description(type, sdp)
		if type == "offer":
			_send("OFFER", other, {"sdp": sdp, "id": _net_id, "version": Net.version()})
		else:
			_send("ANSWER", other, {"sdp": sdp}))
	link.ice_candidate_created.connect(func(mid: String, index: int, name_: String) -> void:
		_send("CANDIDATE", other, {"mid": mid, "index": index, "name": name_}))
	_links[other] = link
	return link


func _call_host() -> void:
	var link := _new_link(PREFIX + code)
	peer.add_peer(link, 1)
	link.create_offer()


func _answer(from: String, payload: Dictionary) -> void:
	var id := int(payload.get("id", 0))
	var why: String = may_join.call(str(payload.get("version", "")))
	if id < 2 or peer.has_peer(id):
		why = "Please try again"
	if why != "":
		_send("ANSWER", from, {"refused": why})
		return
	var link := _new_link(from)
	peer.add_peer(link, id)
	link.set_remote_description("offer", str(payload.get("sdp", "")))
