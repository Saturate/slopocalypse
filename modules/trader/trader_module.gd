extends Node
## The trader at home base: a stall inside the camp's fence, on its spot in the camp's
## layout (CampLayout, carried by `world.ready`). F at it opens the trade screen:
## buy from the stock for tokens (it goes into your gear if it fits), sell anything you
## carry for a share of its price. The server decides every trade; tokens live with the
## missions module (`missions_api`), gear with the inventory (`inventory_api`).

const CONFIG := "res://modules/trader/data/trader.json"
const REQUIRED := {"reach": TYPE_FLOAT, "sell_share": TYPE_FLOAT, "unlisted_price": TYPE_FLOAT, "stock": TYPE_ARRAY}
## Without a camp layout, the stall stands this far off the spawn (see `_on_world_ready`).
const FALLBACK_OFFSET := Vector3(4.0, 0.0, 0.0)
## How squarely you must face the stall to use it.
const FACING := 0.6

var config: Dictionary = {}
var _stall: TraderStall
## The goods and tabs with what other modules bring, once they have all loaded.
var _goods: Dictionary = {}


func _ready() -> void:
	add_to_group(&"trader_api")
	var parsed: Variant = Data.load_json(CONFIG)
	if not parsed is Dictionary or not Data.require(CONFIG, parsed, REQUIRED):
		return
	config = parsed
	EventBus.subscribe(&"world.ready", _on_world_ready)
	EventBus.subscribe(&"player.interact", _on_player_interact)
	EventBus.subscribe(&"player.spawned", _on_player_spawned)


func _exit_tree() -> void:
	EventBus.unsubscribe(&"world.ready", _on_world_ready)
	EventBus.unsubscribe(&"player.interact", _on_player_interact)
	EventBus.unsubscribe(&"player.spawned", _on_player_spawned)


## The stock: `[{item, price}]`.
func stock() -> Array:
	return _all_goods()["stock"]


## Other modules add to `stock` and `tabs` through `trader.stocking`, asked once.
func _all_goods() -> Dictionary:
	if _goods.is_empty():
		_goods = {"stock": (config.get("stock", []) as Array).duplicate(), "tabs": (config.get("tabs", []) as Array).duplicate()}
		EventBus.publish(&"trader.stocking", _goods)
	return _goods


## The trade screen's tabs over the goods, `[{category, label}]` (categories from the
## inventory's item data). A tab of category `all` shows everything; the last tab also holds
## goods whose category no tab names.
func tabs() -> Array:
	return _all_goods()["tabs"]


## What a purchase of `item` comes with: the stock entry's `count` for rounds (a box of
## them), nothing for anything else (magazines are sold empty).
func _bought_data(item: String) -> Dictionary:
	for entry: Dictionary in stock():
		if str(entry["item"]) == item and entry.has("count"):
			return {"count": int(entry["count"])}
	return {}


## What an item costs at the stall: its stock price, else the item's own price (rounds
## price by the box in items.json), else `unlisted_price`.
func price_of(item: String) -> int:
	for entry: Dictionary in stock():
		if str(entry["item"]) == item and entry.has("price"):
			return int(entry["price"])
	var inventory := get_tree().get_first_node_in_group(&"inventory_api")
	if inventory != null:
		var own := int(inventory.call(&"price_of", item))
		if own > 0:
			return own
	return int(config.get("unlisted_price", 10))


## What the trader pays for an item.
func sell_price(item: String) -> int:
	if not str(appraise(item, {})["refused"]).is_empty():
		return 0
	return maxi(1, int(round(price_of(item) * float(config.get("sell_share", 0.5)))))


## What selling `held` of `item` pays: rounds by the round (the box price over the rounds
## in a box, times the sell share), anything else its sell price.
func sell_value(item: String, held: int) -> int:
	for entry: Dictionary in stock():
		if str(entry["item"]) == item and entry.has("count"):
			var per_round := float(price_of(item)) / maxf(1.0, float(entry["count"]))
			return maxi(1, int(round(per_round * held * float(config.get("sell_share", 0.5)))))
	return sell_price(item)


## What a module says about one item as it is, by `data` (how worn it is): `share` of its
## price, `tokens` and `mended` (its data afterwards) when it can be repaired, and `refused`
## when the trader will not have it.
func appraise(item: String, data: Dictionary) -> Dictionary:
	var ask := {"item": item, "data": data, "share": 1.0, "tokens": 0, "mended": {}, "refused": ""}
	EventBus.publish(&"trader.appraise", ask)
	return ask


