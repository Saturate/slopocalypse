class_name NetSession
extends Node
## Networking session, registered as the `Net` autoload. The mode comes from the command
## line (after `--`):
##   --server[=PORT]        dedicated server: headless, no local player
##   --connect=HOST[:PORT]  client joining a server
##   --solo                 solo without the main menu
##   (nothing)              a windowed game shows the main menu (Solo, Host, Join); headless
##                          or tool runs go straight to solo
## Server-only extras: --bind=IP and --quit-when-empty (quit once the last player leaves, or
## if nobody joins at all). Solo passes both.
## Scenes run without Boot (tests, captures) keep Godot's offline peer, which makes this
## instance peer 1 and the server.
##
## Players say who they are right after connecting (`PlayerProfile`: a name and a per-install
## key). The server announces a peer with `peer_joined` only once it has, so everything
## downstream can ask `identity_of(peer)`; one that stays silent is dropped.
##
## Test hook: --net-report-after=FRAMES prints a NET-REPORT line and quits, so tools can
## check a session from the outside. A client or solo game counts physics frames from when its
## own player is in the world, and tells its server once it has reported; a server counts from
## its first player and reports and stops only once every client on it has reported.

## Server: a peer connected and said who they are.
signal peer_joined(peer_id: int)
## Server: a peer is gone, but nothing has forgotten them yet (last chance to save them).
signal peer_leaving(peer_id: int)
signal peer_left(peer_id: int)
## About to quit on its own (the last player left, a test hook): last chance to save.
signal stopping
## This instance's session is over and the menu comes back; `reason` is empty when the player
## chose to leave.
signal left(reason: String)
## Fired when this instance's own connection to its server is up.
signal connected

enum Mode { SOLO, SERVER, CLIENT }

const DEFAULT_PORT := 7777
const MAX_CLIENTS := 8
const SOLO_CONNECT_TRIES := 5
## How long a --quit-when-empty server waits for its first player before giving up.
const FIRST_JOIN_SECONDS := 30.0
## How long joining a server waits before saying it cannot be reached.
const JOIN_TIMEOUT_MS := 8000
## After joining, on both ends. ENet's own minimum is 5 s, but building the world after a
## join stalled a slow machine's frames for 6 s and dropped the connection; a dead peer is
## still noticed within 15 to 30 s.
const ENET_TIMEOUT_LIMIT := 32
const ENET_TIMEOUT_MIN_MS := 15000
const ENET_TIMEOUT_MAX_MS := 30000
## How long a connected peer has to say who they are before the server drops them.
const HELLO_SECONDS := 10.0
## A gap between physics ticks this long is logged in tool runs (see `_note_stall`).
const STALL_LOG_MS := 1500
## How long a kicked peer has to receive the reason and hang up before the line is cut,
## counted in physics ticks: a long frame (the server loading its world) runs at most
## `physics/common/max_physics_steps_per_frame` of them (Godot's default 8, about 0.13 s), so
## the peer always gets several polled frames to answer in.
const KICK_SECONDS := 0.5
const MAX_NAME_LENGTH := 32
const MAX_KEY_LENGTH := 64
## Goes up whenever an RPC's arguments change anywhere in the game, or a new RPC is added: the
## version alone does not catch two builds of one version. A client and server must run the
## same version and protocol, or an older client would join and silently lose every effect
## whose replay it can no longer decode (#397). `_hello`, `_kicked` and `_version` must never
## change their arguments: they are how an older client is told to update.
## 2: the world module tells joining clients which world it plays (#472).
## 3: tool-run clients tell the server they have reported (`_wrote_report`).
## 4: spawned nodes without a synchronizer carry NetGate's, so spawns list one more (#552).
## 5: shots carry the server's headshot verdict (#596).
## 6: shots say whether the round is a tracer (#564).
## 7: the weather module sends how wet the ground is (#631).
## 8: and the rest of the weather with it (#631).
## 10: shots say what armour made of them, and what everyone wears is sent (#565).
## 12: the food module tells each player how hungry and thirsty they are (#568).
## 13: a round leaving a gun and what it hits are told apart, as it takes time to fly (#566).
const PROTOCOL := 13
## How long a --net-report-after server waits for its clients' reports before it stops anyway.
const REPORT_WAIT_SECONDS := 60.0
## Versions are compared up to this many characters, on both sides alike.
const MAX_VERSION_LENGTH := 64

