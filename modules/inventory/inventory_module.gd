extends Node
## Each player's gear: equipment slots (rig, backpack) and grids (pockets, plus the grids a
## worn rig and backpack open), whose rules run in Rust (`InventoryGear`). The server holds every inventory and decides every change; each
## owner gets a copy of theirs after a change, which the Tab screen shows and previews drags
## against. Crates and the bodies of the dead are containers with a grid of their own:
## searching one opens the loot screen (yours and theirs side by side), and every move
## between the two is a request the server checks. Other modules use the small API below (`count`, `server_give`, `server_take`)
## and the `inventory.changed` topic; item ids for weapon parts are the parts' ids.
## Saving is someone else's job: `server_items_of` / `server_restore_items` and
## `server_world_state` / `server_restore_world` hand the state out and take it back.

## Ground probes start this far over the untouched ground, or over the point itself.
## Saved loot this far under the ground is inside it (the world changed since the save).
const BURIED_DEPTH := 1.0
const PROBE_ABOVE_GROUND := 3.0
const PROBE_ABOVE_SELF := 1.5
const ITEMS := "res://modules/inventory/data/items.json"
const DROP_DISTANCE := 1.0
## Gear slots whose contents other modules arm the player with.
const WEAPON_SLOTS: Array[String] = ["primary", "secondary"]
## Where the crosshair aims on a crate or a body, above its origin.
const CRATE_AIM := 0.3
## How far from where it died a body's ragdoll may lie: it is matched to a body up to 2 m off
## (Corpse.link_near) and rolls a little more. The server has no ragdolls (each client has
## its own, decision 0008), so reach to a body counts this much further from its spot.
const BODY_DRIFT := 3.5
## People a line-of-sight check looks past before giving up (a crowd round a body).
const LINE_OF_SIGHT_TRIES := 4
const PEOPLE: Array[StringName] = [&"players", &"enemies", &"civilians"]
const PILE_RADIUS := 0.45

## Seconds between supply passes: well under what a magazine lasts, and rare enough that
## looking through every bot's gear does not show in the bench it is there for.
const SUPPLY_SECONDS := 1.0

var _data: Dictionary = {}
## Item id -> {size, kind, grid}, for the gear rules.
var _defs: Dictionary = {}
## Loot tables other modules added, by the table they are rolled beside.
var _extra_loot: Dictionary[String, Array] = {}
## Server: peer id -> InventoryGear.
var _grids: Dictionary = {}
var _next_uid := 1
var _loot_spawner := MultiplayerSpawner.new()
var _loot_count := 0
var _crate_spawner := MultiplayerSpawner.new()
var _body_spawner := MultiplayerSpawner.new()
## Server: container id -> InventoryGear for every crate and body, and id -> its node.
var _containers: Dictionary = {}
var _container_nodes: Dictionary = {}
var _next_container := 1
## Server: crate -> seconds until it refills; body container id -> seconds it has left.
var _crate_refill: Dictionary = {}
var _body_left: Dictionary = {}
## Server: peer -> the container id whose loot screen they have open.
var _viewers: Dictionary = {}
## Server: crates in spawn order; a crate's index here is how a save names it.
var _crates: Array[LootCrate] = []
## Server: player -> {per_second, left} while a medkit works.
var _healing: Dictionary = {}
## Server: per-item data by uid (a gun's build, a stack's count, a magazine's rounds), kept
## as the item moves between gears, the ground and saves (docs/decisions/0023).
var _item_data: Dictionary[int, Dictionary] = {}
## Client: the data of the items in my gear and in the container I have open, by uid, as the
## server last sent it.
var _mine_data: Dictionary = {}
var _theirs_data: Dictionary = {}
## Server: peer -> {from, onto, unload, left} while a magazine loads or unloads by hand
## (`server_combine`), one round every `load_seconds_per_round`.
var _loading: Dictionary[int, Dictionary] = {}
## Server: peer -> true when this run supplies it (#622): a bench or bot run passes
## --supplied, where every player is a bot that must keep firing for the whole run.
var _supplied: Dictionary[int, bool] = {}
var _supply_left := 0.0
## Server: peer -> slot -> uid last reported in a weapon slot (to report changes once).
var _last_slots: Dictionary = {}
## Client: rendered item pictures for the tiles.
var _icons: ItemIcons
## This instance's copy of its own player's inventory (on the server, the same grid).
var _mine: InventoryGear
## This instance's copy of the container its player has open (on the server, the same
## grid), or null, and its title for the screen.
var _theirs: InventoryGear
var _theirs_title := ""


func _ready() -> void:
	# Other modules find the API through this group instead of a path into this module.
	add_to_group(&"inventory_api")
	var parsed: Variant = Data.load_json(ITEMS)
	_data = parsed if parsed is Dictionary else {}
	var items: Dictionary = _data.get("items", {})
	_define(items)
	_mine = _new_grid()
	# Loot on the ground is created by the server and replicated, like the car.
	_loot_spawner.name = "LootSpawner"
	_loot_spawner.spawn_path = NodePath("..")
	_loot_spawner.spawn_function = _make_loot
	add_child(_loot_spawner)
	_crate_spawner.name = "CrateSpawner"
	_crate_spawner.spawn_path = NodePath("..")
	_crate_spawner.spawn_function = _make_crate
	add_child(_crate_spawner)
	_body_spawner.name = "BodySpawner"
	_body_spawner.spawn_path = NodePath("..")
	_body_spawner.spawn_function = _make_body
	add_child(_body_spawner)
	EventBus.subscribe(&"player.spawned", _on_player_spawned)
	EventBus.subscribe(&"player.interact", _on_player_interact)
	EventBus.subscribe(&"world.ready", _on_world_ready)
	EventBus.subscribe(&"player.died", _on_player_died)
	EventBus.subscribe(&"enemy.died", _on_enemy_died)
	EventBus.subscribe(&"inventory.container_state", _on_container_state)
	EventBus.subscribe(&"admin.spawn", _on_admin_spawn)
	Net.peer_left.connect(_on_peer_left)
	Net.peer_joined.connect(_on_peer_joined)
	if DisplayServer.get_name() != "headless":
		InputBindings.register(_data.get("bindings", {}), &"inventory")
		_icons = ItemIcons.new()
		_icons.name = "ItemIcons"
		_icons.model_for = item_model
		_icons.cells_for = func(item: String) -> Vector2i:
			var size: Array = item_info(item).get("size", [1, 1])
			return Vector2i(int(size[0]), int(size[1]))
		add_child(_icons)


func _define(items: Dictionary) -> void:
	for id: String in items:
		var def: Dictionary = items[id]
		_defs[id] = {"size": def.get("size", [1, 1]), "kind": def.get("kind", ""), "grid": def.get("grid", null)}
		if def.get("grid", null) == null:
			(_defs[id] as Dictionary).erase("grid")


## Everywhere, while modules load: a module brings its own items: `items`, `kinds` and
## `categories` as items.json has them, and `loot`, tables rolled on top of the ones of the
## same name (`crates`, `npc_loot`, `reward_loot`). They go when the module goes.
func add_items(brought: Dictionary) -> void:
	var items: Dictionary = (brought.get("items", {}) as Dictionary).duplicate()
	for id: String in items.keys():
		if _defs.has(id):
			Log.error(&"inventory", "item '%s' is brought twice; keeping the first" % id)
			items.erase(id)
	(_data["items"] as Dictionary).merge(items)
	_define(items)
	for section: String in ["kinds", "categories"]:
		(_data.get_or_add(section, {}) as Dictionary).merge(brought.get(section, {}))
	for table: String in brought.get("loot", {}):
		(_extra_loot.get_or_add(table, []) as Array).append(brought["loot"][table])
	_mine = _new_grid()


func _exit_tree() -> void:
	EventBus.unsubscribe(&"player.spawned", _on_player_spawned)
	EventBus.unsubscribe(&"player.interact", _on_player_interact)
	EventBus.unsubscribe(&"world.ready", _on_world_ready)
	EventBus.unsubscribe(&"player.died", _on_player_died)
	EventBus.unsubscribe(&"enemy.died", _on_enemy_died)
	EventBus.unsubscribe(&"inventory.container_state", _on_container_state)
	EventBus.unsubscribe(&"admin.spawn", _on_admin_spawn)
	if Net.peer_left.is_connected(_on_peer_left):
		Net.peer_left.disconnect(_on_peer_left)


## Item definition: `{name, size: [w, h], kind}`, or empty.
func item_info(item: String) -> Dictionary:
	return (_data.get("items", {}) as Dictionary).get(item, {})


## A fresh 3D model of `item` (its own voxel model, or one another module supplies for it,
## e.g. a gun part), or null if it has none.
func item_model(item: String, data: Dictionary = {}) -> Node3D:
	var own := str(item_info(item).get("model", ""))
	var kind := VoxGear.kind_of(own)
	if kind >= 0:
		var mesh := MeshInstance3D.new()
		mesh.mesh = VoxGenerator.to_mesh(VoxGear.new().build({"kind": kind, "seed": 1}))
		return mesh
	var round := VoxAmmo.round_of(own)
	if round.x >= 0:
		var box := MeshInstance3D.new()
		box.mesh = VoxGenerator.to_mesh(VoxAmmo.new().build({"calibre": round.x, "type": round.y, "seed": 1}))
		return box
	var medical := VoxMedical.kind_of(own)
	if medical >= 0:
		return _voxel_model(VoxMedical.new(), {"kind": medical, "seed": 1})
	var limb := VoxLimb.MODELS.find(own.trim_suffix("_soldier"))
	if limb >= 0:
		return _voxel_model(VoxLimb.new(), {"kind": limb, "cloth": int(own.ends_with("_soldier")), "seed": 1})
	var food := VoxFood.kind_of(own)
	if food >= 0:
		var uses := float(item_info(item).get("uses", 1.0))
		var meal := _voxel_model(VoxFood.new(), {"kind": food, "seed": 1, "left": float(data.get("uses", uses)) / uses})
		meal.set_meta(&"icon_front", true)
		return meal
	var ask := {"item": item, "model": null}
	EventBus.publish(&"inventory.item_model", ask)
	return ask["model"] as Node3D


## Client: the item's picture for its tile, or null until it is rendered (or if it has no
## model).
static func _voxel_model(gen: VoxGenerator, values: Dictionary) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	mesh.mesh = VoxGenerator.to_mesh(gen.build(values))
	return mesh


func item_icon(item: String) -> Texture2D:
	return _icons.icon(item) if _icons != null else null


## Client: whether `item`'s picture is still being rendered (so a screen that drew it without
## one should draw again). False for an item that will never have one.
func item_icon_pending(item: String) -> bool:
	return _icons != null and _icons.is_pending(item)


