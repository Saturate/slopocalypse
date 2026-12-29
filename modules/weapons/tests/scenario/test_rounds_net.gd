extends GdUnitTestSuite
## A real server and client in one process over ENet (#566): a client is told when a round
## leaves a gun and later what it hit, and keeps nothing about it afterwards.

const PLAYER := "res://modules/player/scenes/player.tscn"
const RIFLE := "res://modules/weapons/scenes/rifle.tscn"

var _server: Node
var _client: Node
var _server_peer: ENetMultiplayerPeer
var _client_peer: ENetMultiplayerPeer
var _heard: Array[String] = []
var _last: Dictionary = {}
var _wall: StaticBody3D


func _branch(branch_name: String) -> Node:
	var root := Node.new()
	root.name = branch_name
	add_child(root)
	var flights := RoundFlights.new()
	flights.name = "RoundFlights"
	root.add_child(flights)
	return root


func before_test() -> void:
	_server = _branch("Server")
	_client = _branch("Client")
	var port := 8250 + randi() % 60
	_server_peer = ENetMultiplayerPeer.new()
	assert_int(_server_peer.create_server(port, 4)).is_equal(OK)
	var server_api := SceneMultiplayer.new()
	server_api.multiplayer_peer = _server_peer
	get_tree().set_multiplayer(server_api, _server.get_path())
	_client_peer = ENetMultiplayerPeer.new()
	assert_int(_client_peer.create_client("127.0.0.1", port)).is_equal(OK)
	var client_api := SceneMultiplayer.new()
	client_api.multiplayer_peer = _client_peer
	get_tree().set_multiplayer(client_api, _client.get_path())
	for i in 120:
		if _client.multiplayer.get_unique_id() > 1 and _server.multiplayer.get_peers().size() == 1:
			break
		await get_tree().process_frame
	_heard.clear()
	EventBus.subscribe(&"weapon.fired", _on_fired)
	EventBus.subscribe(&"weapon.landed", _on_landed)


func after_test() -> void:
	EventBus.unsubscribe(&"weapon.fired", _on_fired)
	EventBus.unsubscribe(&"weapon.landed", _on_landed)
	var client_path := _client.get_path()
	var server_path := _server.get_path()
	_client.free()
	_server.free()
	_client_peer.close()
	_server_peer.close()
	get_tree().set_multiplayer(null, client_path)
	get_tree().set_multiplayer(null, server_path)


## Both sides publish on the same bus here; the gun says whose event it is.
func _side(p: Dictionary) -> String:
	return "client" if _client.is_ancestor_of(p["weapon"] as Node) else "server"


func _on_fired(p: Dictionary) -> void:
	_heard.append(_side(p) + " fired")


func _on_landed(p: Dictionary) -> void:
	_heard.append(_side(p) + " landed")
	if _side(p) == "client":
		_last = p
	else:
		# Both sides share one tree here: gone before the client looks for it.
		_wall.queue_free()


func _shooter(side: Node) -> HitscanWeapon:
	var player: PlayerController = (load(PLAYER) as PackedScene).instantiate()
	player.name = "Shooter"
	player.add_to_group(&"players")
	player.get_node("NetSync").free()
	side.add_child(player)
	player.set_physics_process(false)
	var gun: HitscanWeapon = (load(RIFLE) as PackedScene).instantiate()
	gun.name = "Gun"
	gun.holder = player
	player.get_node("Head/Camera").add_child(gun)
	return gun


func test_a_client_hears_of_the_shot_and_later_of_what_it_hit() -> void:
	var gun := _shooter(_server)
	_shooter(_client)
	_wall = StaticBody3D.new()
	_wall.name = "OnlyOnTheServer"
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(20, 20, 0.2)
	shape.shape = box
	_wall.add_child(shape)
	_server.add_child(_wall)
	_wall.global_position = Vector3(0, 0, -120)
	await get_tree().physics_frame
	var flights := RoundFlights.of(gun)
	assert_object(flights.get_parent()).is_same(_server)
	flights.server_launch(gun, Vector3(0, 1, 0), Vector3.FORWARD * 900.0, {"round": HitscanWeapon.round_data("ammo_556"), "damage": 10.0, "penetration": 0.0, "tracer": true})
	for i in 120:
		if _heard.has("client landed"):
			break
		await get_tree().process_frame
	assert_array(_heard).contains_exactly_in_any_order(["server fired", "server landed", "client fired", "client landed"])
	assert_int(_heard.find("client fired")).is_less(_heard.find("client landed"))
	assert_bool(bool(_last["tracer"])).is_true()
	assert_bool(bool(_last["struck"])).override_failure_message("it hit something this client has not loaded").is_true()
	assert_object(_last["collider"]).is_null()
	assert_array((_client.get_node("RoundFlights") as RoundFlights).in_flight()).is_empty()
	assert_array(flights.in_flight()).is_empty()