var mode: Mode = Mode.SOLO
var port := DEFAULT_PORT
var host := "127.0.0.1"
## Arguments a menu choice adds to this session (the test range's `--range`): modules read
## them through `session_args()`, and a solo server gets them like the command line's.
var extra_args := PackedStringArray()

## Pid of the server this solo session started, or -1.
var solo_server_pid := -1

var _bind_ip := ""
var _quit_when_empty := false
var _had_peers := false
var _connect_tries := 0
var _waited_for_first := 0.0

var _report_after := -1
var _last_tick_ms := 0
var _frames := 0
## Client or solo: this instance's own player is in the world, so its report clock runs.
var _in_play := false
## Client or solo: the world is loaded and announced here (`world.ready`), or there is none.
var _world_ready := false
## Server: someone has joined (said hello and was let in), which starts its report clock.
var _had_players := false
## Server: peers that said their report is out; seconds waited for the rest.
var _reported: Dictionary = {}
var _report_wait := 0.0
var _stopped := false

## Server: peer -> {name, key} once they said hello; peer -> seconds waited until then.
var _identities: Dictionary = {}
var _unnamed: Dictionary = {}
## Server: peers whose build was checked, peer -> "" when it matches, else why it does not.
var _builds: Dictionary = {}
## Client: why the server sent us away, shown when the connection drops.
var _kick_reason := ""
## Server: peers sent away, peer -> seconds left before the line is cut.
var _kicking: Dictionary = {}
## Keeps replication to joined peers (`replicates_to`).
var _gate: NetGate

## A person is at the keyboard: failures go back to the menu instead of quitting or erroring.
var interactive := false
## Boot shows the menu instead of starting a session.
var awaiting_menu := false
## Why the last session ended, for the menu to show. Empty after a normal leave.
var menu_message := ""
## The address this instance hosts on when it hosts for friends, or 0.
var hosting_port := 0


## True for a windowed game started without a mode or a tool hook: that is a player who
## wants to choose.
static func wants_menu(args: PackedStringArray, headless: bool) -> bool:
	if headless:
		return false
	for arg in args:
		for prefix in ["--server", "--connect=", "--solo", "--bot=", "--net-report-after="]:
			if arg.begins_with(prefix):
				return false
	return true


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	_parse(args)
	var headless := DisplayServer.get_name() == "headless"
	interactive = not headless and not Array(args).any(func(a: String) -> bool: return a.begins_with("--bot=") or a.begins_with("--net-report-after="))
	awaiting_menu = wants_menu(args, headless)
	match mode:
		Mode.SERVER:
			_start_server()
		Mode.CLIENT:
			_start_client()
		_:
			Log.info(&"net", "solo session")
	multiplayer.peer_connected.connect(func(id: int) -> void:
		Log.info(&"net", "peer %d connected" % id)
		_had_peers = true
		if multiplayer.is_server():
			var enet := multiplayer.multiplayer_peer as ENetMultiplayerPeer
			if enet != null:
				enet.get_peer(id).set_timeout(ENET_TIMEOUT_LIMIT, ENET_TIMEOUT_MIN_MS, ENET_TIMEOUT_MAX_MS)
			_unnamed[id] = 0.0)
	multiplayer.peer_disconnected.connect(_on_peer_left)
	multiplayer.connected_to_server.connect(func() -> void:
		Log.info(&"net", "connected as peer %d" % multiplayer.get_unique_id())
		_restore_timeout()
		_say_hello()
		connected.emit())
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_gone)
	_gate = NetGate.new()
	_gate.name = "Gate"
	_gate.session = self
	add_child(_gate)


## Called by Boot when the game runs without a mode: starts a private server process on
## localhost and joins it like any other client.
func start_solo() -> void:
	if mode != Mode.SOLO or awaiting_menu:
		return
	var p := SoloServer.pick_port()
	if p < 0:
		_fail("No free port for the solo server.")
		return
	_start_local_server(p, SoloServer.BIND_IP)


