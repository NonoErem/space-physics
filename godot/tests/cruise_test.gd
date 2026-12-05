# Tests for the cruise drive and planets.
# Run: godot --headless --path godot --script res://tests/cruise_test.gd
extends SceneTree

const Bodies := preload("res://core/bodies.gd")
const Ship := preload("res://core/ship.gd")
const ShipLimits := preload("res://core/ship_limits.gd")
const Planet := preload("res://core/planet.gd")
const PlanetList := preload("res://core/planet_list.gd")
const ViewMath := preload("res://view_math.gd")
const ErrorCounter := preload("res://tests/error_counter.gd")

const DT := 1.0 / 60.0

var _failures := 0
var _errors := ErrorCounter.new()
var _limits := ShipLimits.new(100.0, 25.0, 1.0, 1.0, 1.0)


func _initialize() -> void:
	OS.add_logger(_errors)
	_limits.cruise_speed = 50000.0
	_limits.cruise_acceleration = 5000.0
	_limits.cruise_turn_factor = 0.5
	_limits.min_altitude = 1000.0
	_limits.approach_rate = 0.5
	for test: Callable in [_test_cruise_speed, _test_leaving_cruise, _test_turning,
			_test_slows_near_planet, _test_cannot_pass_through, _test_can_leave_and_pass_by,
			_test_whole_trip, _test_data_file, _test_drawn_distance, _test_cruise_near_planet,
			_test_arrival_estimate, _test_bad_data_files]:
		if not test.call():
			_check(false, "%s did not finish" % test.get_method())
		if _errors.count > 0 or _errors.script_count > 0:
			break
	_check(_errors.count == 0 and _errors.script_count == 0,
			"%d engine error(s), %d script error(s)" % [_errors.count, _errors.script_count])
	print("PASS: cruise tests" if _failures == 0 else "FAIL: %d check(s)" % _failures)
	quit(0 if _failures == 0 else 1)


func _check(passed: bool, what: String) -> void:
	if not passed:
		printerr("FAIL ", what)
		_failures += 1


func _fly(ship: Ship, seconds: float, cruise: bool, planets: Array[Planet] = []) -> void:
	for i in roundi(seconds / DT):
		ship.step(1.0, 0, 0, 0, _limits, DT, cruise, planets)


func _test_cruise_speed() -> bool:
	var ship := Ship.new()
	_fly(ship, 5.0, true)
	_check(absf(ship.speed - 25000.0) < 1.0, "cruise accelerates: %f" % ship.speed)
	_fly(ship, 10.0, true)
	_check(ship.speed == 50000.0, "reaches cruise speed: %f" % ship.speed)
	return true


func _test_leaving_cruise() -> bool:
	var ship := Ship.new()
	ship.speed = 50000.0
	ship.drive_active = true  # as left by cruise
	_fly(ship, 5.0, false)
	_check(ship.speed > 100.0 and ship.speed < 26000.0, "slows quickly after cruise: %f" % ship.speed)
	_fly(ship, 6.0, false)
	_check(ship.speed == 100.0, "settles at normal top speed: %f" % ship.speed)
	ship.step(0, 0, 0, 0, _limits, 1.0)
	_check(ship.speed == 75.0, "then brakes normally: %f" % ship.speed)
	return true


func _test_turning() -> bool:
	var normal := Ship.new()
	normal.step(0, 0, 1, 0, _limits, 1.0)
	var cruising := Ship.new()
	cruising.speed = 1000.0
	cruising.drive_active = true
	cruising.step(0, 0, 1, 0, _limits, 1.0, true)
	var difference := cruising.orientation.get_angle() - normal.orientation.get_angle() * 0.5
	_check(absf(difference) < 1e-4, "steering is gentler when fast: %f" % difference)
	return true


func _test_slows_near_planet() -> bool:
	var planets: Array[Planet] = [Planet.new("a", 0, 0, -100000.0, 10000.0)]
	var ship := Ship.new()
	ship.speed = 50000.0
	ship.step(1, 0, 0, 0, _limits, DT, true, planets)
	# 90 km altitude, 1 km of it reserved: (90000 - 1000) * 0.5.
	_check(absf(ship.speed - 44500.0) < 1.0, "speed is capped by altitude: %f" % ship.speed)
	_fly(ship, 60.0, true, planets)
	var altitude := planets[0].altitude(ship.x, ship.y, ship.z)
	_check(altitude >= 999.9 and altitude < 1001.0, "stops at the minimum altitude: %f" % altitude)
	_check(ship.speed == 0.0, "is stopped there: %f" % ship.speed)
	return true


func _test_cannot_pass_through() -> bool:
	# One huge step, far longer than the planet is wide.
	var planets: Array[Planet] = [Planet.new("a", 0, 0, -100000.0, 10000.0)]
	var ship := Ship.new()
	ship.speed = 50000.0
	ship.step(1, 0, 0, 0, _limits, 100.0, true, planets)
	_check(absf(ship.z + 89000.0) < 0.01, "does not jump through a planet: z %f" % ship.z)
	for dt: float in [1e150, 1e200]:
		var far := Ship.new()
		far.step(1, 0, 0, 0, _limits, dt, true, planets)
		_check(absf(far.z + 89000.0) < 0.01, "nor with a step of %s: z %f" % [dt, far.z])
	return true


