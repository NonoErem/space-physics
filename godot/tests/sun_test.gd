# Tests for the sun and bodies that orbit bodies: sun, planet, moon, station.
# Run: godot --headless --path godot --script res://tests/sun_test.gd
extends SceneTree

const Bodies := preload("res://core/bodies.gd")
const Ship := preload("res://core/ship.gd")
const ShipLimits := preload("res://core/ship_limits.gd")
const Planet := preload("res://core/planet.gd")
const PlanetList := preload("res://core/planet_list.gd")
const Station := preload("res://core/station.gd")
const StationList := preload("res://core/station_list.gd")
const ErrorCounter := preload("res://tests/error_counter.gd")

const DT := 1.0 / 60.0

var _failures := 0
var _errors := ErrorCounter.new()
var _limits := ShipLimits.new(100.0, 25.0, 1.2, 0.8, 2.0)
var _planets: Array[Planet] = []
var _stations: Array[Station] = []
var _sun: Planet
var _cradle: Planet
var _ember: Planet
var _thimble: Planet


func _initialize() -> void:
	OS.add_logger(_errors)
	_limits.ground_clearance = 4.0
	_limits.lift_speed = 20.0
	_limits.lift_acceleration = 15.0
	_limits.descent_rate = 0.25
	_limits.level_altitude = 100.0
	for test: Callable in [_test_layout, _test_nested_motion, _test_tilted_orbit, _test_frames,
			_test_hovering_and_landing, _test_orbit_survives_the_sun, _test_station,
			_test_open_space, _test_falling_into_the_sun, _test_bad_data]:
		_reset()
		if not test.call():
			_check(false, "%s did not finish" % test.get_method())
		if _errors.count > 0 or _errors.script_count > 0:
			break
	_check(_errors.count == 0 and _errors.script_count == 0,
			"%d engine error(s), %d script error(s)" % [_errors.count, _errors.script_count])
	print("PASS: sun tests" if _failures == 0 else "FAIL: %d check(s)" % _failures)
	quit(0 if _failures == 0 else 1)


func _reset() -> void:
	_planets = PlanetList.load_file("res://data/planets.json")
	_sun = _planets[0]
	_cradle = _planets[1]
	_ember = _planets[2]
	_thimble = _planets[3]
	_stations = StationList.load_file("res://data/stations.json", _planets)


func _check(passed: bool, what: String) -> void:
	if not passed:
		printerr("FAIL ", what)
		_failures += 1


func _advance(dt: float) -> void:
	Bodies.advance(_planets, dt)


# One frame, in the order the game uses.
func _tick(ship: Ship, assist := true, lift := 0.0, dt := DT) -> void:
	ship.step(0, 0, 0, 0, _limits, dt, false, _planets, _stations, assist, lift)
	_advance(dt)


# A level ship above a body's +Y side, moving with it.
func _ship_over(body: Planet, altitude: float) -> Ship:
	var ship := Ship.new()
	ship.x = body.x
	ship.y = body.y + body.radius + altitude
	ship.z = body.z
	ship.vx = body.vx
	ship.vy = body.vy
	ship.vz = body.vz
	return ship


# From a body's centre, in coordinates that turn with it.
func _offset(ship: Ship, body: Planet) -> Array[float]:
	var own := body.turned(ship.x - body.x, ship.y - body.y, ship.z - body.z, -body.spin_angle)
	return [own[0], own[1], own[2]]


func _apart(a: Array[float], b: Array[float]) -> float:
	return sqrt(pow(a[0] - b[0], 2) + pow(a[1] - b[1], 2) + pow(a[2] - b[2], 2))


func _distance(a: Planet, b: Planet) -> float:
	return a.altitude(b.x, b.y, b.z) + a.radius