## Like solo, but the server listens on every interface at `listen_port` so friends can join
## this machine's address (a Tailscale IP, or a forwarded port).
func start_host(listen_port: int) -> void:
	if not SoloServer.is_free(listen_port):
		_fail("Port %d is already in use. Is another server running?" % listen_port)
		return
	hosting_port = listen_port
	_start_local_server(listen_port, "")


## Joins a server by address, from the menu.
func join(to_host: String, to_port: int) -> void:
	mode = Mode.CLIENT
	awaiting_menu = false
	host = to_host
	port = to_port
	_connect_tries = 0
	_start_client()


func _start_local_server(listen_port: int, bind: String) -> void:
	mode = Mode.SOLO
	awaiting_menu = false
	port = listen_port
	host = "127.0.0.1"
	_connect_tries = 0
	var log_file := ProjectSettings.globalize_path("user://logs/solo-server.log")
	solo_server_pid = SoloServer.start(port, session_args(), log_file, bind)
	if solo_server_pid < 0:
		_fail("Could not start the local server.")
		return
	# Tools read this line to find the child process and its log.
	Log.info(&"net", "solo server pid=%d port=%d log=%s" % [solo_server_pid, port, log_file])
	_start_client()


## Once in, the patient timeout returns: loading the world can stall frames for seconds,
## and the short join timeout would drop the connection over it.
func _restore_timeout() -> void:
	var peer := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if peer != null and mode == Mode.CLIENT:
		peer.get_peer(1).set_timeout(ENET_TIMEOUT_LIMIT, ENET_TIMEOUT_MIN_MS, ENET_TIMEOUT_MAX_MS)


func is_session_connected() -> bool:
	var peer := multiplayer.multiplayer_peer
	return peer != null and not peer is OfflineMultiplayerPeer and peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED


## Ends this instance's session and reloads Boot into the menu. A local server this game
## started quits on its own once nobody is left on it.
func leave(reason: String = "") -> void:
	if multiplayer.multiplayer_peer != null and not multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		multiplayer.multiplayer_peer.close()
	# As at start-up: with no peer at all, whatever the menu shows behind it can't ask who it is.
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	mode = Mode.SOLO
	hosting_port = 0
	solo_server_pid = -1
	_connect_tries = 0
	_identities.clear()
	_unnamed.clear()
	_builds.clear()
	_kicking.clear()
	_kick_reason = ""
	_in_play = false
	_world_ready = false
	forget_menu_choice()
	menu_message = reason
	awaiting_menu = true
	left.emit(reason)
	get_tree().reload_current_scene.call_deferred()


## What a menu choice added (the range, the benchmark) belongs to that session only; left in,
## the next Solo or Join would run it again, flags and all.
func forget_menu_choice() -> void:
	extra_args.clear()
	Features.reload(session_args())


## A session that cannot start: a player gets the menu and the reason, a tool run an error.
func _fail(reason: String) -> void:
	if interactive:
		Log.warn(&"net", reason)
		leave(reason)
	else:
		Log.error(&"net", reason)


func _on_peer_left(id: int) -> void:
	_unnamed.erase(id)
	_builds.erase(id)
	_kicking.erase(id)
	if not _identities.has(id):
		# Only a server learns who peers are; on a client this would misread every peer.
		Log.info(&"net", "peer %d left%s" % [id, " before saying who they are" if multiplayer.is_server() else ""])
	else:
		Log.info(&"net", "peer %d (%s) left" % [id, _identities[id]["name"]])
		peer_leaving.emit(id)
		peer_left.emit(id)
		_identities.erase(id)
	if _quit_when_empty and _had_peers and multiplayer.get_peers().is_empty():
		Log.info(&"net", "last player left; server quitting")
		_stop()


## A solo server needs a moment to start before it accepts, so solo retries a few times.
func _on_connection_failed() -> void:
	_connect_tries += 1
	if mode == Mode.SOLO and _connect_tries < SOLO_CONNECT_TRIES:
		Log.info(&"net", "solo server not up yet; retrying")
		_start_client()
		return
	if mode == Mode.SOLO:
		_fail("Could not reach the local server on port %d." % port)
		return
	_fail(join_help(host, port))


