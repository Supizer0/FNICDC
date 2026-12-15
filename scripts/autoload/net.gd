extends Node
## Lobby and session networking over ENet.
##
## The host (peer 1) is authoritative: it assigns every player a slot
## (slot 0/1/2 = Map 1/2/3), starts the night for everyone at once, runs the
## shared clock (see night_clock.gd) and decides when the night is lost.

signal players_changed
signal connection_succeeded
signal connection_failed
signal session_ended(reason: String)
signal player_status_changed(peer_id: int, status: String)
signal night_failed

const DEFAULT_PORT := 7777
const MAX_PLAYERS := 3
const GAME_SCENE := "res://scenes/game.tscn"
const MENU_SCENE := "res://scenes/main_menu.tscn"

## peer_id -> {"name": String, "slot": int, "status": String}
var players: Dictionary = {}
var local_name := "Guard"
var night := 1
var seconds_per_hour := 90.0
var in_night := false
var _loaded_peers: Dictionary = {}


func _ready() -> void:
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)


# --- Queries ---------------------------------------------------------------

func is_online() -> bool:
	var peer := multiplayer.multiplayer_peer
	return peer != null and not (peer is OfflineMultiplayerPeer) \
		and peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED


func is_host() -> bool:
	return multiplayer.is_server()


func local_id() -> int:
	return multiplayer.get_unique_id()


func get_local_slot() -> int:
	var me: Dictionary = players.get(local_id(), {})
	return int(me.get("slot", 0))


func get_player_name(peer_id: int) -> String:
	var p: Dictionary = players.get(peer_id, {})
	return str(p.get("name", "Guard %d" % peer_id))


# --- Hosting / joining -----------------------------------------------------

func host_game(player_name: String, port: int = DEFAULT_PORT) -> Error:
	leave()
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(port, MAX_PLAYERS - 1)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	local_name = _clean_name(player_name)
	players = {1: _new_player(local_name, 0)}
	players_changed.emit()
	return OK


func join_game(player_name: String, address: String, port: int = DEFAULT_PORT) -> Error:
	leave()
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(address.strip_edges(), port)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	local_name = _clean_name(player_name)
	return OK


func leave() -> void:
	var peer := multiplayer.multiplayer_peer
	if peer != null and not (peer is OfflineMultiplayerPeer):
		peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	players.clear()
	in_night = false
	players_changed.emit()


func request_slot(slot: int) -> void:
	_request_slot.rpc_id(1, slot)


func set_lobby_settings(new_night: int, new_seconds_per_hour: float) -> void:
	if not is_host():
		return
	night = clampi(new_night, 1, 99)
	seconds_per_hour = clampf(new_seconds_per_hour, 10.0, 600.0)
	_broadcast_lobby()


# --- Night flow ------------------------------------------------------------

func start_night() -> void:
	if not is_host() or in_night:
		return
	_loaded_peers.clear()
	_begin_night.rpc(night, seconds_per_hour)


## Called by the game scene once the local map is built.
func report_loaded() -> void:
	_peer_loaded.rpc_id(1)


## Called by the game scene when the local player dies.
func report_status(status: String) -> void:
	_report_status.rpc_id(1, status)


## Called by every game scene when its night is over (win or lose).
func return_to_lobby() -> void:
	in_night = false
	for id in players:
		players[id]["status"] = "lobby"
	get_tree().change_scene_to_file.call_deferred(MENU_SCENE)


## Host only: the clock reached 6 AM with at least one player alive.
func on_night_survived() -> void:
	if is_host():
		night += 1
		_broadcast_lobby()


# --- RPCs ------------------------------------------------------------------

@rpc("any_peer", "reliable")
func _register_player(player_name: String) -> void:
	if not is_host():
		return
	var id := multiplayer.get_remote_sender_id()
	var slot := _free_slot()
	if in_night:
		_kick.rpc_id(id, "A night is already in progress.")
		return
	if slot == -1:
		_kick.rpc_id(id, "The lobby is full (3 guards max).")
		return
	players[id] = _new_player(_clean_name(player_name), slot)
	_broadcast_lobby()


