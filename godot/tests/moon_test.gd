# Tests for the moon: its orbit, and flying, orbiting and landing near it.
# Run: godot --headless --path godot --script res://tests/moon_test.gd
extends SceneTree

const Bodies := preload("res://core/bodies.gd")
const Ship := preload("res://core/ship.gd")
const ShipLimits := preload("res://core/ship_limits.gd")
const Planet := preload("res://core/planet.gd")
const PlanetList := preload("res://core/planet_list.gd")
const OrbitGuide := preload("res://core/orbit_guide.gd")
const ErrorCounter := preload("res://tests/error_counter.gd")

const DT := 1.0 / 60.0

var _failures := 0
var _errors := ErrorCounter.new()
var _limits := ShipLimits.new(100.0, 25.0, 1.2, 0.8, 2.0)
var _planets: Array[Planet] = []
var _moon: Planet


func _initialize() -> void:
	OS.add_logger(_errors)
	_limits.cruise_speed = 50000.0
	_limits.cruise_acceleration = 5000.0
	_limits.min_altitude = 1000.0
	_limits.approach_rate = 0.5
	_limits.ground_clearance = 4.0
	_limits.lift_speed = 20.0
	_limits.lift_acceleration = 15.0
	_limits.descent_rate = 0.25
	_limits.level_altitude = 100.0
	for test: Callable in [_test_orbit_of_the_moon, _test_assist_follows, _test_orbiting_the_moon,
			_test_landing_and_take_off, _test_unassisted_fall, _test_crossing_the_edge,
			_test_cruise_there, _test_advice, _test_bad_moons]:
		_reset()
		if not test.call():
			_check(false, "%s did not finish" % test.get_method())
		if _errors.count > 0 or _errors.script_count > 0:
			break
	_check(_errors.count == 0 and _errors.script_count == 0,
			"%d engine error(s), %d script error(s)" % [_errors.count, _errors.script_count])
	print("PASS: moon tests" if _failures == 0 else "FAIL: %d check(s)" % _failures)
	quit(0 if _failures == 0 else 1)


func _reset() -> void:
	_planets = PlanetList.load_file("res://data/planets.json")
	_moon = _planets[3]


func _check(passed: bool, what: String) -> void:
	if not passed:
		printerr("FAIL ", what)
		_failures += 1


# A level ship above the moon's pole (+Y), moving with it.
func _ship_over_moon(altitude: float) -> Ship:
	var ship := Ship.new()
	ship.x = _moon.x
	ship.y = _moon.y + _moon.radius + altitude
	ship.z = _moon.z
	ship.vx = _moon.vx
	ship.vy = _moon.vy
	ship.vz = _moon.vz
	return ship


# One frame, in the order the game uses.
func _tick(ship: Ship, throttle := 0.0, assist := true, lift := 0.0, cruise := false, dt := DT) -> void:
	ship.step(throttle, 0, 0, 0, _limits, dt, cruise, _planets, [], assist, lift)
	Bodies.advance(_planets, dt)


func _fly(ship: Ship, seconds: float, throttle := 0.0, assist := true, lift := 0.0) -> void:
	for i in roundi(seconds / DT):
		_tick(ship, throttle, assist, lift)


# Position relative to the moon.
func _offset(ship: Ship) -> Array[float]:
	return [ship.x - _moon.x, ship.y - _moon.y, ship.z - _moon.z]


func _distance_between(a: Array[float], b: Array[float]) -> float:
	return sqrt(pow(a[0] - b[0], 2) + pow(a[1] - b[1], 2) + pow(a[2] - b[2], 2))


func _test_orbit_of_the_moon() -> bool:
	var cradle := _planets[1]
	var start := [_moon.x, _moon.y, _moon.z]
	var speed := sqrt(pow(_moon.vx - cradle.vx, 2) + pow(_moon.vy - cradle.vy, 2) + pow(_moon.vz - cradle.vz, 2))
	_check(absf(speed - sqrt((9.8e10 + 6.4e8) / 6e5)) < 1e-6, "moves at circular orbit speed: %f" % speed)
	Bodies.prepare(_planets, 100.0)
	var predicted := _moon.motion(100.0).duplicate()
	Bodies.advance(_planets, 100.0)
	_check(absf(_moon.x - start[0] - predicted[0]) < 1e-6 and absf(_moon.z - start[2] - predicted[2]) < 1e-6
			and absf(_moon.vx - predicted[3]) < 1e-9, "motion() matches advance()")
	var offset := [_moon.x - cradle.x, _moon.z - cradle.z]
	Bodies.advance(_planets, TAU / _moon.orbit_rate)
	# The sun disturbs it a little.
	var off := Vector2(_moon.x - cradle.x - offset[0], _moon.z - cradle.z - offset[1]).length()
	_check(off < 6000.0, "comes back after a period: %f" % off)
	var apart := _moon.altitude(cradle.x, cradle.y, cradle.z) + _moon.radius
	_check(absf(apart - 6e5) < 9000.0, "at its distance: %f" % apart)
	_check(_moon.influence > 75000.0 and _moon.influence < 80000.0, "influence: %f" % _moon.influence)
	return true