func _test_can_leave_and_pass_by() -> bool:
	var planets: Array[Planet] = [Planet.new("a", 0, 0, 11000.0, 10000.0)]
	var leaving := Ship.new()  # starts exactly at the minimum altitude, nose away
	_fly(leaving, 1.0, false, planets)
	_check(leaving.z < -10.0, "can fly away from the limit: %f" % leaving.z)

	var inside := Ship.new()  # starts below the minimum altitude, nose away
	inside.z = 500.0
	_fly(inside, 1.0, false, planets)
	_check(inside.z < 490.0, "can climb out from below the limit: %f" % inside.z)

	var beside: Array[Planet] = [Planet.new("b", 20000.0, 0, -5000.0, 10000.0)]
	var passing := Ship.new()
	passing.speed = 100.0
	passing.step(1, 0, 0, 0, _limits, 100.0, false, beside)
	_check(absf(passing.z + 10000.0) < 1e-6, "a near miss is not blocked: %f" % passing.z)
	return true


# From the starting point to Ember, steering at it, with the game's cruise drive.
func _test_whole_trip() -> bool:
	var planets := PlanetList.load_file("res://data/planets.json")
	var goal := planets[2]
	var limits := ShipLimits.new(100.0, 25.0, 1.0, 1.0, 1.0)
	limits.cruise_speed = 500000.0
	limits.cruise_acceleration = 50000.0
	limits.min_altitude = 1000.0
	limits.approach_rate = 0.5
	var ship := Ship.new()
	ship.match_reference(planets)
	var seconds := 0.0
	while seconds < 600.0 and goal.altitude(ship.x, ship.y, ship.z) > 2000.0:
		ship.orientation = Quaternion(Vector3.FORWARD,
				Vector3(goal.x - ship.x, goal.y - ship.y, goal.z - ship.z).normalized())
		ship.step(1, 0, 0, 0, limits, DT, true, planets)
		Bodies.advance(planets, DT)
		seconds += DT
	var altitude := goal.altitude(ship.x, ship.y, ship.z)
	_check(altitude <= 2000.0 and altitude >= 999.9, "arrives at Ember: %f" % altitude)
	_check(seconds > 30.0 and seconds < 200.0, "trip time is reasonable: %f s" % seconds)
	_check(ship.relative_speed(planets) <= 600.0, "arrives slowly: %f" % ship.relative_speed(planets))
	_check(ship.reference_body(planets) == goal, "and moving with it")
	print("trip: %.0f s, arriving at %.0f m/s" % [seconds, ship.relative_speed(planets)])
	return true


func _test_data_file() -> bool:
	var planets := PlanetList.load_file("res://data/planets.json")
	_check(planets.size() == 4, "a sun, two planets and a moon are defined")
	for planet in planets:
		_check(planet.altitude(0, 0, 0) > _limits.min_altitude, "the ship starts clear of %s" % planet.name)
	return true


func _test_drawn_distance() -> bool:
	_check(ViewMath.drawn_distance(1000.0) == 1000.0, "near things are drawn where they are")
	var previous := 0.0
	for distance: float in [1e5, 2e5, 2.1e5, 1e6, 3e6, 1e7, 1e8]:
		var drawn := ViewMath.drawn_distance(distance)
		_check(drawn > previous, "farther stays farther at %f" % distance)
		_check(drawn < 1.8e6, "stays in camera range at %f" % distance)
		previous = drawn
	return true


func _test_cruise_near_planet() -> bool:
	# At the minimum altitude, cruise must not give cruise acceleration.
	var planets: Array[Planet] = [Planet.new("a", 0, 0, 11000.0, 10000.0)]
	var ship := Ship.new()
	ship.step(1, 0, 0, 0, _limits, 1.0, true, planets)
	_check(ship.speed == 25.0, "accelerates normally near a planet: %f" % ship.speed)
	return true


func _test_arrival_estimate() -> bool:
	var planets: Array[Planet] = [Planet.new("a", 0, 0, -2000000.0, 10000.0)]
	var ship := Ship.new()
	ship.speed = 50000.0
	var estimate := Ship.seconds_to_arrive(planets[0].altitude(0, 0, 0), ship.speed, _limits)
	var seconds := 0.0
	while seconds < 300.0 and planets[0].altitude(ship.x, ship.y, ship.z) > 1000.01:
		ship.step(1, 0, 0, 0, _limits, DT, true, planets)
		seconds += DT
	_check(absf(estimate - seconds) < 2.0, "arrival estimate %f, real %f" % [estimate, seconds])
	_check(Ship.seconds_to_arrive(5000.0, 0.0, _limits) == INF, "never arrives when stopped")
	return true


# The loader reports each bad entry with push_error, so these errors are expected.
func _test_bad_data_files() -> bool:
	var path := "user://bad_planets.json"
	var good := '{"name": "ok", "position": [1, 2, 3], "radius": 5}'
	var cases := {
		"{}": 0,
		'[{"name": "a", "radius": 5}, %s]' % good: 1,
		'[{"name": "a", "position": [1, 2], "radius": 5}]': 0,
		'[{"name": "a", "position": [1, "2", 3], "radius": 5}]': 0,
		'[{"name": "a", "position": [1, 2, 3], "radius": 0}]': 0,
		'[{"position": [1, 2, 3], "radius": 5}]': 0,
		'[{"name": "a", "position": [1, 2, 3], "radius": 5, "gravity": -1}]': 0,
		'[{"name": "a", "position": [1, 2, 3], "radius": 5, "gravity": "1"}]': 0,
		'[{"name": "a", "position": [1, 2, 3], "radius": 5, "gravity": 1e999}]': 0,
	}
	for text: String in cases:
		var file := FileAccess.open(path, FileAccess.WRITE)
		file.store_string(text)
		file.close()
		var before := _errors.count
		var planets := PlanetList.load_file(path)
		_check(planets.size() == cases[text], "bad data %s gave %d planets" % [text, planets.size()])
		_check(_errors.count > before, "bad data is reported: %s" % text)
		_errors.count = before
	DirAccess.remove_absolute(path)
	return true