## What to check when joining `address`:`at` fails (#414). A playtester could not reach a
## server others joined fine; their network most likely blocked outbound UDP, which nothing
## in the old message pointed at.
static func join_help(address: String, at: int) -> String:
	return "\n".join(PackedStringArray([
		"Could not reach %s:%d. Things to check:" % [address, at],
		"- The address and port are right, and the server is running.",
		"- The server's firewall and router let in UDP port %d (the game uses UDP, not TCP)." % at,
		"- Your own network allows outgoing UDP; some work, school and public networks block it.",
		"- A VPN such as Tailscale or ZeroTier gets round a blocked port: join the host's VPN address instead.",
	]))


## A player goes back to the menu; a tool-run client left without a server would spam
## errors every frame, so it says why and closes.
func _on_server_gone() -> void:
	var why := _kick_reason if not _kick_reason.is_empty() else "The server closed the connection."
	if interactive:
		Log.warn(&"net", "server closed the connection: %s" % why)
		leave(why)
		return
	Log.warn(&"net", "server closed the connection (%s); quitting" % why)
	multiplayer.multiplayer_peer = null
	get_tree().quit(0)


## Server only: publishes an event here and replays it on every joined client, so effects
## (explosions, craters) happen everywhere while the decision stays on the server. Nodes in
## the payload travel as paths and are looked up again on the client. A client still saying
## hello has none of the spawned nodes yet (NetGate), so it would get nulls; what it missed
## reaches it with its catch-up on `peer_joined`.
func server_broadcast(topic: StringName, payload: Dictionary) -> void:
	EventBus.publish(topic, payload)
	if multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		return
	var peers := joined_peers()
	if peers.is_empty():
		return
	var encoded := _encode(payload)
	NetStats.add(StringName("event/" + topic), NetStats.size_of([topic, encoded]) * peers.size())
	for peer in peers:
		_replay.rpc_id(peer, topic, encoded)


@rpc("authority", "call_remote", "reliable")
func _replay(topic: StringName, encoded: Dictionary) -> void:
	EventBus.publish(topic, _decode(encoded))


func _encode(payload: Dictionary) -> Dictionary:
	var out := {}
	for key: Variant in payload:
		var value: Variant = payload[key]
		if value is Node:
			out[key] = {"__node": String((value as Node).get_path())}
		elif value is Object:
			out[key] = null
		else:
			out[key] = value
	return out


func _decode(encoded: Dictionary) -> Dictionary:
	var out := {}
	for key: Variant in encoded:
		var value: Variant = encoded[key]
		if value is Dictionary and (value as Dictionary).has("__node"):
			out[key] = get_node_or_null(NodePath(value["__node"]))
		else:
			out[key] = value
	return out


func _stop() -> void:
	# Physics can tick several times in the frame that quits; saving twice would be wasted.
	if _stopped:
		return
	_stopped = true
	stopping.emit()
	get_tree().quit(0)


## Client: tells the server who this is. Tool runs without `--name=` join as a guest so
## two of them on one machine do not share a name.
func _say_hello() -> void:
	# Before the hello, on the same reliable channel, so the server has it when the hello comes.
	_version.rpc_id(1, _claimed_version(), PROTOCOL)
	var profile := PlayerProfile.load_from()
	var fallback := profile.name if interactive else "Guest%d" % (multiplayer.get_unique_id() % 100000)
	_hello.rpc_id(1, PlayerProfile.name_from_args(OS.get_cmdline_user_args(), fallback), profile.key)