func _test_layout() -> bool:
	_check(_sun.parent == null and _cradle.parent == _sun and _ember.parent == _sun
			and _thimble.parent == _cradle, "sun, then planets, then the moon")
	# The start of the game is unchanged: 15 km above Cradle.
	_check(absf(_cradle.x) < 5.0 and absf(_cradle.y + 115000.0) < 5.0 and absf(_cradle.z) < 5.0,
			"Cradle starts below the ship: %f %f %f" % [_cradle.x, _cradle.y, _cradle.z])
	var up := (_sun.y - _cradle.y) / _distance(_sun, _cradle)
	_check(up > 0.4, "the sun is well up at the start: %f" % up)
	# Cradle and its moon go round the sun together.
	var share := _thimble.mu() / (_cradle.mu() + _thimble.mu())
	var speed := Vector3(lerpf(_cradle.vx, _thimble.vx, share) - _sun.vx, lerpf(_cradle.vy, _thimble.vy, share) - _sun.vy,
			lerpf(_cradle.vz, _thimble.vz, share) - _sun.vz).length()
	_check(absf(speed - sqrt((9.8e13 + 9.8e10) / 3e7)) < 1e-3, "Cradle moves at orbit speed: %f" % speed)
	_check(_cradle.influence > 2.0e6 and _distance(_cradle, _thimble) + _thimble.influence < _cradle.influence,
			"the moon is well inside Cradle's influence: %f" % _cradle.influence)
	var between := _distance(_cradle, _ember)
	_check(between > 2.0e7 and between < 4.0e7, "Ember starts %f away" % between)
	return true


func _test_nested_motion() -> bool:
	Bodies.prepare(_planets, 50.0)
	var predicted := _thimble.motion(50.0).duplicate()
	var start := [_thimble.x, _thimble.y, _thimble.z]
	_advance(50.0)
	_check(absf(_thimble.x - start[0] - predicted[0]) < 1e-3 and absf(_thimble.y - start[1] - predicted[1]) < 1e-3
			and absf(_thimble.z - start[2] - predicted[2]) < 1e-3
			and absf(_thimble.vx - predicted[3]) < 1e-6 and absf(_thimble.vy - predicted[4]) < 1e-6
			and absf(_thimble.vz - predicted[5]) < 1e-6, "motion() matches advance()")
	# Cradle itself wobbles about the middle it shares with its moon.
	_check(absf(_distance(_cradle, _thimble) - 6e5) < 10.0 and absf(_distance(_sun, _cradle) - 3e7) < 4000.0,
			"each stays near its distance: %f %f" % [_distance(_cradle, _thimble), _distance(_sun, _cradle)])
	_check(absf(_sun.x - 10260604.299770) < 100.0, "the sun hardly moves")
	return true


func _test_tilted_orbit() -> bool:
	# Velocity is the rate of change of position, and the pull points at the sun.
	var before := [_cradle.x, _cradle.y, _cradle.z]
	var v := [_cradle.vx, _cradle.vy, _cradle.vz]
	var here := Ship.new()
	here.x = _cradle.x
	here.y = _cradle.y
	here.z = _cradle.z
	var sun_only: Array[Planet] = [_sun]
	var a := here.gravity(sun_only)
	_advance(1.0)
	_check(absf(_cradle.x - before[0] - v[0] - 0.5 * a[0]) < 0.01
			and absf(_cradle.y - before[1] - v[1] - 0.5 * a[1]) < 0.01
			and absf(_cradle.z - before[2] - v[2] - 0.5 * a[2]) < 0.01, "position follows velocity")
	var pull := sqrt(a[0] * a[0] + a[1] * a[1] + a[2] * a[2])
	_check(absf(pull - 9.8e13 / 9e14) < 1e-6, "and the sun's gravity there is what turns it: %f" % pull)
	return true


func _test_frames() -> bool:
	_check(_ship_over(_cradle, 15000.0).reference_body(_planets) == _cradle, "near Cradle")
	_check(_ship_over(_thimble, 5000.0).reference_body(_planets) == _thimble, "the moon wins inside Cradle's")
	_check(_ship_over(_ember, 5000.0).reference_body(_planets) == _ember, "near Ember")
	_check(_ship_over(_cradle, 5e6).reference_body(_planets) == null, "open space")
	var data := _ship_over(_cradle, 5e6).flight_data(_planets)
	_check(data["planet"] == _sun, "where the sun pulls hardest")
	return true