func _test_assist_follows() -> bool:
	var ship := _ship_over_moon(5000.0)
	var before := _offset(ship)
	_fly(ship, 120.0)
	_check(_distance_between(_offset(ship), before) < 0.01,
			"assist hovers over the moving moon: %f" % _distance_between(_offset(ship), before))
	_check(ship.relative_speed(_planets) < 1e-6 and ship.speed > 400.0, "relative speed is zero")
	var data := ship.flight_data(_planets)
	_check(data["planet"] == _moon and data["horizontal"] < 1e-6, "instruments read the moon")
	_fly(ship, 10.0, 1.0)
	_check(absf(ship.relative_speed(_planets) - 100.0) < 1e-6, "top speed is relative too")
	return true


func _test_orbiting_the_moon() -> bool:
	var ship := _ship_over_moon(5000.0)
	var needed := sqrt(1.6 * 4e8 / 25000.0)
	ship.vx += needed
	var low := INF
	var high := -INF
	for i in 20000:  # several orbits, while the moon goes part way round Cradle
		_tick(ship, 0.0, false, 0.0, false, 0.1)
		var altitude := _moon.altitude(ship.x, ship.y, ship.z)
		low = minf(low, altitude)
		high = maxf(high, altitude)
	# Cradle's tide disturbs it a little.
	_check(low > 3500.0 and high < 6500.0, "stays in orbit: %f to %f" % [low, high])
	return true


func _test_landing_and_take_off() -> bool:
	var ship := _ship_over_moon(300.0)
	var seconds := 0.0
	while ship.landed_on == null and seconds < 200.0:
		_tick(ship, 0.0, true, -1.0)
		seconds += DT
	_check(ship.landed_on == _moon and ship.landing_fault == Ship.Fault.NONE, "lands on the moon")
	var spot := _offset(ship)
	_fly(ship, 300.0)
	_check(ship.landed_on == _moon and _distance_between(_offset(ship), spot) < 0.01,
			"and travels with it: %f" % _distance_between(_offset(ship), spot))
	_fly(ship, 3.0, 0.0, true, 1.0)
	_check(ship.landed_on == null and ship.height_above(_moon, _limits) > 10.0, "takes off")
	var raw := _ship_over_moon(0.0 + _limits.ground_clearance)
	_fly(raw, 1.0, 0.0, false)
	_check(raw.landed_on == _moon, "unassisted, resting on the moon counts as landed")
	_fly(raw, 3.0, 0.0, false, 1.0)
	_check(raw.height_above(_moon, _limits) > 10.0, "and 15 m/s^2 lifts off: %f"
			% raw.height_above(_moon, _limits))
	return true


func _test_unassisted_fall() -> bool:
	var ship := _ship_over_moon(1000.0)
	_fly(ship, 5.0, 0.0, false)
	# Moon gravity at 21 km, plus a little of Cradle's tide.
	var expected := 1.6 * pow(20000.0 / 21000.0, 2) * 5.0
	var v := ship.relative_velocity(_planets)
	_check(absf(-v[1] - expected) < 0.1, "falls towards the moon: %f, about %f" % [-v[1], expected])
	return true


func _test_crossing_the_edge() -> bool:
	# Waiting still in space, in the moon's path.
	var ship := Ship.new()
	var ahead := Planet.new("x", _moon.x, _moon.y, _moon.z, _moon.radius, 1.6)
	ahead.orbit(_planets[1], 6e5, _moon.orbit_angle + (_moon.influence + 2000.0) / 6e5)
	ship.x = ahead.x
	ship.y = ahead.y
	ship.z = ahead.z
	ship.match_reference(_planets)
	_check(ship.reference_body(_planets) == _planets[1] and ship.relative_speed(_planets) < 1e-9,
			"starts outside, at rest over Cradle")
	var closest := INF
	for i in roundi(60.0 / DT):
		_tick(ship)
		closest = minf(closest, _moon.altitude(ship.x, ship.y, ship.z))
	_check(ship.reference_body(_planets) == _moon, "the moon takes the ship with it")
	_check(ship.relative_speed(_planets) < 1e-6 and closest > 40000.0,
			"matching speed well clear of it: %f, closest %f" % [ship.relative_speed(_planets), closest])
	return true