@rpc("any_peer", "call_remote", "reliable")
func _hello(player_name: String, key: String) -> void:
	var peer := multiplayer.get_remote_sender_id()
	if not multiplayer.is_server() or not _unnamed.has(peer):
		return
	_unnamed.erase(peer)
	# A client from before this check never sends its build: it is older than this server.
	var refused := str(_builds.get(peer, "This server runs %s; your game is older. Update to join." % _own_version()))
	_builds.erase(peer)
	if not refused.is_empty():
		Log.info(&"net", "refusing peer %d (%s): %s" % [peer, player_name.left(MAX_NAME_LENGTH), refused])
		server_kick(peer, refused)
		return
	_identities[peer] = {"name": player_name.strip_edges().left(MAX_NAME_LENGTH), "key": key.left(MAX_KEY_LENGTH)}
	Log.info(&"net", "peer %d is %s" % [peer, _identities[peer]["name"]])
	_had_players = true
	# What already exists reaches them before anything `peer_joined` sends.
	_gate.update_for(peer)
	peer_joined.emit(peer)


## Server: who a peer said they are, `{name, key}`, or `{}` before they have.
func identity_of(peer: int) -> Dictionary:
	return _identities.get(peer, {})


## Server: sends a peer away with a reason their menu shows.
func server_kick(peer: int, reason: String) -> void:
	if not multiplayer.get_peers().has(peer):
		return
	Log.info(&"net", "kicking peer %d: %s" % [peer, reason])
	_kicked.rpc_id(peer, reason)
	# Nothing new replicates to them from here on (NetGate); a peer still saying hello has
	# nothing to take back. What a joined player already has is left alone: taking it back
	# despawns their own body while their game still runs RPCs on it (#552).
	_kicking[peer] = KICK_SECONDS


## Server: whether replication (spawns and synchronized state) goes to `peer`: once their hello
## is accepted, and not while they are being kicked. The visibility filter of every
## synchronizer (NetGate); 0 (everyone) is never all of them.
func replicates_to(peer: int) -> bool:
	# A client's filters are asked only whether the server may call it; that is always so.
	if not multiplayer.is_server():
		return true
	return _identities.has(peer) and not _kicking.has(peer)


## Server: the connected peers replication goes to (`replicates_to`).
func joined_peers() -> Array[int]:
	var out: Array[int] = []
	for peer in multiplayer.get_peers():
		if replicates_to(peer):
			out.append(peer)
	return out


## Server: the kicked peers whose time to hang up ran out with this tick. Ticks down `kicking`;
## they stay in it, still kicked, until they are cut.
static func kicks_due(kicking: Dictionary, delta: float) -> Array[int]:
	var due: Array[int] = []
	for peer: int in kicking.keys():
		kicking[peer] = float(kicking[peer]) - delta
		if float(kicking[peer]) <= 0.0:
			due.append(peer)
	return due


## Server: hangs up on `peer` and treats them as gone at once. ENet drops a peer's channels the
## moment the server starts a disconnect but keeps the peer until the other end answers, and
## every replication packet sent to it meanwhile logs "Unable to send packet on channel 0"
## (#552); going through SceneMultiplayer stops replicating to them first. It does not report
## the peer as disconnected (nor does the disconnect when it lands), so they are let go here.
func _cut(peer: int) -> void:
	if not multiplayer.get_peers().has(peer):
		return
	var scene := multiplayer as SceneMultiplayer
	if scene == null:
		return
	scene.disconnect_peer(peer)
	_on_peer_left(peer)


@rpc("authority", "call_remote", "reliable")
func _kicked(reason: String) -> void:
	_kick_reason = reason
	# Hanging up ourselves lets the server see an ordinary disconnect; when the server cuts
	# the line instead it keeps sending to the half-closed peer and logs errors for a while.
	_hang_up.call_deferred()


func _hang_up() -> void:
	var peer := multiplayer.multiplayer_peer
	if peer == null or peer is OfflineMultiplayerPeer:
		return
	# Detached first, so closing it cannot also fire `server_disconnected` and leave twice.
	multiplayer.multiplayer_peer = null
	peer.close()
	_on_server_gone()


## Client to server, just before the hello: which build this client runs. Its name sorts
## after `_hello`, `_kicked` and `_replay` on purpose: Godot numbers a node's RPCs in name
## order, so a new RPC must sort after this one, or it would shift `_version` and older
## clients could not even be told to update.
@rpc("any_peer", "call_remote", "reliable")
func _version(version: String, protocol: int) -> void:
	var peer := multiplayer.get_remote_sender_id()
	if multiplayer.is_server() and _unnamed.has(peer):
		_builds[peer] = build_mismatch(_own_version().left(MAX_VERSION_LENGTH), PROTOCOL, version.left(MAX_VERSION_LENGTH), protocol)