func _test_hovering_and_landing() -> bool:
	for body: Planet in [_cradle, _ember]:
		var ship := _ship_over(body, 5000.0)
		ship.match_reference(_planets)
		var before := _offset(ship, body)
		for i in 3600:
			_tick(ship)
		_check(_apart(_offset(ship, body), before) < 0.01,
				"assist hovers over %s: %f" % [body.name, _apart(_offset(ship, body), before)])
		_check(ship.speed > 1000.0 and ship.relative_speed(_planets) < 1e-6, "while both move")
		ship = _ship_over(body, 4.0)
		ship.match_reference(_planets)
		for i in 600:
			_tick(ship)
		before = _offset(ship, body)
		for i in 3600:
			_tick(ship)
		_check(ship.landed_on == body and _apart(_offset(ship, body), before) < 0.01, "stays landed on %s" % body.name)
	return true


func _test_orbit_survives_the_sun() -> bool:
	var ship := _ship_over(_cradle, 15000.0)
	ship.vz += sqrt(9.8 * 1e10 / 115000.0)
	var low := INF
	var high := -INF
	for i in 36000:  # an hour
		_tick(ship, false, 0.0, 0.1)
		var altitude := _cradle.altitude(ship.x, ship.y, ship.z)
		low = minf(low, altitude)
		high = maxf(high, altitude)
	_check(low > 14500.0 and high < 15500.0, "orbits Cradle as it goes round: %f to %f" % [low, high])
	return true


func _test_station() -> bool:
	var station := _stations[0]
	_check(station.body == _ember, "the station belongs to Ember")
	var offset := [station.x - _ember.x, station.y - _ember.y, station.z - _ember.z]
	var ship := _ship_over(_ember, 0.0)
	ship.x = station.x
	ship.y = station.y
	ship.z = station.z + 300.0
	_check(ship.dockable_station(_stations) == station, "docks at rest beside it, whatever Ember does")
	ship.vx += 30.0
	_check(ship.dockable_station(_stations) == null, "not while passing it")
	ship.vx -= 30.0
	_check(ship.dock(_stations), "docks")
	for i in 3600:
		_tick(ship)
	_check(absf(station.x - _ember.x - offset[0]) < 1e-6 and absf(station.y - _ember.y - offset[1]) < 1e-6
			and absf(station.z - _ember.z - offset[2]) < 1e-6, "the station travels with Ember")
	_check(absf(station.distance(ship.x, ship.y, ship.z) - 300.0) < 0.01,
			"and the docked ship with it: %f" % station.distance(ship.x, ship.y, ship.z))
	ship.undock()
	for i in 600:
		_tick(ship)
	_check(absf(station.distance(ship.x, ship.y, ship.z) - 300.0) < 0.01, "and stays beside it after undocking")
	return true


func _test_open_space() -> bool:
	var ship := _ship_over(_cradle, 5e6)
	ship.match_reference(_planets)
	_check(ship.speed == 0.0, "at rest in open space is at rest by the sun")
	var before := [ship.x, ship.y, ship.z]
	for i in 600:
		_tick(ship)
	_check(ship.x == before[0] and ship.y == before[1] and ship.z == before[2], "assist holds it there")
	return true


func _test_falling_into_the_sun() -> bool:
	_limits.cruise_speed = 500000.0
	_limits.cruise_acceleration = 50000.0
	_limits.min_altitude = 1000.0
	_limits.approach_rate = 0.5
	var ship := _ship_over(_sun, 1000.0)
	for i in 600:
		_tick(ship, false)
	_check(absf(_sun.altitude(ship.x, ship.y, ship.z)) < 5.0 and ship.landed_on == null,
			"stops on the sun without landing: %f" % _sun.altitude(ship.x, ship.y, ship.z))
	for i in 3600:  # a minute of cruise, raising the nose first
		ship.step(1, 1.0 if i < 60 else 0.0, 0, 0, _limits, DT, true, _planets, _stations)
		_advance(DT)
	# Past the point where the engines can hold their own again.
	_check(_sun.altitude(ship.x, ship.y, ship.z) > 1.5e6,
			"cruise gets away: %f" % _sun.altitude(ship.x, ship.y, ship.z))
	return true


