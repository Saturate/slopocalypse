extends GdUnitTestSuite
## Where a new squad may appear (`SquadSpots`): out of sight, and not where a fight just was.

const CONFIG := {"unseen_range": 300.0, "view_degrees": 110.0, "quiet_metres": 100.0, "quiet_seconds": 60.0}
const SPOT := Vector3(0, 0, -200)
const AT_IT := Vector3(0, 0, -1)


func _spots(height: Callable) -> SquadSpots:
	var spots := SquadSpots.new(CONFIG)
	spots.height = height
	return spots


func _flat_ground(_x: float, _z: float) -> float:
	return 0.0


func _hill_between(_x: float, z: float) -> float:
	return 12.0 if absf(z + 100.0) < 20.0 else 0.0


func test_a_squad_across_an_open_field_is_seen() -> void:
	assert_bool(_spots(_flat_ground).in_view(SPOT, Vector3.ZERO, AT_IT)).is_true()


func test_a_hill_hides_it() -> void:
	assert_bool(_spots(_hill_between).in_view(SPOT, Vector3.ZERO, AT_IT)).is_false()


func test_someone_looking_the_other_way_does_not_see_it() -> void:
	assert_bool(_spots(_flat_ground).in_view(SPOT, Vector3.ZERO, -AT_IT)).is_false()


func test_too_far_off_to_make_out() -> void:
	assert_bool(_spots(_flat_ground).in_view(SPOT * 2.0, Vector3.ZERO, AT_IT)).is_false()


func test_a_fight_keeps_new_squads_away_for_a_while() -> void:
	var spots := _spots(_flat_ground)
	spots.note_death(SPOT, 10.0)
	assert_bool(spots.is_quiet_ground(SPOT + Vector3(50, 0, 0), 20.0)).is_true()
	assert_bool(spots.is_quiet_ground(SPOT + Vector3(150, 0, 0), 20.0)).is_false()
	assert_bool(spots.is_quiet_ground(SPOT, 71.0)).is_false()
