# Tests for docking.
# Run: godot --headless --path godot --script res://tests/docking_test.gd
extends SceneTree

const Ship := preload("res://core/ship.gd")
const ShipLimits := preload("res://core/ship_limits.gd")
const Planet := preload("res://core/planet.gd")
const PlanetList := preload("res://core/planet_list.gd")
const Station := preload("res://core/station.gd")
const StationList := preload("res://core/station_list.gd")
const ErrorCounter := preload("res://tests/error_counter.gd")

var _failures := 0
var _errors := ErrorCounter.new()


func _initialize() -> void:
	OS.add_logger(_errors)
	for test: Callable in [_test_docking_rule, _test_cruise_slows_for_station, _test_game_data,
			_test_bad_stations, _test_docked_ship]:
		if not test.call():
			_check(false, "%s did not finish" % test.get_method())
		if _errors.count > 0 or _errors.script_count > 0:
			break
	_check(_errors.count == 0 and _errors.script_count == 0,
			"%d engine error(s), %d script error(s)" % [_errors.count, _errors.script_count])
	print("PASS: docking tests" if _failures == 0 else "FAIL: %d check(s)" % _failures)
	quit(0 if _failures == 0 else 1)


func _check(passed: bool, what: String) -> void:
	if not passed:
		printerr("FAIL ", what)
		_failures += 1


func _test_docking_rule() -> bool:
	var station := Station.new("s", 0, 0, -1000.0)
	_check(station.can_dock(0, 0, -500.0, 20.0), "docks at the range and speed limits")
	_check(not station.can_dock(0, 0, -499.0, 0.0), "too far")
	_check(not station.can_dock(0, 0, -1000.0, 20.1), "too fast")
	_check(station.can_dock(0, 0, -1000.0, 20.000000000001), "rounding does not refuse 20 m/s")
	_check(not station.can_dock(0, 0, -1000.0, NAN), "NaN speed")
	_check(not station.can_dock(NAN, 0, -1000.0, 0.0), "NaN position")
	return true


func _test_cruise_slows_for_station() -> bool:
	var limits := ShipLimits.new(100.0, 25.0)
	limits.cruise_speed = 50000.0
	limits.cruise_acceleration = 5000.0
	limits.approach_rate = 0.5
	var stations: Array[Station] = [Station.new("s", 0, 0, -200000.0)]
	var ship := Ship.new()
	ship.speed = 50000.0
	var seconds := 0.0
	while seconds < 120.0 and stations[0].distance(ship.x, ship.y, ship.z) > 100.0:
		ship.step(1, 0, 0, 0, limits, 1.0 / 60.0, true, [], stations)
		seconds += 1.0 / 60.0
	_check(stations[0].distance(ship.x, ship.y, ship.z) <= 100.0, "reaches the station")
	_check(ship.speed <= 101.0, "arrives at normal speed: %f" % ship.speed)
	return true


func _test_game_data() -> bool:
	var planets := PlanetList.load_file("res://data/planets.json")
	var stations := StationList.load_file("res://data/stations.json", planets)
	_check(stations.size() == 1, "one station is defined")
	for station in stations:
		for planet in planets:
			_check(planet.altitude(station.x, station.y, station.z) > 2000.0,
					"%s is clear of %s" % [station.name, planet.name])
	return true


func _write(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


# The loaders report bad data with push_error, so these errors are expected.
func _test_bad_stations() -> bool:
	var path := "user://bad_stations.json"
	var cases: Array[String] = [
		"{}",
		'[{"name": "a", "position": [1, 2]}]',
		'[{"position": [1, 2, 3]}]',
	]
	for text in cases:
		_write(path, text)
		var before := _errors.count
		_check(StationList.load_file(path).is_empty(), "refuses %s" % text)
		_check(_errors.count > before, "reports %s" % text)
		_errors.count = before
	DirAccess.remove_absolute(path)
	return true


func _test_docked_ship() -> bool:
	var stations: Array[Station] = [Station.new("s", 0, 0, -100.0)]
	var limits := ShipLimits.new(100.0, 25.0, 1.0, 1.0, 1.0)
	var ship := Ship.new()
	ship.speed = 50.0
	_check(not ship.dock(stations) and ship.docked_at == null, "too fast to dock")
	ship.speed = 10.0
	_check(ship.dock(stations) and ship.docked_at == stations[0], "docks")
	_check(ship.speed == 0.0, "docking stops the ship")
	ship.step(1, 1, 1, 1, limits, 1.0, true)
	_check(ship.speed == 0.0 and ship.z == 0.0 and ship.orientation == Quaternion.IDENTITY,
			"a docked ship does not move")
	_check(not ship.dock(stations), "cannot dock twice")
	ship.undock()
	ship.step(1, 0, 0, 0, limits, 1.0)
	_check(ship.docked_at == null and ship.z < 0.0, "flies after undocking")
	return true