## Client to server, test hook: this client's NET-REPORT is out, so a --net-report-after
## server may stop. Sorts after `_version`; see there.
@rpc("any_peer", "call_remote", "reliable")
func _wrote_report() -> void:
	if multiplayer.is_server():
		_reported[multiplayer.get_remote_sender_id()] = true


## Why a client on `version`/`protocol` may not join a server on its own, or "" when it may.
static func build_mismatch(server_version: String, server_protocol: int, version: String, protocol: int) -> String:
	if version == server_version and protocol == server_protocol:
		return ""
	if version == server_version:
		return "This server runs %s with a different network protocol (%d, yours is %d). Update both to the same build." % [server_version, server_protocol, protocol]
	return "This server runs %s; you have %s. Update to join." % [server_version, version]


static func _own_version() -> String:
	return str(ProjectSettings.get_setting("application/config/version", ""))


## The version this client says it runs: its own, unless a test claims another
## (`--claim-version=`) to check that the server turns it away.
static func _claimed_version() -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--claim-version="):
			return arg.trim_prefix("--claim-version=")
	return _own_version()


func _drop_silent(delta: float) -> void:
	if _unnamed.is_empty() or not multiplayer.is_server():
		return
	for peer: int in _unnamed.keys():
		_unnamed[peer] = float(_unnamed[peer]) + delta
		if float(_unnamed[peer]) >= HELLO_SECONDS:
			Log.warn(&"net", "peer %d never said who they are; dropping them" % peer)
			_unnamed.erase(peer)
			_cut(peer)


## The command line's user arguments plus any a menu choice added (`extra_args`).
func session_args() -> PackedStringArray:
	var out := OS.get_cmdline_user_args()
	out.append_array(extra_args)
	return out


## True when this instance should have a player of its own (solo or client).
func has_local_player() -> bool:
	return mode != Mode.SERVER


## The peer whose player is controlled from this instance.
func local_peer_id() -> int:
	return multiplayer.get_unique_id()


func _physics_process(delta: float) -> void:
	var prof := Prof.start()
	_physics_tick(delta)
	Prof.stop(&"core/net:physics", prof)


func _physics_tick(delta: float) -> void:
	_note_stall()
	_watch_empty(delta)
	_drop_silent(delta)
	if not _kicking.is_empty():
		for peer in kicks_due(_kicking, delta):
			_cut(peer)
			_kicking.erase(peer)
	# Counted from when the session has someone in it, not from launch: a slow machine can
	# spend seconds loading first, and the smoke tests start their processes seconds apart.
	if _report_after < 0 or not _report_clock_running():
		return
	_frames += 1
	if mode == Mode.SERVER:
		_server_report_tick(delta)
	elif _frames == _report_after:
		print(report())
		# Clients keep running so the server can still count them; they close when it leaves.
		if mode == Mode.SOLO:
			_stop()
		elif is_session_connected():
			_wrote_report.rpc_id(1)


## Tool runs only: a stall near ENet's 5 s timeout drops the connection, and on a slow CI
## runner that shows up as a smoke test whose player vanished; this names it in the log.
func _note_stall() -> void:
	if _report_after < 0:
		return
	var now := Time.get_ticks_msec()
	if _last_tick_ms > 0 and now - _last_tick_ms >= STALL_LOG_MS:
		Log.info(&"net", "stalled %d ms between physics ticks" % (now - _last_tick_ms))
	_last_tick_ms = now


## Server: the connected peers that have not said their report is out.
static func unreported(peers: PackedInt32Array, reported: Dictionary) -> Array[int]:
	var out: Array[int] = []
	for p in peers:
		if not reported.has(p):
			out.append(p)
	return out