## What shelf an item sits on (guns, ammo, medical, gear): its own `category`, else its kind's
## from `categories`, else gear.
func item_category(item: String) -> String:
	var info := item_info(item)
	if info.has("category"):
		return str(info["category"])
	return str((_data.get("categories", {}) as Dictionary).get(str(info.get("kind", "")), "gear"))


## What an item does, as rows of `{label, value}` to show: healing and grid size from here,
## the rest from the modules that know (a gun's damage from weapons) through
## `inventory.item_stats`, whose handlers append rows to `stats`.
## `data` is the item's own data (how worn it is), for one that has any.
func item_stats(item: String, data: Dictionary = {}) -> Array[Dictionary]:
	var info := item_info(item)
	var rows: Array[Dictionary] = []
	if not calibre_of(item).is_empty():
		rows.append({"label": "Calibre", "value": calibre_of(item)})
	var use: Dictionary = info.get("use", {})
	if use.has("heal"):
		rows.append({"label": "Heals", "value": "%.0f over %.0f s" % [float(use["heal"]), float(use.get("seconds", 0.0))]})
	var grid: Variant = info.get("grid")
	if grid is Array:
		rows.append({"label": "Holds", "value": "%d x %d" % [int(grid[0]), int(grid[1])]})
	var ask := {"item": item, "stats": rows, "data": data}
	EventBus.publish(&"inventory.item_stats", ask)
	return rows


## The calibre `item` fires, feeds or is ("" for none): its own, or a gun's from its
## receiver through `item_stats`.
func calibre_shown(item: String) -> String:
	for row: Dictionary in item_stats(item):
		if str(row["label"]) == "Calibre":
			return str(row["value"])
	return ""


func kind_colour(kind: String) -> Color:
	var c: Array = (_data.get("kinds", {}) as Dictionary).get(kind, [0.4, 0.4, 0.4])
	return Color(float(c[0]), float(c[1]), float(c[2]))


## Whether one `item` would fit somewhere in `peer`'s gear (this player's copy on a client),
## as the server's `server_give` places it.
func room_for(peer: int, item: String) -> bool:
	var gear := grid_of(peer)
	return gear != null and GearScreen.fits_anywhere(gear, item, false)


## The gear of `peer`: the server's own on the server, this player's copy on a client.
func grid_of(peer: int) -> InventoryGear:
	if multiplayer.is_server():
		return _grids.get(peer)
	return _mine if peer == multiplayer.get_unique_id() else null


func count(peer: int, item: String) -> int:
	var gear := grid_of(peer)
	if gear == null:
		return 0
	if stack_size(item) <= 1:
		return gear.count(item)
	# Rounds count by the round, not by the stack.
	var total := 0
	for placed: Dictionary in gear.all_items():
		if str(placed["item"]) == item:
			total += count_of(int(placed["uid"]))
	return total


## `peer`'s carried items (rig, then pockets, then backpack: the gear's fill order; never
## what is worn in a slot) that pass `keep(placed)`, in that order.
func _carried(peer: int, keep: Callable) -> Array:
	var gear := grid_of(peer)
	var out := []
	if gear == null:
		return out
	var order: Array = (_data.get("gear", {}) as Dictionary).get("fill_order", [])
	for grid: Variant in order:
		for placed: Dictionary in gear.all_items():
			if placed.has("grid") and str(placed["grid"]) == str(grid) and keep.call(placed):
				out.append(placed)
	return out


## Server: the carried magazine of any of `parts` with the most rounds (rig first, then
## pockets, then backpack among equals), or -1 when none has any: what a reload takes.
func fullest_magazine(peer: int, parts: Array) -> int:
	var mags := _carried(peer, func(p: Dictionary) -> bool: return parts.has(str(p["item"])))
	var loads := PackedInt64Array()
	for placed: Dictionary in mags:
		loads.append(rounds_of(int(placed["uid"])).size())
	var best := ContentRules.fullest(loads)
	return int(mags[best]["uid"]) if best >= 0 else -1


## Server: takes a carried magazine of part `part` out of `peer`'s gear to fit it to a gun:
## the fullest, so fitting one keeps what is in it. `{ok, rounds}`.
func server_take_magazine(peer: int, part: String) -> Dictionary:
	var mags := _carried(peer, func(p: Dictionary) -> bool: return str(p["item"]) == part)
	if mags.is_empty():
		return {"ok": false, "rounds": []}
	var best := -1
	for placed: Dictionary in mags:
		if best < 0 or rounds_of(int(placed["uid"])).size() > rounds_of(best).size():
			best = int(placed["uid"])
	var rounds := rounds_of(best).duplicate()
	if server_take_uid(peer, best).is_empty():
		return {"ok": false, "rounds": []}
	return {"ok": true, "rounds": rounds}


## Server: how many loose rounds of `calibre` `peer` carries (a revolver loads from these).
func loose_rounds(peer: int, calibre: String) -> int:
	var total := 0
	for placed: Dictionary in _carried(peer, func(p: Dictionary) -> bool: return stack_size(str(p["item"])) > 1 and calibre_of(str(p["item"])) == calibre):
		total += count_of(int(placed["uid"]))
	return total


## Server: takes up to `n` loose rounds of `calibre` from `peer`'s stacks (rig first) and
## returns their ids, one per round.
func server_take_rounds(peer: int, calibre: String, n: int) -> Array:
	var gear := grid_of(peer)
	var taken := []
	for placed: Dictionary in _carried(peer, func(p: Dictionary) -> bool: return stack_size(str(p["item"])) > 1 and calibre_of(str(p["item"])) == calibre):
		var uid := int(placed["uid"])
		while taken.size() < n and count_of(uid) > 0:
			taken.append(str(placed["item"]))
			var left := count_of(uid) - 1
			if left <= 0:
				gear.remove(uid)
				_item_data.erase(uid)
				break
			_set_count(uid, left)
	if not taken.is_empty():
		_send(peer)
	return taken


## Server: replaces an item's own data (a gun's rounds as it fires, a magazine's on a swap)
## without the slot events a build change sends; `notify` sends the owner their gear.
func server_set_item_data(peer: int, uid: int, data: Dictionary, notify := true) -> void:
	_item_data[uid] = data.duplicate(true)
	if notify:
		_send(peer)


## Client: rounds of `calibre` I carry, loose and in magazines (not in the guns): the HUD's
## spare count.
func carried_rounds(calibre: String) -> int:
	if calibre.is_empty() or _mine == null:
		return 0
	var total := 0
	for placed: Dictionary in _mine.all_items():
		var item := str(placed["item"])
		if not placed.has("grid") or calibre_of(item) != calibre:
			continue
		var uid := int(placed["uid"])
		total += count_of(uid) if stack_size(item) > 1 else rounds_of(uid).size()
	return total


## Server: puts one `item` into `peer`'s gear if there is room (an empty slot of its kind
## first, then the rig, pockets and backpack).
func server_give(peer: int, item: String, data: Dictionary = {}) -> bool:
	var gear: InventoryGear = _grids.get(peer)
	if gear == null or item_info(item).is_empty():
		return false
	if stack_size(item) > 1:
		return _give_stack(peer, gear, item, maxi(1, int(data.get("count", 1))), data)
	if not gear.insert(_next_uid, item)["ok"]:
		return false
	if not data.is_empty():
		_item_data[_next_uid] = data.duplicate(true)
	_next_uid += 1
	_send(peer)
	return true


## Server: an item's own data (a gun's `{build}`), or empty.
func item_data(uid: int) -> Dictionary:
	return _item_data.get(uid, {})


## Everywhere: an item's data as this instance knows it: the server's own, or what it sent
## this client for its gear and the open container. Empty for none.
func data_of(uid: int) -> Dictionary:
	if _item_data.has(uid):
		return _item_data[uid]
	return _mine_data.get(uid, _theirs_data.get(uid, {}))


## Everywhere: the most of `item` one stack holds (1 for anything that does not stack).
func stack_size(item: String) -> int:
	return maxi(1, int(item_info(item).get("stack", 1)))


## Everywhere: the calibre an item takes or is (rounds, magazines), or "".
func calibre_of(item: String) -> String:
	return str(item_info(item).get("calibre", ""))


## Everywhere: how many rounds a magazine holds, or 0 for anything that is not one.
func capacity_of(item: String) -> int:
	return int(item_info(item).get("capacity", 0))


## Everywhere: the item's own price (the trader's box price for rounds), 0 for none.
func price_of(item: String) -> int:
	return int(item_info(item).get("price", 0))


## Server: what a freshly found `item` comes with, by where it was found (`source`: "loot"
## for crates and the ground, "npc" for a soldier's pockets): a count for rounds, a part
## filled magazine of its calibre's plain rounds; empty for anything else.
func rolled_data(item: String, source: String) -> Dictionary:
	var contents: Dictionary = _data.get("contents", {})
	var counts: Dictionary = contents.get("rounds", {})
	if stack_size(item) > 1 and counts.has(item):
		var span: Array = counts[item]
		return {"count": mini(randi_range(int(span[0]), int(span[1])), stack_size(item))}
	var capacity := capacity_of(item)
	var fills: Dictionary = contents.get("magazine_fill", {})
	var plain := plain_round(calibre_of(item))
	if capacity <= 0 or plain.is_empty() or not fills.has(source):
		return {}
	var fill: Array = fills[source]
	var n := roundi(capacity * randf_range(float(fill[0]), float(fill[1])))
	if n <= 0:
		return {}
	var rounds := []
	rounds.resize(n)
	rounds.fill(plain)
	return {"rounds": rounds}


## Everywhere: the round a found magazine of `calibre` is filled with (`contents.plain`), or "".
func plain_round(calibre: String) -> String:
	return str(((_data.get("contents", {}) as Dictionary).get("plain", {}) as Dictionary).get(calibre, ""))


## The bench's flag (#622), from the command line or a menu choice: bench and bot runs pass
## it, where every player is a bot that must keep firing for the whole run.
func _session_supplied() -> bool:
	return Net.session_args().has("--supplied")


## Server: one supply pass for a supplied peer (#622): every loose magazine it carries holds
## its capacity of its calibre's plain rounds, so the bot's next reload always finds a full
## one and it fires from start to end. Only what changed, one send.
func _supply(peer: int) -> void:
	var gear: InventoryGear = _grids.get(peer)
	if gear == null:
		return
	var changed := false
	for placed: Dictionary in _carried(peer, func(p: Dictionary) -> bool: return capacity_of(str(p["item"])) > 0):
		var full := _full_rounds(str(placed["item"]))
		if full.is_empty() or (rounds_of(int(placed["uid"])) as Array).size() == full.size():
			continue
		_set_rounds(int(placed["uid"]), PackedStringArray(full))
		changed = true
	if changed:
		_send(peer)


## Its capacity of its calibre's plain rounds, or empty for a calibre with none.
func _full_rounds(item: String) -> Array:
	var plain := plain_round(calibre_of(item))
	if plain.is_empty():
		return []
	var out: Array = []
	out.resize(capacity_of(item))
	out.fill(plain)
	return out