## What `held` of `item` with this `data` sells for: worn things for less.
func worn_value(item: String, held: int, data: Dictionary) -> int:
	var offer := appraise(item, data)
	if not str(offer["refused"]).is_empty():
		return 0
	return maxi(1, roundi(sell_value(item, held) * float(offer["share"])))


## What the rounds loaded in a magazine or gun sell for, by the round as loose ones do.
func rounds_value(rounds: Array) -> int:
	var by_kind := {}
	for round_id: Variant in rounds:
		by_kind[str(round_id)] = int(by_kind.get(str(round_id), 0)) + 1
	var pay := 0
	for round_id: String in by_kind:
		pay += sell_value(round_id, int(by_kind[round_id]))
	return pay


func _on_world_ready(payload: Dictionary) -> void:
	var camp := CampLayout.of_ready(payload)
	_stall = TraderStall.new()
	_stall.name = "TraderStall"
	add_child(_stall)
	if camp != null:
		_stall.global_transform = camp.spot("trader")
	else:
		# Without a camp layout (world.json's camp is broken, which the world logs): beside
		# the spawn, across from the mission board, facing it. The marker floats a metre up.
		var spawn: Vector3 = payload.get("spawn", Vector3.ZERO)
		_stall.global_position = spawn + Vector3.DOWN + FALLBACK_OFFSET
		_stall.global_basis = Basis.looking_at(-FALLBACK_OFFSET, Vector3.UP)


## Whether `player` is at the stall and facing it.
func at_stall(player: Node3D) -> bool:
	if _stall == null:
		return false
	var head := player.get_node_or_null("Head/Camera") as Node3D
	var eye := head.global_position if head != null else player.global_position + Vector3.UP * 1.6
	var forward := -head.global_transform.basis.z if head != null else -player.global_transform.basis.z
	var to := _stall.global_position + Vector3.UP * 1.1 - eye
	return to.length() < float(config.get("reach", 3.0)) + 1.0 and forward.dot(to.normalized()) > FACING


## Server: within reach of the stall (trades are refused from further away).
func _near(player: Node3D) -> bool:
	return _stall != null and player != null and player.global_position.distance_to(_stall.global_position) < float(config.get("reach", 3.0)) + 2.0


func _on_player_interact(payload: Dictionary) -> void:
	if not multiplayer.is_server() or payload.get("handled", false):
		return
	var player := payload["player"] as Node3D
	if not at_stall(player):
		return
	payload["handled"] = true
	var peer := int(player.get_meta(&"peer_id", 1))
	if peer == multiplayer.get_unique_id():
		EventBus.publish(&"trader.opened", {"peer": peer})
	elif multiplayer.get_peers().has(peer):
		_open.rpc_id(peer)


@rpc("authority", "call_remote", "reliable")
func _open() -> void:
	EventBus.publish(&"trader.opened", {"peer": multiplayer.get_unique_id()})


## Client: buys one `item` from the stock.
func request_buy(item: String) -> void:
	if multiplayer.is_server():
		server_buy(multiplayer.get_unique_id(), item)
	else:
		_request_buy.rpc_id(1, item)


@rpc("any_peer", "call_remote", "reliable")
func _request_buy(item: String) -> void:
	if multiplayer.is_server():
		server_buy(multiplayer.get_remote_sender_id(), item)


## Client: sells the item `uid` from this player's gear.
func request_sell(uid: int) -> void:
	if multiplayer.is_server():
		server_sell(multiplayer.get_unique_id(), uid)
	else:
		_request_sell.rpc_id(1, uid)


@rpc("any_peer", "call_remote", "reliable")
func _request_sell(uid: int) -> void:
	if multiplayer.is_server():
		server_sell(multiplayer.get_remote_sender_id(), uid)


## Server: one `item` for its price, if it is in stock, `peer` is at the stall, has the
## tokens and room for it. Refusals say why on the event bus.
func server_buy(peer: int, item: String) -> bool:
	var missions := get_tree().get_first_node_in_group(&"missions_api")
	var inventory := get_tree().get_first_node_in_group(&"inventory_api")
	var why := ""
	if missions == null or inventory == null:
		why = "no trading here"
	elif not stock().any(func(e: Dictionary) -> bool: return str(e["item"]) == item):
		why = "not in stock"
	elif not _near(_player_of(peer)):
		why = "not at the stall"
	elif int(missions.call(&"server_tokens_of", peer)) < price_of(item):
		why = "not enough tokens"
	elif not inventory.call(&"server_give", peer, item, _bought_data(item)):
		why = "no room"
	if not why.is_empty():
		EventBus.publish(&"trader.refused", {"peer": peer, "item": item, "reason": why})
		return false
	missions.call(&"server_set_tokens", peer, int(missions.call(&"server_tokens_of", peer)) - price_of(item))
	EventBus.publish(&"trader.bought", {"peer": peer, "item": item, "tokens": price_of(item)})
	return true