## A client builds the server's world only after joining, which stalls its frames for seconds
## on a slow machine; counting from the connection left a bot too little time to walk or
## drive before its report. A server counts from its first player: a client it turns away
## must not start the clock, or it could run out before the real player has even connected.
func _report_clock_running() -> bool:
	if mode == Mode.SERVER:
		return _had_players
	if not _in_play and is_inside_tree():
		var me := multiplayer.get_unique_id()
		_in_play = get_tree().get_nodes_in_group(&"players").any(func(p: Node) -> bool: return int(p.get_meta(&"peer_id", 0)) == me)
	# The spawner can deliver our player seconds before this client has built the server's
	# world; until then there is no spawn point to measure from (the report would use the
	# origin, about 800 m off on a map) and the bots' time goes into the loading (#552, #581).
	if _in_play and not _world_ready and is_inside_tree():
		_world_ready = get_tree().get_first_node_in_group(&"world_map") == null
	return _in_play and _world_ready


## The server's own clock says nothing about how far its clients got, so it reports and stops
## only once each of them has reported: the clients' reports and its own then cover the same
## play, and no client is cut off before its report.
func _server_report_tick(delta: float) -> void:
	if _frames < _report_after or _stopped:
		return
	var waiting := unreported(multiplayer.get_peers(), _reported)
	if not waiting.is_empty():
		_report_wait += delta
		if _report_wait < REPORT_WAIT_SECONDS:
			return
		Log.error(&"net", "no report from peer(s) %s within %d s; reporting without them" % [waiting, int(REPORT_WAIT_SECONDS)])
	print(report())
	_stop()


## A solo server must not linger as an orphan. A game that crashes is timed out by ENet and
## counts as leaving; one that never connected is caught here. (Watching the parent pid does
## not work: on Windows Godot only tracks processes it started itself.)
func _watch_empty(delta: float) -> void:
	if not _waited_too_long(delta):
		return
	if _report_after >= 0:
		Log.error(&"net", "nobody to report on: no peer within %d s; quitting" % int(FIRST_JOIN_SECONDS))
	else:
		Log.info(&"net", "nobody joined within %d s; server quitting" % int(FIRST_JOIN_SECONDS))
	_stop()


## True once FIRST_JOIN_SECONDS have passed without a first peer, for a --quit-when-empty
## server and for tool runs (--net-report-after) of a server or a solo game: their report
## frames only count once there is a peer, so without this they would wait out the tool's
## timeout instead of failing.
func _waited_too_long(delta: float) -> bool:
	var tool_run := _report_after >= 0 and mode != Mode.CLIENT
	if not (_quit_when_empty or tool_run) or _had_peers:
		return false
	_waited_for_first += delta
	return _waited_for_first >= FIRST_JOIN_SECONDS


## One line describing the session, for tools and tests. `moved` is the furthest any player
## stands from the spawn (group `spawn_point`; the origin without one), `shots` the weapon.fired events seen here,
## `driven` the furthest any vehicle is from where it spawned, `ammo` the local player's
## rounds (group `held_weapons`, method `ammo()`) and `magazine` what that gun holds full
## (its `stats.magazine`), `parked` the players hidden because they
## sit in a vehicle and `drivers` the vehicles with someone driving.
func report() -> String:
	var players := get_tree().get_nodes_in_group(&"players")
	# The server owns every player body, so "local" means the player spawned for this peer.
	var me := multiplayer.get_unique_id()
	var local := players.filter(func(p: Node) -> bool: return mode != Mode.SERVER and int(p.get_meta(&"peer_id", 0)) == me)
	var moved := 0.0
	# From the spawn, not the origin: a generated map's camp is far from it (#472).
	var spawn_node := get_tree().get_first_node_in_group(&"spawn_point") as Node3D
	var spawn := spawn_node.global_position if spawn_node != null else Vector3.ZERO
	for p: Node in players:
		var at := (p as Node3D).global_position - spawn
		moved = maxf(moved, Vector2(at.x, at.z).length())
	# Group and meta names, not a module dependency: whoever spawns vehicles tags them.
	var driven := 0.0
	for v: Node in get_tree().get_nodes_in_group(&"vehicles"):
		var start: Vector3 = v.get_meta(&"spawn_position", (v as Node3D).global_position)
		driven = maxf(driven, (v as Node3D).global_position.distance_to(start))
	# The local player's rounds as this instance shows them (-1 without one): a client only
	# knows what the server tells it.
	var ammo := -1
	var magazine := 0
	for w: Node in get_tree().get_nodes_in_group(&"held_weapons"):
		var holder: Variant = w.get(&"holder")
		if mode != Mode.SERVER and holder is Node and int((holder as Node).get_meta(&"peer_id", 0)) == me and w.has_method(&"ammo") and w.get(&"active") != false:
			ammo = int(w.call(&"ammo"))
			var stats: Variant = w.get(&"stats")
			magazine = int((stats as Dictionary).get("magazine", 0)) if stats is Dictionary else 0
	# Players this instance shows as parked in a vehicle, and vehicles it knows a driver for:
	# both must match the server's on a client that joined after someone got in (#433).
	var parked := players.filter(func(p: Node) -> bool: return not (p as Node3D).visible).size()
	var drivers := get_tree().get_nodes_in_group(&"vehicles").filter(func(v: Node) -> bool: return v.get(&"driver") != null).size()
	return "NET-REPORT mode=%s peer=%d peers=%d players=%d local_players=%d moved=%.1f shots=%d driven=%.1f ammo=%d magazine=%d parked=%d drivers=%d" % [Mode.keys()[mode], me, multiplayer.get_peers().size(), players.size(), local.size(), moved, _shots, driven, ammo, magazine, parked, drivers]