@rpc("any_peer", "call_local", "reliable")
func _request_slot(slot: int) -> void:
	if not is_host() or in_night or slot < 0 or slot >= MAX_PLAYERS:
		return
	var id := _sender()
	for other in players:
		if other != id and int(players[other]["slot"]) == slot:
			return
	if players.has(id):
		players[id]["slot"] = slot
		_broadcast_lobby()


@rpc("authority", "reliable")
func _sync_lobby(new_players: Dictionary, new_night: int, new_sph: float) -> void:
	players = new_players
	night = new_night
	seconds_per_hour = new_sph
	players_changed.emit()


@rpc("authority", "reliable")
func _kick(reason: String) -> void:
	leave()
	session_ended.emit(reason)


@rpc("authority", "call_local", "reliable")
func _begin_night(new_night: int, sph: float) -> void:
	night = new_night
	seconds_per_hour = sph
	in_night = true
	for id in players:
		players[id]["status"] = "alive"
	get_tree().change_scene_to_file.call_deferred(GAME_SCENE)


@rpc("any_peer", "call_local", "reliable")
func _peer_loaded() -> void:
	if not is_host():
		return
	_loaded_peers[_sender()] = true
	_try_start_clock()


@rpc("any_peer", "call_local", "reliable")
func _report_status(status: String) -> void:
	if not is_host():
		return
	_apply_status.rpc(_sender(), status)
	_check_everyone_dead()


@rpc("authority", "call_local", "reliable")
func _apply_status(peer_id: int, status: String) -> void:
	if players.has(peer_id):
		players[peer_id]["status"] = status
	player_status_changed.emit(peer_id, status)


@rpc("authority", "call_local", "reliable")
func _night_failed() -> void:
	NightClock.stop()
	night_failed.emit()


# --- Internals ---------------------------------------------------------------

func _try_start_clock() -> void:
	if NightClock.running:
		return
	for id in players:
		if not _loaded_peers.has(id):
			return
	NightClock.start_night(seconds_per_hour)


func _check_everyone_dead() -> void:
	if not in_night or not NightClock.running:
		return
	for id in players:
		if players[id]["status"] == "alive":
			return
	_night_failed.rpc()


func _broadcast_lobby() -> void:
	_sync_lobby.rpc(players, night, seconds_per_hour)
	players_changed.emit()


func _sender() -> int:
	var id := multiplayer.get_remote_sender_id()
	return id if id != 0 else multiplayer.get_unique_id()


func _free_slot() -> int:
	for slot in MAX_PLAYERS:
		var taken := false
		for id in players:
			if int(players[id]["slot"]) == slot:
				taken = true
		if not taken:
			return slot
	return -1


func _new_player(player_name: String, slot: int) -> Dictionary:
	return {"name": player_name, "slot": slot, "status": "lobby"}


func _clean_name(n: String) -> String:
	n = n.strip_edges().left(16)
	return n if n != "" else "Guard"


func _on_connected_to_server() -> void:
	_register_player.rpc_id(1, local_name)
	connection_succeeded.emit()


func _on_connection_failed() -> void:
	leave()
	connection_failed.emit()


func _on_server_disconnected() -> void:
	var was_in_night := in_night
	leave()
	session_ended.emit("The host closed the session.")
	if was_in_night:
		get_tree().change_scene_to_file.call_deferred(MENU_SCENE)


func _on_peer_disconnected(id: int) -> void:
	if not is_host() or not players.has(id):
		return
	players.erase(id)
	_loaded_peers.erase(id)
	_broadcast_lobby()
	if in_night:
		_apply_status.rpc(id, "disconnected")
		_try_start_clock()
		_check_everyone_dead()