## Server: takes the item `uid` from `peer`'s gear and pays its sell price.
func server_sell(peer: int, uid: int) -> bool:
	var missions := get_tree().get_first_node_in_group(&"missions_api")
	var inventory := get_tree().get_first_node_in_group(&"inventory_api")
	if missions == null or inventory == null or not _near(_player_of(peer)):
		EventBus.publish(&"trader.refused", {"peer": peer, "uid": uid, "reason": "not at the stall"})
		return false
	var no := str(appraise(str(inventory.call(&"item_of", peer, uid)), inventory.call(&"data_of", uid))["refused"])
	if not no.is_empty():
		EventBus.publish(&"trader.refused", {"peer": peer, "uid": uid, "reason": no})
		return false
	var held := int(inventory.call(&"count_of", uid))
	var loaded: Array = (inventory.call(&"rounds_of", uid) as Array).duplicate()
	var data: Dictionary = (inventory.call(&"data_of", uid) as Dictionary).duplicate(true)
	var item := str(inventory.call(&"server_take_uid", peer, uid))
	if item.is_empty():
		EventBus.publish(&"trader.refused", {"peer": peer, "uid": uid, "reason": "cannot sell that"})
		return false
	var pay := worn_value(item, held, data) + rounds_value(loaded)
	missions.call(&"server_set_tokens", peer, int(missions.call(&"server_tokens_of", peer)) + pay)
	EventBus.publish(&"trader.sold", {"peer": peer, "item": item, "tokens": pay})
	return true


func _player_of(peer: int) -> Node3D:
	for node: Node in get_tree().get_nodes_in_group(&"players"):
		if int(node.get_meta(&"peer_id", 1)) == peer:
			return node as Node3D
	return null


## Client only: the local player's prompt and trade screen.
func _on_player_spawned(p: Dictionary) -> void:
	if DisplayServer.get_name() == "headless" or not p.get("local", false):
		return
	var prompt := TraderPrompt.new()
	prompt.name = "TraderPrompt"
	prompt.trader = self
	prompt.player = p["player"] as Node3D
	add_child(prompt)
	var screen := TraderScreen.new()
	screen.name = "TraderScreen"
	screen.trader = self
	screen.peer = int((p["player"] as Node).get_meta(&"peer_id", 1))
	add_child(screen)


## Client: has the item `uid` from this player's gear repaired.
func request_repair(uid: int) -> void:
	if multiplayer.is_server():
		server_repair(multiplayer.get_unique_id(), uid)
	else:
		_request_repair.rpc_id(1, uid)


@rpc("any_peer", "call_remote", "reliable")
func _request_repair(uid: int) -> void:
	if multiplayer.is_server():
		server_repair(multiplayer.get_remote_sender_id(), uid)


## Server: repairs the item `uid` in `peer`'s own gear for tokens, if it can be, they are at
## the stall and have them.
func server_repair(peer: int, uid: int) -> bool:
	var missions := get_tree().get_first_node_in_group(&"missions_api")
	var inventory := get_tree().get_first_node_in_group(&"inventory_api")
	var why := ""
	var offer := {}
	if missions == null or inventory == null or not _near(_player_of(peer)):
		why = "not at the stall"
	else:
		var item := str(inventory.call(&"item_of", peer, uid))
		offer = appraise(item, inventory.call(&"data_of", uid)) if not item.is_empty() else {}
		if (offer.get("mended", {}) as Dictionary).is_empty():
			why = "nothing to repair"
		elif int(missions.call(&"server_tokens_of", peer)) < int(offer["tokens"]):
			why = "not enough tokens"
	if not why.is_empty():
		EventBus.publish(&"trader.refused", {"peer": peer, "uid": uid, "reason": why})
		return false
	missions.call(&"server_set_tokens", peer, int(missions.call(&"server_tokens_of", peer)) - int(offer["tokens"]))
	inventory.call(&"server_set_item_data", peer, uid, offer["mended"])
	EventBus.publish(&"trader.repaired", {"peer": peer, "item": offer["item"], "tokens": offer["tokens"]})
	return true