## Server: gives `peer` a roll on `reward_loot` (a mission paid out), with found contents;
## what does not fit lands at their feet rather than vanishing.
func server_give_reward(peer: int) -> void:
	for item: String in _roll_all("reward_loot"):
		var data := rolled_data(item, "loot")
		if server_give(peer, item, data):
			continue
		var player := _player_of(peer)
		if player != null:
			server_spawn_loot(item, _on_ground(player.global_position), data)


## Everywhere: a magazine's rounds, in load order (the last fires first).
func rounds_of(uid: int) -> Array:
	return data_of(uid).get("rounds", [])


## Everywhere: what dragging `from` onto `onto` does: "merge" (two stacks of the same
## rounds), "load" (rounds onto a magazine of their calibre), "unload" (a magazine onto
## rounds of its calibre), or "" for nothing.
func combine_kind(from: String, onto: String) -> String:
	var cal := calibre_of(from)
	if from == onto and stack_size(from) > 1:
		return "merge"
	if cal.is_empty() or cal != calibre_of(onto):
		return ""
	if stack_size(from) > 1 and capacity_of(onto) > 0:
		return "load"
	if capacity_of(from) > 0 and stack_size(onto) > 1:
		return "unload"
	return ""


## Everywhere: how many a stack holds (its `count`, 1 for anything that does not stack).
func count_of(uid: int) -> int:
	return maxi(1, int(data_of(uid).get("count", 1)))


## Client: the tag in a tile's corner: a magazine's load ("12/30"), a stack's count, or
## nothing for a single item.
func tile_tag(placed: Dictionary) -> Array:
	var uid := int(placed.get("uid", -1))
	var capacity := capacity_of(str(placed.get("item", "")))
	if capacity > 0:
		return ["%d/%d" % [rounds_of(uid).size(), capacity], UiPalette.TEXT]
	var held := count_of(uid)
	if held > 1:
		return [str(held), UiPalette.TEXT]
	# Another module's item may have something to say (armour: its class and wear).
	var ask := {"item": str(placed.get("item", "")), "data": data_of(uid), "tag": []}
	EventBus.publish(&"inventory.tile_tag", ask)
	return ask["tag"]


## Asks the server to combine `from` with `onto` in my gear (see `combine_kind`).
func request_combine(from: int, onto: int) -> void:
	if multiplayer.is_server():
		server_combine(multiplayer.get_unique_id(), from, onto)
	else:
		_request_combine.rpc_id(1, from, onto)


@rpc("any_peer", "call_remote", "reliable")
func _request_combine(from: int, onto: int) -> void:
	if multiplayer.is_server():
		server_combine(multiplayer.get_remote_sender_id(), from, onto)


## Stops my magazine loading or unloading (the inventory closed).
func request_stop_loading() -> void:
	if multiplayer.is_server():
		server_stop_loading(multiplayer.get_unique_id())
	else:
		_request_stop_loading.rpc_id(1)


@rpc("any_peer", "call_remote", "reliable")
func _request_stop_loading() -> void:
	if multiplayer.is_server():
		server_stop_loading(multiplayer.get_remote_sender_id())


## Server: drops `from` onto `onto` in `peer`'s gear: merges two stacks at once, or starts
## loading or unloading a magazine round by round. False when they do not combine.
func server_combine(peer: int, from: int, onto: int) -> bool:
	var gear: InventoryGear = _grids.get(peer)
	server_stop_loading(peer)
	if gear == null or from == onto:
		return false
	var from_item := _item_of(gear, from)
	var onto_item := _item_of(gear, onto)
	var kind := combine_kind(from_item, onto_item)
	if from_item.is_empty() or onto_item.is_empty() or kind.is_empty():
		Log.info(&"inventory", "peer %d: %s onto %s refused" % [peer, from_item, onto_item])
		_send(peer)
		return false
	if kind == "merge":
		var after := ContentRules.merge(count_of(from), count_of(onto), stack_size(onto_item))
		_set_count(onto, int(after[1]))
		if int(after[0]) <= 0:
			gear.remove(from)
			_item_data.erase(from)
		else:
			_set_count(from, int(after[0]))
		_send(peer)
		return true
	_loading[peer] = {"from": from, "onto": onto, "unload": kind == "unload", "left": _load_seconds(peer)}
	return true


## Server: stops `peer`'s loading or unloading, if any.
func server_stop_loading(peer: int) -> void:
	_loading.erase(peer)


## Server: one step of `peer`'s loading or unloading; false when it is done or can go on no
## longer (an item gone, the magazine full or empty, the stack used up or full).
func _load_step(peer: int, job: Dictionary) -> bool:
	var gear: InventoryGear = _grids.get(peer)
	if gear == null:
		return false
	var from := int(job["from"])
	var onto := int(job["onto"])
	var from_item := _item_of(gear, from)
	var onto_item := _item_of(gear, onto)
	if from_item.is_empty() or onto_item.is_empty():
		return false
	if not bool(job["unload"]):
		var rounds := PackedStringArray(rounds_of(onto))
		var loaded := ContentRules.load_one(rounds, capacity_of(onto_item), from_item)
		if loaded.size() == rounds.size():
			return false
		_set_rounds(onto, loaded)
		var left := count_of(from) - 1
		if left <= 0:
			gear.remove(from)
			_item_data.erase(from)
		else:
			_set_count(from, left)
		_send(peer)
		return left > 0
	var mag := PackedStringArray(rounds_of(from))
	var top := ContentRules.top_round(mag)
	# Only onto a stack of that very round, with room.
	if top.is_empty() or top != onto_item or count_of(onto) >= stack_size(onto_item):
		return false
	mag.resize(mag.size() - 1)
	_set_rounds(from, mag)
	_set_count(onto, count_of(onto) + 1)
	_send(peer)
	return mag.size() > 0


## Seconds per round loaded or unloaded; never so short that a tweak empties a stack at once.
func _load_seconds(peer: int) -> float:
	var player := _player_of(peer) as PlayerController
	return (player.limits.handling if player != null else 1.0) * maxf(0.05, float((_data.get("ammo", {}) as Dictionary).get("load_seconds_per_round", 0.25)))


func _set_count(uid: int, held: int) -> void:
	var data: Dictionary = _item_data.get(uid, {}).duplicate(true)
	data["count"] = held
	_item_data[uid] = data


func _set_rounds(uid: int, rounds: PackedStringArray) -> void:
	var data: Dictionary = _item_data.get(uid, {}).duplicate(true)
	data["rounds"] = Array(rounds)
	_item_data[uid] = data


## Server: the item id of `uid` in `peer`'s gear, or "".
func item_of(peer: int, uid: int) -> String:
	var gear := grid_of(peer)
	return _item_of(gear, uid) if gear != null else ""


static func _item_of(gear: InventoryGear, uid: int) -> String:
	for placed: Dictionary in gear.all_items():
		if int(placed["uid"]) == uid:
			return str(placed["item"])
	return ""


## Server: gives `amount` of stackable `item`, all or nothing: what the stacks already
## carried have room for tops them up, the rest goes in as new stacks of at most a stack's
## size each. The new stacks are placed first, so when one does not fit nothing has changed
## and the caller (a pickup) keeps the whole stack where it was.
func _give_stack(peer: int, gear: InventoryGear, item: String, amount: int, data: Dictionary) -> bool:
	var size := stack_size(item)
	var room := 0
	for placed: Dictionary in gear.all_items():
		if str(placed["item"]) == item:
			room += maxi(0, size - count_of(int(placed["uid"])))
	var rest := maxi(0, amount - room)
	var placed_uids: Array[int] = []
	while rest > 0:
		if not gear.insert(_next_uid, item)["ok"]:
			for uid in placed_uids:
				gear.remove(uid)
				_item_data.erase(uid)
			return false
		var own := data.duplicate(true)
		own["count"] = mini(rest, size)
		_item_data[_next_uid] = own
		placed_uids.append(_next_uid)
		rest -= size
		_next_uid += 1
	_top_up(gear, item, mini(amount, room))
	_send(peer)
	return true


## Server: adds `amount` of stackable `item` to the stacks of it already in `gear`, in grid
## order; returns how many did not fit.
func _top_up(gear: InventoryGear, item: String, amount: int) -> int:
	var left := amount
	for placed: Dictionary in gear.all_items():
		if left <= 0:
			break
		if str(placed["item"]) != item:
			continue
		var uid := int(placed["uid"])
		var after := ContentRules.merge(left, count_of(uid), stack_size(item))
		if int(after[1]) != count_of(uid):
			_set_count(uid, int(after[1]))
		left = int(after[0])
	return left


## Server: what `peer` has in a slot: `{uid, item, data}`, or empty.
func slot_item(peer: int, slot: String) -> Dictionary:
	var gear: InventoryGear = _grids.get(peer)
	if gear == null:
		return {}
	for s: Dictionary in gear.slots():
		var worn: Dictionary = s["item"]
		if str(s["name"]) == slot and not worn.is_empty():
			return {"uid": int(worn["uid"]), "item": str(worn["item"]), "data": item_data(int(worn["uid"]))}
	return {}


## Server: puts `item` on `peer` in an empty `slot`, with its own `data`. False when it does
## not go there.
func server_wear(peer: int, slot: String, item: String, data: Dictionary = {}) -> bool:
	var gear: InventoryGear = _grids.get(peer)
	if gear == null or not gear.place(_next_uid, item, {"slot": slot}).is_empty():
		return false
	if not data.is_empty():
		_item_data[_next_uid] = data.duplicate(true)
	_next_uid += 1
	_send(peer)
	return true


## Server: what `peer` has in `slot` is gone. False when it was empty.
func server_clear_slot(peer: int, slot: String) -> bool:
	var worn := slot_item(peer, slot)
	if worn.is_empty():
		return false
	(_grids[peer] as InventoryGear).remove(int(worn["uid"]))
	_item_data.erase(int(worn["uid"]))
	_send(peer)
	return true


## Server: replaces the data of what `peer` has in `slot` (a gun's new build). False when
## the slot is empty.
func server_set_slot_data(peer: int, slot: String, data: Dictionary) -> bool:
	var worn := slot_item(peer, slot)
	if worn.is_empty():
		return false
	_item_data[int(worn["uid"])] = data.duplicate(true)
	_last_slots.get(peer, {}).erase(slot)
	_check_slots(peer)
	return true