func _test_cruise_there() -> bool:
	var ship := Ship.new()
	ship.match_reference(_planets)
	var seconds := 0.0
	while seconds < 300.0 and _moon.altitude(ship.x, ship.y, ship.z) > 2000.0:
		var toward := Vector3(_moon.x - ship.x, _moon.y - ship.y, _moon.z - ship.z).normalized()
		ship.orientation = Quaternion(Vector3.FORWARD, toward)
		_tick(ship, 1.0, true, 0.0, true)
		seconds += DT
	var altitude := _moon.altitude(ship.x, ship.y, ship.z)
	_check(altitude <= 2000.0 and altitude >= 999.0, "cruises to the moon: %f after %f s" % [altitude, seconds])
	_check(seconds < 120.0, "in reasonable time")
	for i in roundi(20.0 / DT):
		_tick(ship)
	_check(ship.relative_speed(_planets) < 1e-6 and _moon.altitude(ship.x, ship.y, ship.z) > 900.0,
			"and stops over it")
	print("to the moon: %.0f s" % seconds)
	return true


func _test_advice() -> bool:
	var ship := _ship_over_moon(10000.0)
	var read := OrbitGuide.read(ship, _moon, _limits.acceleration)
	_check(read["horizontal"] < 1e-6, "speeds relative to the moon")
	ship.vx += read["needed"]
	_check(OrbitGuide.read(ship, _moon, _limits.acceleration)["in_orbit"], "circular orbit is recognised")
	ship.vx += read["needed"] * 0.35  # bound by the moon alone, but would reach too far
	_check(OrbitGuide.read(ship, _moon, _limits.acceleration)["highest"] == INF,
			"a path leaving the moon's influence escapes")
	return true


# The loader reports each bad entry with push_error, so these errors are expected.
func _test_bad_moons() -> bool:
	var path := "user://bad_moons.json"
	var planet := '{"name": "p", "position": [0, 0, 0], "radius": 100, "gravity": 5}'
	var good := '{"name": "m", "parent": "p", "orbit_distance": 500, "orbit_angle": 0, "radius": 5, "gravity": 5}'
	var valid := FileAccess.open(path, FileAccess.WRITE)
	valid.store_string("[%s, %s]" % [planet, good])
	valid.close()
	_check(PlanetList.load_file(path).size() == 2, "accepts a good moon")
	for moon: String in [
			good.replace('"parent": "p"', '"parent": "q"'),
			good.replace('500', '50'),
			good.replace('"orbit_angle": 0, ', ''),
			good.replace('"name": "m", ', ''),
			good.replace('"radius": 5, ', ''),
			# Too little gravity to hold a landed ship, or none.
			good.replace('"gravity": 5', '"gravity": 0.00001'),
			good.replace(', "gravity": 5', ''),
			# A moon of a moon.
			good + ", " + good.replace('"name": "m", "parent": "p"', '"name": "n", "parent": "m"'),
			# Its influence would reach the parent.
			'{"name": "m", "parent": "p", "orbit_distance": 130, "orbit_angle": 0, "radius": 25, "gravity": 50}',
			'5']:
		var file := FileAccess.open(path, FileAccess.WRITE)
		file.store_string("[%s, %s]" % [planet, moon])
		file.close()
		var before := _errors.count
		var expected := 2 if moon.begins_with(good + ", ") else 1
		_check(PlanetList.load_file(path).size() == expected and _errors.count > before, "rejects " + moon)
		_errors.count = before
	# A parent without gravity cannot be orbited.
	var weightless := FileAccess.open(path, FileAccess.WRITE)
	weightless.store_string("[%s, %s]" % [planet.replace(', "gravity": 5', ''), good])
	weightless.close()
	var errors_before := _errors.count
	_check(PlanetList.load_file(path).size() == 1 and _errors.count > errors_before, "rejects a weightless parent")
	_errors.count = errors_before
	DirAccess.remove_absolute(path)
	return true
