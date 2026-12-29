extends GdUnitTestSuite
## No house the city puts up falls before anything has hit it.


func test_every_house_of_the_city_stands() -> void:
	var site: CitySite = auto_free(CitySite.new())
	site.config = (Data.load_json("res://modules/city/data/city.json") as Dictionary)
	add_child(site)
	site.set_process(false)
	site.build_all()
	assert_int(site.houses.size()).is_greater(10)
	for id in site.houses:
		var model := site.houses[id].model
		assert_bool(model.support_start(100, 80)).is_true()
	for id in site.houses:
		var model := site.houses[id].model
		while not model.support_ready():
			OS.delay_msec(1)
		var found := model.support_take()
		assert_bool(found["unfinished"]).is_false()
		for piece: Dictionary in found["falls"]:
			fail("%s drops %d kg at %s: %s" % [id, piece["kilos"], piece["centre"], site.houses[id].params])