## Server: tells other modules (`inventory.slot_changed`) when what `peer` has in a
## slot changed: `{peer, slot, item, uid, data}`, item "" when it went empty.
func _check_slots(peer: int) -> void:
	if not multiplayer.is_server():
		return
	var last: Dictionary = _last_slots.get(peer, {})
	_last_slots[peer] = last
	var gear: InventoryGear = _grids.get(peer)
	if gear == null:
		return
	for entry: Dictionary in gear.slots():
		var slot := str(entry["name"])
		var worn: Dictionary = entry["item"]
		var uid := int(worn.get("uid", -1))
		if last.has(slot) and int(last[slot]) == uid:
			continue
		last[slot] = uid
		EventBus.publish(&"inventory.slot_changed", {"peer": peer, "slot": slot, "item": str(worn.get("item", "")), "uid": uid, "data": item_data(uid)})


## Server: takes one `item` out of `peer`'s gear if they have one.
func server_take(peer: int, item: String) -> bool:
	var gear: InventoryGear = _grids.get(peer)
	if gear == null:
		return false
	if stack_size(item) > 1:
		for placed: Dictionary in _carried(peer, func(p: Dictionary) -> bool: return str(p["item"]) == item):
			var uid := int(placed["uid"])
			if count_of(uid) <= 1:
				gear.remove(uid)
				_item_data.erase(uid)
			else:
				_set_count(uid, count_of(uid) - 1)
			_send(peer)
			return true
		return false
	# One with no data of its own first (an empty magazine rather than a loaded one), so a
	# part fitted to a gun does not take rounds with it while another would do.
	var candidates := gear.all_items().filter(func(p: Dictionary) -> bool: return p["item"] == item)
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return not _item_data.has(int(a["uid"])) and _item_data.has(int(b["uid"])))
	for placed: Dictionary in candidates:
		if gear.remove(int(placed["uid"])).is_empty():
			_item_data.erase(int(placed["uid"]))
			_send(peer)
			return true
	return false


## Server: takes the item `uid` out of `peer`'s gear for good (sold, handed in) and returns
## its item id, or "" if there is no such item or it cannot go (a worn pack with things in
## it).
func server_take_uid(peer: int, uid: int) -> String:
	var gear: InventoryGear = _grids.get(peer)
	if gear == null:
		return ""
	var item := ""
	for placed: Dictionary in gear.all_items():
		if int(placed["uid"]) == uid:
			item = str(placed["item"])
	if item.is_empty() or not gear.remove(uid).is_empty():
		return ""
	_item_data.erase(uid)
	_send(peer)
	return item


## Client: asks to move an item within this player's gear to `place` (`{slot: name}` or
## `{grid: name, x, y, rotated}`).
func request_move(uid: int, place: Dictionary) -> void:
	if multiplayer.is_server():
		server_move(multiplayer.get_unique_id(), uid, place)
	else:
		_request_move.rpc_id(1, uid, place)


@rpc("any_peer", "call_remote", "reliable")
func _request_move(uid: int, place: Dictionary) -> void:
	if multiplayer.is_server():
		server_move(multiplayer.get_remote_sender_id(), uid, place)


## Server: moves an item if the gear rules allow it. The owner gets the result either way,
## so a refused drag snaps back.
func server_move(peer: int, uid: int, place: Dictionary) -> bool:
	server_stop_loading(peer)
	var gear: InventoryGear = _grids.get(peer)
	if gear == null:
		return false
	var why := gear.move_item(uid, place)
	if not why.is_empty():
		Log.info(&"inventory", "peer %d: move refused: %s" % [peer, why])
	_send(peer)
	return why.is_empty()


func _on_player_spawned(p: Dictionary) -> void:
	var player: Node = p["player"]
	var peer := int(player.get_meta(&"peer_id", 1))
	if multiplayer.is_server() and not _grids.has(peer):
		var grid := _new_grid() if peer != multiplayer.get_unique_id() else _mine
		_grids[peer] = grid
		# Players start with a rig, a pack and a kit; enemies wear their gear and carry a few
		# random things worth killing them for.
		var npc: bool = p.get("npc", false)
		if npc:
			player.tree_exiting.connect(_on_npc_gone.bind(peer), CONNECT_ONE_SHOT)
		_supplied[peer] = not npc and _session_supplied()
		# A soldier's faction may say what it wears (#343).
		_wear(grid, p.get("gear", _data.get("npc_gear", {})) if npc else _data.get("starting_gear", {}))
		# A soldier's gun carries its loadout (#564): the mix its spawn rolled, on the item so
		# a picked-up gun holds it. Set before `_check_slots` arms the gun with it.
		if npc and p.has("rounds"):
			var gun := slot_item(peer, "primary")
			if not gun.is_empty():
				var data: Dictionary = (gun.get("data", {}) as Dictionary).duplicate(true)
				data["rounds"] = p["rounds"]
				_item_data[int(gun["uid"])] = data
		if npc:
			_fill(grid, _roll_loot(), [], "npc")
		else:
			# Guns start empty (#563); the kit's spare magazines start full, so R loads one.
			_fill(grid, Array(_data.get("starting_kit", [])), [], "start")
		if not npc:
			_send(peer)
		else:
			_check_slots(peer)
	if DisplayServer.get_name() != "headless" and p.get("local", false):
		var prompt := LootPrompt.new()
		prompt.name = "LootPrompt"
		prompt.inventory = self
		prompt.player = player as Node3D
		prompt.peer = peer
		add_child(prompt)
		var screen := InventoryScreen.new()
		screen.name = "InventoryScreen"
		screen.inventory = self
		screen.peer = peer
		add_child(screen)
		var loot_screen := LootScreen.new()
		loot_screen.name = "LootScreen"
		loot_screen.inventory = self
		loot_screen.peer = peer
		add_child(loot_screen)


## Server: puts `item` on the ground at `at`; everyone sees it.
func server_spawn_loot(item: String, at: Vector3, data: Dictionary = {}) -> LootItem:
	if item_info(item).is_empty():
		return null
	_loot_count += 1
	return _loot_spawner.spawn({"index": _loot_count, "item": item, "position": at, "data": data})


## Runs on the server and, through the spawner, on every client.
## Server: the same, on the ground under `at`.
func server_drop_loot(item: String, at: Vector3, data: Dictionary = {}) -> LootItem:
	return server_spawn_loot(item, _on_ground(at), data)


## Server: takes away loot on the ground that has spoiled by `now` (`spoils_at` in its data).
func server_clear_spoiled(now: float) -> void:
	for child in get_children():
		if child is LootItem and float((child.get_meta(&"data", {}) as Dictionary).get("spoils_at", INF)) <= now:
			child.queue_free()


## Whether `model` (an item's `model`) is one this module makes itself.
static func has_own_model(model: String) -> bool:
	return VoxGear.kind_of(model) >= 0 or VoxAmmo.round_of(model).x >= 0 or VoxMedical.kind_of(model) >= 0 or VoxFood.kind_of(model) >= 0 or VoxLimb.MODELS.has(model.trim_suffix("_soldier"))


func _make_loot(data: Variant) -> Node:
	var info: Dictionary = data
	var item := str(info["item"])
	var def := item_info(item)
	var loot := LootItem.new()
	loot.name = "Loot%d" % int(info["index"])
	loot.item = item
	loot.short_name = str(def.get("short", def.get("name", item)))
	loot.colour = kind_colour(str(def.get("kind", "")))
	var size: Array = def.get("size", [1, 1])
	loot.cells = Vector2i(int(size[0]), int(size[1]))
	loot.position = info["position"]
	loot.set_meta(&"data", info.get("data", {}))
	loot.rotation.y = float(int(info["index"]) * 37 % 360) * PI / 180.0
	# Gear with its own model lies on the ground as that model.
	var own_model := str(def.get("model", ""))
	if DisplayServer.get_name() != "headless" and has_own_model(own_model):
		var model := item_model(item, info.get("data", {}))
		if model != null:
			loot.set_visual(model)
	# Other modules (weapons) may dress it with the real model.
	EventBus.publish(&"inventory.loot_spawned", {"loot": loot, "item": item})
	return loot


## How far from a body or crate you may be while its loot screen stays open.
static func _loot_reach() -> float:
	return PickupRules.number("range") + PickupRules.number("loot_reach_extra")


## The loot `player` would pick up now: the nearest within reach, roughly in front.
func loot_in_reach(player: Node3D) -> LootItem:
	var head := player.get_node_or_null("Head/Camera") as Node3D
	var eye := head.global_position if head != null else player.global_position + Vector3.UP * 1.6
	var forward := -head.global_transform.basis.z if head != null else -player.global_transform.basis.z
	var best: LootItem = null
	var best_facing := PickupRules.number("facing")
	var pickup_range := PickupRules.number("range")
	for node: Node in get_tree().get_nodes_in_group(&"loot"):
		var loot := node as LootItem
		if loot == null or loot.is_queued_for_deletion():
			continue
		var to := loot.global_position - eye
		var facing := forward.dot(to.normalized())
		# What the crosshair is closest to wins, not what is nearest.
		if to.length() < pickup_range and facing > best_facing:
			best = loot
			best_facing = facing
	if best == null:
		return null
	# A crate or body the crosshair is more squarely on takes the press instead.
	var crate := _container_facing(eye, forward)
	if crate.size() > 0 and float(crate[1]) > best_facing:
		return null
	return best


## The crate or body `player` would search now, or null.
func container_in_reach(player: Node3D) -> Node3D:
	var head := player.get_node_or_null("Head/Camera") as Node3D
	var eye := head.global_position if head != null else player.global_position + Vector3.UP * 1.6
	var forward := -head.global_transform.basis.z if head != null else -player.global_transform.basis.z
	var found := _container_facing(eye, forward)
	return found[0] if found.size() > 0 else null


## [node, facing] for the crate or body the crosshair is most squarely on within reach, or [].
func _container_facing(eye: Vector3, forward: Vector3) -> Array:
	var best: Node3D = null
	# Crates and bodies are big; a looser aim still counts.
	var best_facing := PickupRules.number("facing") - 0.1
	for group: StringName in [&"crates", &"loot_bodies"]:
		for node: Node in get_tree().get_nodes_in_group(group):
			var target := node as Node3D
			if target == null or target.is_queued_for_deletion():
				continue
			var to := _aim_point(target) - eye
			var facing := forward.dot(to.normalized())
			if to.length() < PickupRules.number("range") + 0.4 and facing > best_facing:
				best = target
				best_facing = facing
	return [best, best_facing] if best != null else []


## Where to aim at `target`: a crate's middle; a body where this machine shows it (its
## ragdoll, else the spot where it died).
func _aim_point(target: Node3D) -> Vector3:
	var body := target as LootBody
	return body.search_point() if body != null else target.global_position + Vector3.UP * CRATE_AIM