var _shots := 0


func _enter_tree() -> void:
	# Test hooks only: shots and the world for the report. Topic names, not module dependencies.
	EventBus.subscribe(&"weapon.fired", _count_shot)
	EventBus.subscribe(&"world.ready", _note_world_ready)


func _exit_tree() -> void:
	EventBus.unsubscribe(&"weapon.fired", _count_shot)
	EventBus.unsubscribe(&"world.ready", _note_world_ready)


func _count_shot(_p: Dictionary) -> void:
	_shots += 1


func _note_world_ready(_p: Dictionary) -> void:
	_world_ready = true


func _parse(args: PackedStringArray) -> void:
	for arg in args:
		if arg == "--server" or arg.begins_with("--server="):
			mode = Mode.SERVER
			if "=" in arg:
				port = int(arg.split("=")[1])
		elif arg.begins_with("--connect="):
			mode = Mode.CLIENT
			var target := arg.trim_prefix("--connect=")
			var parts := target.split(":")
			host = parts[0]
			if parts.size() > 1:
				port = int(parts[1])
		elif arg.begins_with("--bind="):
			_bind_ip = arg.trim_prefix("--bind=")
		elif arg == "--quit-when-empty":
			_quit_when_empty = true
		elif arg.begins_with("--net-report-after="):
			_report_after = int(arg.trim_prefix("--net-report-after="))


func _start_server() -> void:
	var peer := ENetMultiplayerPeer.new()
	if not _bind_ip.is_empty():
		peer.set_bind_ip(_bind_ip)
	var err := peer.create_server(port, MAX_CLIENTS)
	if err != OK:
		Log.error(&"net", "could not start server on port %d (%s)" % [port, error_string(err)])
		# A test run would otherwise wait out its tool's timeout for a report that never comes.
		if _report_after >= 0:
			get_tree().quit(1)
		return
	multiplayer.multiplayer_peer = peer
	var relevance := NetRelevance.new()
	relevance.name = "Relevance"
	add_child(relevance)
	Log.info(&"net", "server listening on port %d" % port)


func _start_client() -> void:
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(host, port)
	if err != OK:
		_fail("Could not connect to %s:%d (%s)." % [host, port, error_string(err)])
		return
	if mode == Mode.CLIENT:
		# ENet's default gives up after about half a minute; a typo should not cost that.
		# Measured: a failed connect takes about twice the max given here.
		peer.get_peer(1).set_timeout(0, JOIN_TIMEOUT_MS / 4, JOIN_TIMEOUT_MS / 2)
	multiplayer.multiplayer_peer = peer
	if get_node_or_null(^"Smoothing") == null:
		var smoothing := NetSmoothing.new()
		smoothing.name = "Smoothing"
		add_child(smoothing)
	Log.info(&"net", "connecting to %s:%d" % [host, port])
