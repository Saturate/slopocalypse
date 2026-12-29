extends GdUnitTestSuite
## The flash at the muzzle: shown for a frame at least, sized by the gun, never piling up.


func _gun(calibre: String, build: Dictionary) -> HitscanWeapon:
	var gun: HitscanWeapon = auto_free(HitscanWeapon.new())
	gun.calibre = calibre
	gun.set_meta(&"build", build)
	return gun


func _flash() -> MuzzleFlash:
	var flash: MuzzleFlash = auto_free(MuzzleFlash.new())
	add_child(flash)
	return flash


func test_a_suppressor_hides_most_of_it_and_bigger_rounds_flash_more() -> void:
	var rifle := MuzzleFlash.size_of(_gun("5.56x45", {}))
	assert_float(MuzzleFlash.size_of(_gun("5.56x45", {"muzzle": "muz_supp"}))).is_less(rifle * 0.3)
	assert_float(MuzzleFlash.size_of(_gun("5.56x45", {"muzzle": "muz_flash"}))).is_between(rifle * 0.3, rifle * 0.8)
	assert_float(MuzzleFlash.size_of(_gun("7.62x51", {}))).is_greater(rifle)
	assert_float(MuzzleFlash.size_of(_gun("9x19", {}))).is_less(rifle)


func test_one_slow_frame_still_draws_it() -> void:
	var flash := _flash()
	flash.burst(Transform3D.IDENTITY, 1.0, 0.0)
	assert_bool(flash.advance(1.0)).is_true()
	assert_bool(flash.advance(1.0)).is_false()


func test_it_hardly_lights_the_ground_at_noon() -> void:
	assert_float(MuzzleFlash.light_energy_at(1.0)).is_less(MuzzleFlash.light_energy_at(0.0) * 0.25)


func test_many_guns_firing_at_once_share_a_few_flashes() -> void:
	var effects: ShotEffects = auto_free(ShotEffects.new())
	add_child(effects)
	for i in 200:
		EventBus.publish(&"weapon.fired", {"round": i, "weapon": null, "holder": null, "from": Vector3.ZERO})
	assert_int(effects.find_children("*", "MuzzleFlash", false, false).size()).is_equal(int(MuzzleFlash.config()["at_once"]))
	effects.call(&"_process_tick", 1.0)
	effects.call(&"_process_tick", 1.0)
	for flash: MuzzleFlash in effects.find_children("*", "MuzzleFlash", false, false):
		assert_bool(flash.visible).is_false()
