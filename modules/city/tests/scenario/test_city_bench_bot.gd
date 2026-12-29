extends GdUnitTestSuite
## `--bot=city` is the solo-city benchmark's walk: the server keeps that player alive, or
## the city's soldiers shoot it, it respawns at the start and they pile up round it, and the
## bench measures that instead of the walk.

const PLAYER := "res://modules/player/scenes/player.tscn"
const CITY := "res://modules/city/city_module.gd"


func after_test() -> void:
	Net.extra_args.clear()


func _spawn(args: PackedStringArray) -> PlayerController:
	Net.extra_args = args
	add_child(auto_free((load(CITY) as GDScript).new()))
	var player: PlayerController = auto_free((load(PLAYER) as PackedScene).instantiate())
	add_child(player)
	EventBus.publish(&"player.spawned", {"player": player, "local": false})
	return player


func test_the_bench_walker_cannot_be_killed() -> void:
	var player := _spawn(PackedStringArray(["--bot=city"]))
	assert_bool(HealthComponent.find_on(player).invulnerable).is_true()


func test_without_the_bench_walk_players_can_be_killed() -> void:
	var player := _spawn(PackedStringArray(["--start=city"]))
	assert_bool(HealthComponent.find_on(player).invulnerable).is_false()


func test_soldiers_stay_where_they_are_put_and_can_be_killed() -> void:
	var moved: Array[Node] = []
	var note := func(p: Dictionary) -> void: moved.append(p["player"])
	EventBus.subscribe(&"player.move_requested", note)
	Net.extra_args = PackedStringArray(["--start=city", "--bot=city"])
	var city: Node = auto_free((load(CITY) as GDScript).new())
	add_child(city)
	var site: CitySite = auto_free(CitySite.new())
	site.config = Data.load_json("res://modules/city/data/city.json")
	add_child(site)
	city.set(&"site", site)
	var people: Array[PlayerController] = []
	for npc: bool in [false, true]:
		var person: PlayerController = auto_free((load(PLAYER) as PackedScene).instantiate())
		add_child(person)
		EventBus.publish(&"player.spawned", {"player": person, "local": false, "npc": npc})
		people.append(person)
	await get_tree().process_frame
	EventBus.unsubscribe(&"player.move_requested", note)
	assert_array(moved).contains_exactly([people[0]])
	assert_bool(HealthComponent.find_on(people[1]).invulnerable).is_false()