## Server: E near loot picks it up if it fits, or opens the loot screen on a crate or body.
## Claims the press so the car does not also take it.
func _on_player_interact(payload: Dictionary) -> void:
	if not multiplayer.is_server() or payload.get("handled", false):
		return
	var player: Node3D = payload["player"]
	var peer := int(player.get_meta(&"peer_id", 1))
	# What the player's own screen showed (a body where its ragdoll lies there, #407) decides
	# when they named something: used if it checks out, else nothing (no second guess through
	# the server's own view). Without a name (bots, local tests), what the server sees.
	if payload.get("named", false):
		var target := payload.get("target") as Node3D
		var refused := _refusal(player, target)
		if not refused.is_empty():
			Log.info(&"inventory", "peer %d: interact with %s refused: %s" % [peer, str(target.get_path()) if target != null else "nothing", refused])
			return
		payload["handled"] = true
		if target is LootItem:
			var picked := target as LootItem
			if server_give(peer, picked.item, picked.get_meta(&"data", {})):
				picked.queue_free()
			else:
				Log.info(&"inventory", "peer %d: no room for %s" % [peer, picked.item])
		else:
			server_open(peer, target)
		return
	var loot := loot_in_reach(player)
	if loot == null:
		var container := container_in_reach(player)
		if container != null and _clear_view(player, container):
			payload["handled"] = true
			server_open(peer, container)
		return
	payload["handled"] = true
	if server_give(peer, loot.item, loot.get_meta(&"data", {})):
		loot.queue_free()
	else:
		Log.info(&"inventory", "peer %d: no room for %s" % [peer, loot.item])


## Server: why `player` may not pick up or open `target` they named, or "" when they may:
## loot, a crate or a body that is still there, within reach of where it is (a body's
## ragdoll may lie BODY_DRIFT off its spot), in front of them and not behind something solid.
func _refusal(player: Node3D, target: Node3D) -> String:
	if target == null or not is_instance_valid(target) or target.is_queued_for_deletion():
		return "gone"
	var reach := PickupRules.number("range")
	if target is LootBody:
		reach = _loot_reach() + BODY_DRIFT
	elif target.is_in_group(&"crates"):
		reach = _loot_reach()
	elif not target is LootItem:
		return "not loot, a crate or a body"
	if player.global_position.distance_to(target.global_position) > reach:
		return "out of reach"
	var head := player.get_node_or_null("Head/Camera") as Node3D
	var eye := head.global_position if head != null else player.global_position + Vector3.UP * 1.6
	var forward := -head.global_transform.basis.z if head != null else -player.global_transform.basis.z
	# Its ragdoll may lie off its spot, but never behind them.
	if forward.dot(target.global_position - eye) < 0.0 and eye.distance_to(target.global_position) > BODY_DRIFT:
		return "behind them"
	if not _clear_view(player, target):
		return "out of sight"
	return ""


## Server: nothing solid between `player`'s eyes and `target` (people don't count: the dead
## body's own, whoever stands in between).
func _clear_view(player: Node3D, target: Node3D) -> bool:
	var head := player.get_node_or_null("Head/Camera") as Node3D
	var eye := head.global_position if head != null else player.global_position + Vector3.UP * 1.6
	var query := PhysicsRayQueryParameters3D.create(eye, _aim_point(target), PhysicsLayers.SOLID)
	var skip: Array[RID] = []
	if player is CollisionObject3D:
		skip.append((player as CollisionObject3D).get_rid())
	for i in LINE_OF_SIGHT_TRIES:
		query.exclude = skip
		var hit := player.get_world_3d().direct_space_state.intersect_ray(query)
		var collider := hit.get("collider") as CollisionObject3D
		if hit.is_empty() or collider == target:
			return true
		if collider == null or not PEOPLE.any(func(g: StringName) -> bool: return collider.is_in_group(g)):
			return false
		skip.append(collider.get_rid())
	return false


## Client: drops an item from this player's inventory (or from the open body or crate) in
## front of them.
func request_drop(uid: int, from_theirs: bool = false) -> void:
	if multiplayer.is_server():
		server_drop(multiplayer.get_unique_id(), uid, from_theirs)
	else:
		_request_drop.rpc_id(1, uid, from_theirs)


@rpc("any_peer", "call_remote", "reliable")
func _request_drop(uid: int, from_theirs: bool) -> void:
	if multiplayer.is_server():
		server_drop(multiplayer.get_remote_sender_id(), uid, from_theirs)


## Server: takes the item out of `peer`'s inventory (or what they have open) and lays it on
## the ground in front of their player.
func server_drop(peer: int, uid: int, from_theirs: bool = false) -> bool:
	server_stop_loading(peer)
	var grid: InventoryGear = _session(peer) if from_theirs else _grids.get(peer)
	var player := _player_of(peer)
	if grid == null or player == null:
		if from_theirs:
			_after_move(peer, uid, "nothing open in reach", true)
		return false
	var item := ""
	for placed: Dictionary in grid.all_items():
		if int(placed["uid"]) == uid:
			item = str(placed["item"])
	var why := "no item %d there" % uid if item.is_empty() else grid.remove(uid)
	if not why.is_empty():
		if from_theirs:
			_after_move(peer, uid, why, true)
		else:
			Log.info(&"inventory", "peer %d: drop refused: %s" % [peer, why])
			_send(peer)
		return false
	var front := player.global_position - player.global_transform.basis.z * DROP_DISTANCE
	server_spawn_loot(item, _on_ground(front), item_data(uid))
	_item_data.erase(uid)
	if from_theirs:
		_after_move(peer, uid, "", true)
	else:
		_send(peer)
	return true


## Server: the loot piles near the spawn, once the ground there exists, and the crates
## spread over the map (the same places every session, from the seed).
func _on_world_ready(payload: Dictionary) -> void:
	if not multiplayer.is_server():
		return
	var spawn: Vector3 = payload.get("spawn", Vector3.ZERO)
	# Crates spread along the highway out of the camp's gate, on its open side, starting past
	# the camp's fence.
	var front: Vector3 = payload.get("front", spawn)
	var forward: Vector3 = payload.get("forward", Vector3.ZERO)
	var crates: Dictionary = _data.get("crates", {})
	var place := RandomNumberGenerator.new()
	place.seed = int(crates.get("seed", 1))
	var ring: Array = crates.get("distance", [10.0, 100.0])
	for i in int(crates.get("count", 0)):
		var a := place.randf() * TAU
		if forward != Vector3.ZERO:
			a = atan2(forward.z, forward.x) + (a / TAU - 0.5) * PI
		var d := place.randf_range(float(ring[0]), float(ring[1]))
		server_spawn_crate(_on_ground(front + Vector3(cos(a), 0.0, sin(a)) * d))
	for pile: Dictionary in _data.get("loot", []):
		var offset: Array = pile.get("at", [0, 0])
		var centre := spawn + Vector3(float(offset[0]), 0.0, float(offset[1]))
		var items: Array = pile.get("items", [])
		for i in items.size():
			var a := TAU * i / maxf(1.0, items.size())
			server_spawn_loot(str(items[i]), _on_ground(centre + Vector3(cos(a), 0.0, sin(a)) * PILE_RADIUS), rolled_data(str(items[i]), "loot"))


## Server: a dead soldier's gear stays on its body; so does a player's.
func _on_enemy_died(p: Dictionary) -> void:
	_on_player_died({"player": p.get("enemy"), "position": p.get("position")})
	# The soldier itself goes away soon; its gear is on the body now.
	var enemy := p.get("enemy") as Node
	if enemy != null:
		_grids.erase(int(enemy.get_meta(&"peer_id", 0)))


## Server: `peer`, a soldier, puts on `pack` if it wears none and stows in it what `rolls` rolls
## of a loot table give; what doesn't fit is left behind. All of it goes in the pack: armour or
## a pistol he found is loot, not something he puts on.
func server_load_up(peer: int, pack: String, table: String, rolls: int) -> void:
	var grid: InventoryGear = _grids.get(peer)
	if grid == null:
		return
	_wear(grid, {"backpack": pack})
	for i in rolls:
		for item: String in _roll_all(table):
			if _stow(grid, "backpack", item):
				var data := rolled_data(item, "loot")
				if not data.is_empty():
					_item_data[_next_uid] = data.duplicate(true)
				_next_uid += 1
	_check_slots(peer)


## Puts `item` in the first free spot of one container of `gear`; false when it has none.
func _stow(gear: InventoryGear, container: String, item: String) -> bool:
	var size := gear.grid_size(container)
	for rotated: bool in [false, true]:
		for y in size.y:
			for x in size.x:
				if gear.place(_next_uid, item, {"grid": container, "x": x, "y": y, "rotated": rotated}).is_empty():
					return true
	return false


## Server: a soldier or civilian left the world, dead or taken out of it far from everyone.
func _on_npc_gone(peer: int) -> void:
	_forget(_grids.get(peer))
	_grids.erase(peer)
	_last_slots.erase(peer)
	_supplied.erase(peer)


## Item ids for an enemy's pockets: a few rolls on the weighted loot table.
func _roll_loot() -> Array:
	return _roll_all("npc_loot")


## Server: everything the dead carried stays on their body where they fell, for anyone to
## search; a player comes back with an empty backpack.
func _on_player_died(p: Dictionary) -> void:
	if not multiplayer.is_server():
		return
	var player := p.get("player") as Node3D
	if player == null:
		return
	var peer := int(player.get_meta(&"peer_id", 1))
	var grid: InventoryGear = _grids.get(peer)
	if grid == null:
		return
	server_close(peer)
	var fresh := _new_grid()
	# A supplied bot that dies fights on, or the rest of the run would measure less shooting.
	if _supplied.get(peer, false):
		_wear(fresh, _data.get("starting_gear", {}))
		_fill(fresh, Array(_data.get("starting_kit", [])), [], "start")
	else:
		_wear(fresh, _data.get("respawn_gear", {}))
	if grid == _mine:
		_mine = fresh
	_grids[peer] = fresh
	var at: Vector3 = p.get("position", player.global_position)
	server_spawn_body(_on_ground(at), player.global_rotation.y, grid)
	_send(peer)


## Server: moves everything that fits out of `crate` into `peer`'s backpack, as "Take
## all" does. An emptied crate refills later.
func server_search(peer: int, crate: Node3D) -> int:
	var id := int(crate.get_meta(&"container", -1))
	var taken := _take_all(peer, id)
	_container_changed(id)
	return taken


## Item ids in a crate (or body), for tests and saving.
func crate_contents(crate: Node3D) -> Array:
	var grid := _grid_of_container(crate)
	var out := []
	if grid != null:
		for placed: Dictionary in grid.all_items():
			out.append(str(placed["item"]))
	return out


## Server: each crate item's own data as JSON (empty for none), in `crate_contents` order.
func _crate_data(crate: Node3D) -> Array:
	var grid := _grid_of_container(crate)
	var out := []
	if grid != null:
		for placed: Dictionary in grid.all_items():
			out.append(_json_or_empty(item_data(int(placed["uid"]))))
	return out


static func _json_or_empty(data: Variant) -> String:
	return JSON.stringify(data) if data is Dictionary and not (data as Dictionary).is_empty() else ""