# The loaders report each bad entry with push_error, so these errors are expected.
func _test_bad_data() -> bool:
	var path := "user://bad_sun.json"
	var sun := '{"name": "s", "position": [0, 0, 0], "radius": 1000, "gravity": 100}'
	var planet := '{"name": "p", "parent": "s", "orbit_distance": 100000, "orbit_angle": 0, "radius": 100, "gravity": 10}'
	var moon := '{"name": "m", "parent": "p", "orbit_distance": 600, "orbit_angle": 0, "radius": 10, "gravity": 5}'
	_write(path, "[%s, %s, %s]" % [sun, planet, moon])
	_check(PlanetList.load_file(path).size() == 3, "accepts a good system")
	var stretched := planet.replace('"radius": 100,', '"radius": 100, "eccentricity": 0.2, "periapsis_angle": 90,')
	_write(path, "[%s, %s]" % [sun, stretched])
	var loaded := PlanetList.load_file(path)
	_check(loaded.size() == 2 and loaded[1].eccentricity == 0.2
			and is_equal_approx(loaded[1].periapsis_angle, PI / 2.0), "accepts a stretched orbit")
	var with_stretch := func(body: String, value: String) -> String:
		return body.replace('"orbit_angle": 0,', '"orbit_angle": 0, "eccentricity": %s,' % value)
	for bad: Array in [
			[planet.replace('"radius": 100,', '"radius": 100, "orbit_tilt": "1",'), 1],
			[planet + ", " + moon.replace("600", "7000"), 2],  # beyond its parent's influence
			[planet.replace('"parent": "s"', '"parent": "q"'), 1],
			[planet.replace('"gravity": 10', '"gravity": 0.00001'), 1],
			[with_stretch.call(planet, "-0.1"), 1],
			[with_stretch.call(planet, "0.96"), 1],
			[with_stretch.call(planet, '"0.1"'), 1],
			[planet.replace('"orbit_angle": 0,', '"orbit_angle": 0, "periapsis_angle": "1",'), 1],
			# Its near end reaches the sun.
			[with_stretch.call(planet.replace("100000", "21000").replace('"radius": 100, "gravity": 10',
					'"radius": 10, "gravity": 1000'), "0.95"), 1],
			# Its far end leaves its parent's influence.
			[planet + ", " + with_stretch.call(moon.replace("600", "4000"), "0.8"), 2],
			# Its far end reaches a sibling.
			[with_stretch.call(planet, "0.4") + ", "
					+ planet.replace('"name": "p"', '"name": "r"').replace("100000", "150000"), 2],
			[planet + ", " + planet.replace('"name": "p"', '"name": "r"').replace("100000", "101000"), 2]]:
		_write(path, "[%s, %s]" % [sun, bad[0]])
		var before := _errors.count
		_check(PlanetList.load_file(path).size() == bad[1] and _errors.count > before, "rejects " + bad[0])
		_errors.count = before
	var planets := PlanetList.load_file("res://data/planets.json")
	for station: String in ['{"name": "a", "body": "Nowhere", "offset": [1, 2, 3]}',
			'{"name": "a", "body": "Ember", "position": [1, 2, 3]}',
			'{"name": "a", "body": "Ember", "offset": [1, 2, 3]}',
			'{"name": "a", "body": "Ember", "offset": [9000000, 0, 0]}',
			'{"name": "a", "body": "Ember", "offset": [90000, 0, 0]}']:  # in its turning zone
		_write(path, "[%s]" % station)
		var before := _errors.count
		_check(StationList.load_file(path, planets).is_empty() and _errors.count > before, "rejects " + station)
		_errors.count = before
	DirAccess.remove_absolute(path)
	return true


func _write(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()