static func _parsed_or_empty(text: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(text) if not text.is_empty() else null
	return parsed if parsed is Dictionary else {}


## Server: puts a crate at `at` with a roll on the loot table `table`, which refills it too;
## `look` is LootCrate's.
## A table nobody brought (its module is off) gives what any crate holds.
func server_spawn_crate(at: Vector3, table := &"crates", look := {}) -> LootCrate:
	_loot_count += 1
	var crate: LootCrate = _crate_spawner.spawn({"index": _loot_count, "position": at, "look": look})
	crate.set_meta(&"loot_table", String(table) if _data.has(table) or _extra_loot.has(table) else "crates")
	var id := _new_container(crate, _crate_grid())
	_fill(_containers[id], _roll_all(str(crate.get_meta(&"loot_table"))), [], "loot")
	_crates.append(crate)
	return crate


## Server: a crate at `at` (the caller puts it on a floor) holding exactly `items` (rounds and
## magazines in it come with found contents) that never refills and is not saved with the
## world (a mission's objective, a building's loot). `server_remove_container` takes it away again.
func server_spawn_mission_crate(at: Vector3, items: Array) -> LootCrate:
	_loot_count += 1
	# Exactly where asked: a probe down from above would land it on a building's roof.
	var crate: LootCrate = _crate_spawner.spawn({"index": _loot_count, "position": at})
	crate.set_meta(&"no_refill", true)
	var id := _new_container(crate, _crate_grid())
	_fill(_containers[id], items, [], "loot")
	return crate


## A roll of crate loot (item ids) from the crate table, for crates other modules place.
func roll_crate_loot() -> Array:
	return _roll_all("crates")


## Server: removes a crate or body and whatever is still in it.
func server_remove_container(node: Node) -> void:
	if node != null and node.has_meta(&"container"):
		_remove_container(int(node.get_meta(&"container")))


func _make_crate(data: Variant) -> Node:
	var info: Dictionary = data
	var crate := LootCrate.new()
	crate.name = "Crate%d" % int(info["index"])
	crate.position = info["position"]
	crate.look = info.get("look", {})
	crate.rotation.y = float(int(info["index"]) * 53 % 360) * PI / 180.0
	return crate


## Server: lays a body on the ground holding `grid`; it goes away after a while, sooner once
## it is empty.
func server_spawn_body(at: Vector3, yaw: float, grid: InventoryGear) -> LootBody:
	_loot_count += 1
	var body: LootBody = _body_spawner.spawn({"index": _loot_count, "position": at, "yaw": yaw})
	var id := _new_container(body, grid)
	_body_left[id] = float(_bodies_data().get("seconds", 300.0))
	_container_changed(id)
	return body


func _make_body(data: Variant) -> Node:
	var info: Dictionary = data
	var body := LootBody.new()
	body.name = "Body%d" % int(info["index"])
	body.position = info["position"]
	body.rotation.y = float(info.get("yaw", 0.0))
	var c: Array = _bodies_data().get("colour", [0.3, 0.33, 0.26])
	body.colour = Color(float(c[0]), float(c[1]), float(c[2]))
	return body


func _on_container_state(p: Dictionary) -> void:
	var node := p.get("node") as Node
	if node != null and node.has_method(&"set_empty"):
		node.call(&"set_empty", bool(p.get("empty", false)))


## The grid of a crate or body, or null (on the server; clients only see an open one).
func _grid_of_container(node: Node) -> InventoryGear:
	if node == null:
		return null
	return _containers.get(int(node.get_meta(&"container", -1)))


func _new_container(node: Node, grid: InventoryGear) -> int:
	var id := _next_container
	_next_container += 1
	node.set_meta(&"container", id)
	_containers[id] = grid
	_container_nodes[id] = node
	return id


## Puts `items` into `grid` where they fit, each with its data from `datas` (same order).
## An item past the end of `datas` is freshly found: it gets `rolled_data` for `source`
## ("" for none: starting gear starts empty).
func _fill(grid: InventoryGear, items: Array, datas: Array = [], source := "") -> void:
	for n in items.size():
		if grid.insert(_next_uid, str(items[n]))["ok"]:
			var data: Dictionary = datas[n] if n < datas.size() else (rolled_data(str(items[n]), source) if not source.is_empty() else {})
			if not data.is_empty():
				_item_data[_next_uid] = data.duplicate(true)
			_next_uid += 1


## Puts gear on: `{slot: item id}`.
func _wear(gear: InventoryGear, worn: Dictionary) -> void:
	for slot: String in worn:
		if gear.place(_next_uid, str(worn[slot]), {"slot": slot}).is_empty():
			_next_uid += 1


## Server: after any change to a container: tells everyone whether it is empty now, starts or
## stops a crate's refill, hurries an emptied body along, and sends the new contents to
## everyone looking into it.
func _container_changed(id: int) -> void:
	var grid: InventoryGear = _containers.get(id)
	var node: Node = _container_nodes.get(id)
	if grid == null or not is_instance_valid(node):
		return
	var empty := grid.is_empty()
	if empty != bool(node.get_meta(&"empty", false)):
		Net.server_broadcast(&"inventory.container_state", {"node": node, "empty": empty})
	if node is LootCrate and not node.get_meta(&"no_refill", false):
		if not empty:
			_crate_refill.erase(node)
		elif not _crate_refill.has(node):
			_crate_refill[node] = float(_crates_data().get("refill_seconds", 120.0))
	elif empty and _body_left.has(id):
		_body_left[id] = minf(float(_body_left[id]), float(_bodies_data().get("empty_seconds", 30.0)))
	for peer: int in _viewers.keys():
		if int(_viewers[peer]) == id:
			_send_container(peer, false)


func _remove_container(id: int) -> void:
	for peer: int in _viewers.keys():
		if int(_viewers[peer]) == id:
			server_close(peer)
	var node: Node = _container_nodes.get(id)
	if is_instance_valid(node):
		node.queue_free()
	_forget(_containers.get(id))
	_containers.erase(id)
	_container_nodes.erase(id)
	_body_left.erase(id)


func _crates_data() -> Dictionary:
	return _data.get("crates", {})


func _bodies_data() -> Dictionary:
	return _data.get("bodies", {})


func _crate_grid() -> InventoryGear:
	var grid := InventoryGear.new()
	grid.setup(_defs, {"slots": {}, "fixed": {"crate": _crates_data().get("grid", [6, 4])}, "fill_order": ["crate"]})
	return grid


## Server: opens the loot screen on a crate or body for `peer`.
func server_open(peer: int, node: Node3D) -> bool:
	var id := int(node.get_meta(&"container", -1))
	if not _containers.has(id) or _grids.get(peer) == null:
		return false
	_viewers[peer] = id
	if _session(peer) == null:
		_viewers.erase(peer)
		return false
	_send_container(peer, true)
	EventBus.publish(&"inventory.loot_opened", {"peer": peer, "container": id})
	return true


## Server: closes `peer`'s loot screen (they asked, walked off, died, or it is gone).
func server_close(peer: int) -> void:
	if not _viewers.has(peer):
		return
	_viewers.erase(peer)
	if peer == multiplayer.get_unique_id():
		_loot_closed()
	elif multiplayer.get_peers().has(peer):
		_loot_closed.rpc_id(peer)


## Server: the grid `peer` has open, if they may still use it: it exists, they are alive and
## within reach of it. Null otherwise.
func _session(peer: int) -> InventoryGear:
	var id := int(_viewers.get(peer, -1))
	var grid: InventoryGear = _containers.get(id)
	var node := _container_nodes.get(id) as Node3D
	var player := _player_of(peer)
	if grid == null or not is_instance_valid(node) or player == null or player.get_meta(&"dead", false):
		return null
	var reach := _loot_reach() + (BODY_DRIFT if node is LootBody else 0.0)
	if player.global_position.distance_to(node.global_position) > reach:
		return null
	return grid


func _send_container(peer: int, opening: bool) -> void:
	var id := int(_viewers.get(peer, -1))
	var grid: InventoryGear = _containers.get(id)
	if grid == null:
		return
	var body := _container_nodes.get(id) is LootBody
	var title := "BODY" if body else "CRATE"
	if peer == multiplayer.get_unique_id():
		_theirs = grid
		_theirs_title = title
		EventBus.publish(&"inventory.loot_changed", {"peer": peer, "opened": opening})
	elif multiplayer.get_peers().has(peer):
		_receive_container.rpc_id(peer, body, _snapshot(grid), title, opening)


@rpc("authority", "call_remote", "reliable")
func _receive_container(body: bool, snapshot: Dictionary, title: String, opening: bool) -> void:
	var grid := _new_grid() if body else _crate_grid()
	_apply_snapshot(grid, snapshot)
	_theirs_data = snapshot.get("data", {})
	_theirs = grid
	_theirs_title = title
	EventBus.publish(&"inventory.loot_changed", {"peer": multiplayer.get_unique_id(), "opened": opening})


@rpc("authority", "call_remote", "reliable")
func _loot_closed() -> void:
	_theirs = null
	_theirs_data = {}
	_theirs_title = ""
	EventBus.publish(&"inventory.loot_closed", {"peer": multiplayer.get_unique_id()})


## The open body or crate's grid as this instance sees it, or null when none is open.
func loot_grid() -> InventoryGear:
	return _theirs


func loot_title() -> String:
	return _theirs_title


## Client: closes the loot screen.
func request_close_loot() -> void:
	if multiplayer.is_server():
		server_close(multiplayer.get_unique_id())
	else:
		_request_close_loot.rpc_id(1)


@rpc("any_peer", "call_remote", "reliable")
func _request_close_loot() -> void:
	if multiplayer.is_server():
		server_close(multiplayer.get_remote_sender_id())


## Client: moves an item between this player's gear (`false`) and the open body or crate
## (`true`), to (x, y), maybe turned.
func request_transfer(from_theirs: bool, uid: int, to_theirs: bool, place: Dictionary) -> void:
	if multiplayer.is_server():
		server_transfer(multiplayer.get_unique_id(), from_theirs, uid, to_theirs, place)
	else:
		_request_transfer.rpc_id(1, from_theirs, uid, to_theirs, place)


@rpc("any_peer", "call_remote", "reliable")
func _request_transfer(from_theirs: bool, uid: int, to_theirs: bool, place: Dictionary) -> void:
	if multiplayer.is_server():
		server_transfer(multiplayer.get_remote_sender_id(), from_theirs, uid, to_theirs, place)


## Client: moves an item to the other side, into the first place it fits (Ctrl+click).
func request_quick_move(from_theirs: bool, uid: int) -> void:
	if multiplayer.is_server():
		server_quick_move(multiplayer.get_unique_id(), from_theirs, uid)
	else:
		_request_quick_move.rpc_id(1, from_theirs, uid)


@rpc("any_peer", "call_remote", "reliable")
func _request_quick_move(from_theirs: bool, uid: int) -> void:
	if multiplayer.is_server():
		server_quick_move(multiplayer.get_remote_sender_id(), from_theirs, uid)


## Client: takes everything that fits from the open body or crate.
func request_take_all() -> void:
	if multiplayer.is_server():
		server_take_all(multiplayer.get_unique_id())
	else:
		_request_take_all.rpc_id(1)


@rpc("any_peer", "call_remote", "reliable")
func _request_take_all() -> void:
	if multiplayer.is_server():
		server_take_all(multiplayer.get_remote_sender_id())


## Server: one move between `peer`'s gear and what they have open (or within either). The
## first request for an item wins; a later one finds it gone and is refused. Everyone looking
## into the container sees the result, and a refused drag snaps back.
func server_transfer(peer: int, from_theirs: bool, uid: int, to_theirs: bool, place: Dictionary) -> bool:
	server_stop_loading(peer)
	var mine: InventoryGear = _grids.get(peer)
	var theirs := _session(peer) if from_theirs or to_theirs else null
	var why := ""
	if mine == null:
		why = "no inventory"
	elif (from_theirs or to_theirs) and theirs == null:
		why = "nothing open in reach"
	else:
		var from := theirs if from_theirs else mine
		var to := theirs if to_theirs else mine
		why = from.transfer(uid, to, place)
	return _after_move(peer, uid, why, from_theirs or to_theirs)


## Server: moves an item to the other side into the first place it fits.
func server_quick_move(peer: int, from_theirs: bool, uid: int) -> bool:
	var mine: InventoryGear = _grids.get(peer)
	var theirs := _session(peer)
	var why := ""
	if mine == null or theirs == null:
		why = "nothing open in reach"
	elif from_theirs:
		why = theirs.transfer_anywhere(uid, mine)
	else:
		why = mine.transfer_anywhere(uid, theirs)
	return _after_move(peer, uid, why, true)


## Server: takes everything that fits from what `peer` has open.
func server_take_all(peer: int) -> int:
	if _session(peer) == null:
		_after_move(peer, -1, "nothing open in reach", true)
		return 0
	var id := int(_viewers[peer])
	var taken := _take_all(peer, id)
	_send(peer)
	_container_changed(id)
	return taken


func _take_all(peer: int, id: int) -> int:
	var mine: InventoryGear = _grids.get(peer)
	var theirs: InventoryGear = _containers.get(id)
	if mine == null or theirs == null:
		return 0
	var taken := 0
	for placed: Dictionary in theirs.all_items():
		if theirs.transfer_anywhere(int(placed["uid"]), mine).is_empty():
			taken += 1
	if taken > 0:
		EventBus.publish(&"inventory.loot_moved", {"peer": peer, "container": id, "uid": -1, "count": taken})
		_send(peer)
	return taken


func _after_move(peer: int, uid: int, why: String, touched_theirs: bool) -> bool:
	var id := int(_viewers.get(peer, -1))
	if why.is_empty():
		EventBus.publish(&"inventory.loot_moved", {"peer": peer, "container": id, "uid": uid, "count": 1})
	else:
		Log.info(&"inventory", "peer %d: loot move refused: %s" % [peer, why])
		EventBus.publish(&"inventory.loot_refused", {"peer": peer, "container": id, "uid": uid, "reason": why})
	_send(peer)
	if touched_theirs:
		if _session(peer) == null:
			server_close(peer)
		if _containers.has(id):
			_container_changed(id)
	return why.is_empty()


## Server: H (or a right click on it in the backpack) uses an item: a medkit heals over a
## few seconds. Returns false if there is none or nothing to heal. An item whose `use` names
## an `event` belongs to another module: it gets `{peer, item, used}` on that topic, takes the
## item itself if it accepts, and sets `used`.
func server_use(peer: int, item: String) -> bool:
	var use: Dictionary = item_info(item).get("use", {})
	var player := _player_of(peer)
	if use.is_empty() or player == null or player.get_meta(&"dead", false):
		return false
	if use.has("event"):
		if count(peer, item) <= 0:
			return false
		var ask := {"peer": peer, "item": item, "used": false, "handled": false}
		EventBus.publish(StringName(str(use["event"])), ask)
		# A medkit still heals when no module looks after bodies.
		if bool(ask["used"]) or bool(ask["handled"]) or not use.has("heal"):
			return bool(ask["used"])
	var health := player.get_node_or_null("Health") as HealthComponent
	if health == null or health.health >= health.max_health or _healing.has(player):
		return false
	if not server_take(peer, item):
		return false
	var seconds := maxf(float(use.get("seconds", 1.0)), 0.01)
	_healing[player] = {"per_second": float(use.get("heal", 0.0)) / seconds, "left": seconds}
	return true


## Server: spends one of the `uses` an `item` is good for, from the one most used up; the last
## use takes the item. False when they have none.
func server_spend_use(peer: int, item: String, uses: int) -> bool:
	var most_used := server_most_used(peer, item, uses)
	return not most_used.is_empty() and server_set_uses(peer, int(most_used["uid"]), int(most_used["left"]) - 1)


## Server: the `item` they carry with the fewest of its `uses` left, `{uid, left}`, or {}.
func server_most_used(peer: int, item: String, uses: int) -> Dictionary:
	var best := {}
	for placed: Dictionary in _carried(peer, func(p: Dictionary) -> bool: return str(p["item"]) == item):
		var left := int(item_data(int(placed["uid"])).get("uses", uses))
		if best.is_empty() or left < int(best["left"]):
			best = {"uid": int(placed["uid"]), "left": left}
	return best


## Server: leaves `left` uses in the item `uid`; none takes it away.
func server_set_uses(peer: int, uid: int, left: int) -> bool:
	if left <= 0:
		return not server_take_uid(peer, uid).is_empty()
	var data := item_data(uid).duplicate(true)
	data["uses"] = left
	server_set_item_data(peer, uid, data)
	return true


## Server: the uid of the first `item` they carry whose data passes `keep`, or -1.
func server_find(peer: int, item: String, keep: Callable) -> int:
	for placed: Dictionary in _carried(peer, func(p: Dictionary) -> bool: return str(p["item"]) == item):
		if bool(keep.call(item_data(int(placed["uid"])))):
			return int(placed["uid"])
	return -1


func request_use(item: String) -> void:
	# A module may ask for more than the item (which part of whom to treat).
	var ask := {"item": item, "asked": false}
	EventBus.publish(&"inventory.using", ask)
	if bool(ask["asked"]):
		return
	if multiplayer.is_server():
		server_use(multiplayer.get_unique_id(), item)
	else:
		_request_use.rpc_id(1, item)


@rpc("any_peer", "call_remote", "reliable")
func _request_use(item: String) -> void:
	if multiplayer.is_server():
		server_use(multiplayer.get_remote_sender_id(), item)


func _physics_process(delta: float) -> void:
	var prof := Prof.start()
	_physics_tick(delta)
	Prof.stop(&"inventory/module:physics", prof)


func _physics_tick(delta: float) -> void:
	if not multiplayer.is_server():
		return
	for peer: int in _loading.keys():
		var job: Dictionary = _loading[peer]
		job["left"] = float(job["left"]) - delta
		while float(job["left"]) <= 0.0 and _loading.has(peer):
			job["left"] = float(job["left"]) + _load_seconds(peer)
			if not _load_step(peer, job):
				_loading.erase(peer)
	_supply_left -= delta
	if _supply_left <= 0.0:
		_supply_left = SUPPLY_SECONDS
		for peer: int in _supplied:
			if _supplied[peer]:
				_supply(peer)
	for player: Node in _healing.keys():
		var h: Dictionary = _healing[player]
		var health := player.get_node_or_null("Health") as HealthComponent if is_instance_valid(player) else null
		if health == null or player.get_meta(&"dead", false):
			_healing.erase(player)
			continue
		var step := minf(delta, float(h["left"]))
		health.server_heal(float(h["per_second"]) * step)
		h["left"] = float(h["left"]) - step
		if float(h["left"]) <= 0.0:
			_healing.erase(player)
	for crate: Node in _crate_refill.keys():
		if not is_instance_valid(crate):
			_crate_refill.erase(crate)
			continue
		_crate_refill[crate] = float(_crate_refill[crate]) - delta
		if float(_crate_refill[crate]) <= 0.0:
			_crate_refill.erase(crate)
			var grid := _grid_of_container(crate)
			if grid != null and grid.is_empty():
				_fill(grid, _roll_all(str(crate.get_meta(&"loot_table", "crates"))), [], "loot")
			_container_changed(int(crate.get_meta(&"container", -1)))
	for id: int in _body_left.keys():
		_body_left[id] = float(_body_left[id]) - delta
		if float(_body_left[id]) <= 0.0:
			_remove_container(id)
	# Walking away from a body or crate (or dying) closes its loot screen.
	for peer: int in _viewers.keys():
		if _session(peer) == null:
			server_close(peer)


## A roll on the table `named` in items.json, and on what other modules put beside it.
func _roll_all(named: String) -> Array:
	var out := _roll(_data.get(named, {}))
	for table: Dictionary in _extra_loot.get(named, []):
		out.append_array(_roll(table))
	return out


## Item ids from a loot table `{rolls: [min, max], items: {id: weight}}`.
func _roll(table_def: Dictionary) -> Array:
	var table: Dictionary = table_def.get("items", {})
	var rolls: Array = table_def.get("rolls", [1, 2])
	var total := 0.0
	for id: String in table:
		total += float(table[id])
	var out := []
	if total <= 0.0:
		return out
	for i in randi_range(int(rolls[0]), int(rolls[1])):
		var pick := randf() * total
		for id: String in table:
			pick -= float(table[id])
			if pick <= 0.0:
				out.append(id)
				break
	return out


func _player_of(peer: int) -> Node3D:
	for node: Node in get_tree().get_nodes_in_group(&"players"):
		if int(node.get_meta(&"peer_id", 1)) == peer:
			return node as Node3D
	return null


## The ground under `at` (a physics ray down), or `at` itself if nothing is there.
func _on_ground(at: Vector3) -> Vector3:
	var world := get_viewport().find_world_3d()
	if world == null:
		return at
	# From just over the ground (or over `at` when that is higher, e.g. on a roof), not from
	# high above: under a roof, like a building's, that would land on the roof.
	var from_y := at.y + 20.0
	var ground_node := get_tree().get_first_node_in_group(&"ground")
	if ground_node != null and ground_node.has_method(&"ground_height"):
		from_y = maxf(at.y + PROBE_ABOVE_SELF, float(ground_node.call(&"ground_height", at.x, at.z)) + PROBE_ABOVE_GROUND)
	var query := PhysicsRayQueryParameters3D.create(Vector3(at.x, from_y, at.z), at + Vector3.DOWN * 40.0, PhysicsLayers.SOLID)
	query.collide_with_areas = false
	var exclude: Array[RID] = []
	for group: StringName in [&"players", &"enemies", &"civilians"]:
		for node: Node in get_tree().get_nodes_in_group(group):
			if node is CollisionObject3D:
				exclude.append((node as CollisionObject3D).get_rid())
	query.exclude = exclude
	var hit := world.direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		return hit["position"]
	# Far from players the server has no terrain loaded; the height map knows anyway.
	var ground := get_tree().get_first_node_in_group(&"ground")
	if ground != null and ground.has_method(&"ground_height"):
		return Vector3(at.x, float(ground.call(&"ground_height", at.x, at.z)), at.z)
	return at


func _on_peer_left(peer: int) -> void:
	_loading.erase(peer)
	_supplied.erase(peer)
	_forget(_grids.get(peer))
	_grids.erase(peer)
	_viewers.erase(peer)


## Server: a friend who joins late sees which crates are already emptied.
func _on_peer_joined(peer: int) -> void:
	if not multiplayer.is_server():
		return
	var emptied: Array[String] = []
	for node: Node in _container_nodes.values():
		if is_instance_valid(node) and node.get_meta(&"empty", false):
			emptied.append(String(node.name))
	if not emptied.is_empty():
		_receive_emptied.rpc_id(peer, emptied)


@rpc("authority", "call_remote", "reliable")
func _receive_emptied(names: Array) -> void:
	for crate_name: Variant in names:
		var node := get_node_or_null(NodePath(str(crate_name)))
		if node != null and node.has_method(&"set_empty"):
			node.call(&"set_empty", true)


## Server: `peer`'s gear as `[{item, container, x, y, rotated}]` for saving; a worn item's
## container is `slot:<name>`.
func server_items_of(peer: int) -> Array:
	var gear: InventoryGear = _grids.get(peer)
	var out := []
	if gear == null:
		return out
	for placed: Dictionary in gear.all_items():
		var container := "slot:%s" % placed["slot"] if placed.has("slot") else str(placed["grid"])
		var data := item_data(int(placed["uid"]))
		out.append({"item": placed["item"], "container": container, "x": placed["x"], "y": placed["y"], "rotated": placed["rotated"], "data": JSON.stringify(data) if not data.is_empty() else ""})
	return out


## Server: replaces `peer`'s gear with saved items, each where it was: worn items first, so
## their grids are open for what was inside. Anything that no longer fits there goes in the
## first free place, and what has no room at all lands at the player's feet rather than
## vanishing.
func server_restore_items(peer: int, items: Array) -> void:
	_forget(_grids.get(peer))
	var grid := _new_grid()
	if peer == multiplayer.get_unique_id():
		_mine = grid
	_grids[peer] = grid
	var ordered := items.filter(func(i: Dictionary) -> bool: return str(i.get("container", "")).begins_with("slot:"))
	ordered.append_array(items.filter(func(i: Dictionary) -> bool: return not str(i.get("container", "")).begins_with("slot:")))
	## [item, data] for what no longer fits anywhere.
	var spilled: Array[Array] = []
	for saved: Dictionary in ordered:
		var item := str(saved.get("item", ""))
		if item_info(item).is_empty():
			Log.warn(&"inventory", "peer %d: dropped unknown saved item '%s'" % [peer, item])
			continue
		var data := _parsed_or_empty(str(saved.get("data", "")))
		var why := grid.place(_next_uid, item, _place_of(saved))
		if not why.is_empty() and not grid.insert(_next_uid, item)["ok"]:
			spilled.append([item, data])
			continue
		if not data.is_empty():
			_item_data[_next_uid] = data
		_next_uid += 1
	var player := _player_of(peer)
	for left: Array in spilled:
		if player != null:
			server_spawn_loot(str(left[0]), _on_ground(player.global_position), left[1])
	_send(peer)


## `{slot}` or `{grid, x, y, rotated}` from a saved or sent item.
static func _place_of(saved: Dictionary) -> Dictionary:
	var container := str(saved.get("container", ""))
	if container.begins_with("slot:"):
		return {"slot": container.trim_prefix("slot:")}
	return {"grid": container, "x": int(saved.get("x", 0)), "y": int(saved.get("y", 0)), "rotated": bool(saved.get("rotated", false))}


## Server: loose loot and crate state, for saving: `{loot: [{item, position}], crates:
## [{index, items, refill_seconds}]}`, refill_seconds -1 for a crate not waiting to refill.
func server_world_state() -> Dictionary:
	var loot := []
	for node: Node in get_tree().get_nodes_in_group(&"loot"):
		var item := node as LootItem
		if item != null and not item.is_queued_for_deletion():
			loot.append({"item": item.item, "position": item.global_position, "data": _json_or_empty(item.get_meta(&"data", {}))})
	# Bodies do not outlast a restart; what they held is saved as loot where they lie.
	for id: int in _body_left.keys():
		var body := _container_nodes.get(id) as Node3D
		var grid: InventoryGear = _containers.get(id)
		if not is_instance_valid(body) or grid == null:
			continue
		var items := grid.all_items()
		for i in items.size():
			var a := TAU * i / maxf(1.0, items.size())
			loot.append({"item": items[i]["item"], "position": body.global_position + Vector3(cos(a), 0.0, sin(a)) * PILE_RADIUS, "data": _json_or_empty(item_data(int(items[i]["uid"])))})
	var crates := []
	for i in _crates.size():
		var crate := _crates[i]
		if not is_instance_valid(crate):
			continue
		crates.append({"index": i, "items": crate_contents(crate), "data": _crate_data(crate), "refill_seconds": float(_crate_refill.get(crate, -1.0))})
	return {"loot": loot, "crates": crates}


## Server: puts the world back as saved: the loot on the ground replaces whatever this
## session laid out, and crates take back their contents and refill timers. Crates match by
## spawn order; extra saved ones (fewer crates now) are ignored.
func server_restore_world(state: Dictionary) -> void:
	for node: Node in get_tree().get_nodes_in_group(&"loot"):
		node.queue_free()
	for id: int in _body_left.keys():
		_remove_container(id)
	var ground := get_tree().get_first_node_in_group(&"ground")
	for saved: Dictionary in state.get("loot", []):
		var at: Vector3 = saved.get("position", Vector3.ZERO)
		# The world may have changed since the save; loot now inside the ground is gone.
		if ground != null and ground.has_method(&"ground_height") and at.y < float(ground.call(&"ground_height", at.x, at.z)) - BURIED_DEPTH:
			continue
		server_spawn_loot(str(saved.get("item", "")), at, _parsed_or_empty(str(saved.get("data", ""))))
	for saved: Dictionary in state.get("crates", []):
		var i := int(saved.get("index", -1))
		if i < 0 or i >= _crates.size() or not is_instance_valid(_crates[i]):
			continue
		var crate := _crates[i]
		var grid := _grid_of_container(crate)
		if grid == null:
			continue
		_forget(grid)
		for placed: Dictionary in grid.all_items():
			grid.remove(int(placed["uid"]))
		var items: Array = []
		var datas: Array = []
		var saved_data: Array = saved.get("data", [])
		var saved_items: Array = saved.get("items", [])
		for n in saved_items.size():
			if not item_info(str(saved_items[n])).is_empty():
				items.append(str(saved_items[n]))
				datas.append(_parsed_or_empty(str(saved_data[n])) if n < saved_data.size() else {})
		_fill(grid, items, datas)
		var refill := float(saved.get("refill_seconds", -1.0))
		if refill >= 0.0:
			_crate_refill[crate] = refill
		else:
			_crate_refill.erase(crate)
		_container_changed(int(crate.get_meta(&"container", -1)))


## A player's (or body's) gear, empty: the slots, pockets, and nothing worn.
func _new_grid() -> InventoryGear:
	var layout: Dictionary = _data.get("gear", {})
	var gear := InventoryGear.new()
	gear.setup(_defs, {"slots": layout.get("slots", {}), "fixed": {"pockets": layout.get("pockets", [4, 1])}, "fill_order": layout.get("fill_order", [])})
	return gear


## Server: drops the data of everything in `gear`, which is going away for good (a body
## gone, a crate wiped, a player's gear replaced or gone with them); uids are never reused,
## so this only keeps the store from growing all session.
func _forget(gear: InventoryGear) -> void:
	if gear == null:
		return
	for placed: Dictionary in gear.all_items():
		_item_data.erase(int(placed["uid"]))


## Server: `gear` as sent to a client: its placement snapshot plus `data`, the own data of
## the items in it by uid (only those that have any).
func _snapshot(gear: InventoryGear) -> Dictionary:
	var out := gear.snapshot()
	var data := {}
	for placed: Dictionary in gear.all_items():
		var uid := int(placed["uid"])
		if _item_data.has(uid):
			data[uid] = _item_data[uid]
	out["data"] = data
	return out


## Rebuilds a copy of someone's gear from a `snapshot()`: worn items first, then the grids.
func _apply_snapshot(gear: InventoryGear, snapshot: Dictionary) -> void:
	var slots: Dictionary = snapshot.get("slots", {})
	for slot: String in slots:
		var worn: Dictionary = slots[slot]
		gear.place(int(worn["uid"]), str(worn["item"]), {"slot": slot})
	var grids: Dictionary = snapshot.get("grids", {})
	for name: String in grids:
		for placed: Dictionary in grids[name]:
			gear.place(int(placed["uid"]), str(placed["item"]), {"grid": name, "x": int(placed["x"]), "y": int(placed["y"]), "rotated": bool(placed["rotated"])})


## Server: sends `peer` their inventory. On the server's own player it is already current.
func _send(peer: int) -> void:
	_check_slots(peer)
	if peer == multiplayer.get_unique_id():
		EventBus.publish(&"inventory.changed", {"peer": peer})
		return
	var grid: InventoryGear = _grids.get(peer)
	if grid != null and multiplayer.get_peers().has(peer):
		_receive.rpc_id(peer, _snapshot(grid))
	EventBus.publish(&"inventory.changed", {"peer": peer})


@rpc("authority", "call_remote", "reliable")
func _receive(snapshot: Dictionary) -> void:
	_mine = _new_grid()
	_apply_snapshot(_mine, snapshot)
	_mine_data = snapshot.get("data", {})
	EventBus.publish(&"inventory.changed", {"peer": multiplayer.get_unique_id()})


## Server: an admin asked for a crate, or a roll of loot scattered on the ground.
func _on_admin_spawn(p: Dictionary) -> void:
	if not multiplayer.is_server():
		return
	var at: Vector3 = p["position"]
	match p.get("kind"):
		"crate":
			server_spawn_crate(at)
		"loot":
			var i := 0
			for item: String in _roll_loot():
				server_spawn_loot(item, at + Vector3(cos(i * 1.3), 0.6, sin(i * 1.3)) * 0.8, rolled_data(item, "loot"))
				i += 1
