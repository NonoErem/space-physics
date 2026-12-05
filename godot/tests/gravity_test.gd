# Tests for gravity, orbits and flight assist.
# Run: godot --headless --path godot --script res://tests/gravity_test.gd
extends SceneTree

const Ship := preload("res://core/ship.gd")
const ShipLimits := preload("res://core/ship_limits.gd")
const Planet := preload("res://core/planet.gd")
const PlanetList := preload("res://core/planet_list.gd")
const ErrorCounter := preload("res://tests/error_counter.gd")

const DT := 1.0 / 60.0

var _failures := 0
var _errors := ErrorCounter.new()
var _limits := ShipLimits.new(100.0, 25.0, 1.0, 1.0, 1.0)


func _initialize() -> void:
	OS.add_logger(_errors)
	_limits.cruise_speed = 50000.0
	_limits.cruise_acceleration = 5000.0
	_limits.min_altitude = 1000.0
	_limits.approach_rate = 0.5
	for test: Callable in [_test_gravity_law, _test_free_fall, _test_circular_orbit,
			_test_coasting_and_thrust, _test_assist_holds_still, _test_assist_recovers,
			_test_weak_engines, _test_floor, _test_cruise_without_assist, _test_flight_data,
			_test_game_data, _test_wind_down_across_nose]:
		if not test.call():
			_check(false, "%s did not finish" % test.get_method())
		if _errors.count > 0:
			break
	_check(_errors.count == 0, "%d engine or script error(s)" % _errors.count)
	print("PASS: gravity tests" if _failures == 0 else "FAIL: %d check(s)" % _failures)
	quit(0 if _failures == 0 else 1)


func _check(passed: bool, what: String) -> void:
	if not passed:
		printerr("FAIL ", what)
		_failures += 1


# A planet of radius 100 km at the origin, and a ship 15 km above it.
func _planet() -> Array[Planet]:
	return [Planet.new("p", 0, 0, 0, 100000.0, 9.8)]


func _ship_above() -> Ship:
	var ship := Ship.new()
	ship.x = 115000.0
	return ship


func _fly(ship: Ship, seconds: float, throttle: float, planets: Array[Planet], assist: bool,
		cruise := false) -> void:
	for i in roundi(seconds / DT):
		ship.step(throttle, 0, 0, 0, _limits, DT, cruise, planets, [], assist)


func _distance(ship: Ship) -> float:
	return sqrt(ship.x * ship.x + ship.y * ship.y + ship.z * ship.z)


func _test_gravity_law() -> bool:
	var ship := Ship.new()
	var planets := _planet()
	ship.x = 100000.0
	_check(absf(ship.gravity(planets)[0] + 9.8) < 1e-9, "surface gravity, toward the centre")
	ship.x = 200000.0
	_check(absf(ship.gravity(planets)[0] + 2.45) < 1e-9, "a quarter at twice the distance")
	ship.x = 50000.0
	_check(absf(ship.gravity(planets)[0] + 4.9) < 1e-9, "half way to the centre")
	ship.x = 0.0
	_check(ship.gravity(planets)[0] == 0.0, "none at the centre")
	var pair: Array[Planet] = [Planet.new("a", -200000.0, 0, 0, 100000.0, 9.8),
			Planet.new("b", 200000.0, 0, 0, 100000.0, 9.8)]
	_check(absf(ship.gravity(pair)[0]) < 1e-12, "two equal pulls cancel")
	return true


func _test_free_fall() -> bool:
	var ship := _ship_above()
	var g := 9.8 * pow(100000.0 / 115000.0, 2)
	_fly(ship, 10.0, 0.0, _planet(), false)
	_check(absf((115000.0 - ship.x) - 0.5 * g * 100.0) < 0.5, "falls g t^2 / 2: %f" % (115000.0 - ship.x))
	# Energy is conserved: v^2 / 2 = mu (1 / r - 1 / r0).
	var expected := sqrt(2.0 * 9.8 * 1e10 * (1.0 / _distance(ship) - 1.0 / 115000.0))
	_check(absf(ship.speed - expected) < 0.01, "gains the right speed: %f, expected %f" % [ship.speed, expected])
	return true


func _test_circular_orbit() -> bool:
	var ship := _ship_above()
	var planets := _planet()
	var orbital: float = ship.flight_data(planets)["orbital"]
	ship.vz = -orbital
	var period := TAU * 115000.0 / orbital
	var lowest := INF
	var highest := 0.0
	var step := 0.1
	for i in roundi(10.0 * period / step):
		ship.step(0, 0, 0, 0, _limits, step, false, planets, [], false)
		lowest = minf(lowest, _distance(ship))
		highest = maxf(highest, _distance(ship))
	_check(lowest > 114990.0 and highest < 115010.0,
			"ten orbits stay circular: %f to %f" % [lowest, highest])
	_check(absf(ship.speed - orbital) < 0.1, "at a steady speed: %f" % ship.speed)
	return true


func _test_coasting_and_thrust() -> bool:
	var ship := Ship.new()
	var empty: Array[Planet] = []
	_fly(ship, 10.0, 1.0, empty, false)
	_check(absf(ship.speed - 250.0) < 1e-6, "thrust has no top speed: %f" % ship.speed)
	ship.step(0, 0, 1, 0, _limits, 1.0, false, empty, [], false)
	_check(ship.vx == 0.0 and absf(ship.vz + 250.0) < 1e-6, "turning does not change velocity")
	_fly(ship, 10.0, 0.0, empty, false)
	_check(absf(ship.speed - 250.0) < 1e-6, "coasts without braking")
	return true


func _test_assist_holds_still() -> bool:
	var ship := _ship_above()
	_fly(ship, 30.0, 0.0, _planet(), true)
	_check(ship.x == 115000.0 and ship.y == 0.0 and ship.z == 0.0, "hovers: %f" % ship.x)
	return true


func _test_assist_recovers() -> bool:
	var ship := Ship.new()
	var empty: Array[Planet] = []
	ship.vx = 500.0  # sideways, as left by unassisted flight
	_fly(ship, 10.0, 0.0, empty, true)
	_check(absf(ship.vx - 250.0) < 1e-6 and not ship.drive_active,
			"drift is removed at engine thrust, not faster: %f" % ship.vx)
	_fly(ship, 11.0, 0.0, empty, true)
	_check(ship.speed == 0.0, "until stopped: %f" % ship.speed)

	var backwards := Ship.new()
	backwards.vz = 200.0  # moving tail first
	_fly(backwards, 4.0, 0.0, empty, true)
	_check(absf(backwards.vz - 100.0) < 1e-6, "brakes backwards movement too: %f" % backwards.vz)
	return true


func _test_weak_engines() -> bool:
	var weak := ShipLimits.new(100.0, 5.0)
	var ship := _ship_above()
	ship.step(0, 0, 0, 0, weak, 1.0, false, _planet(), [], true)
	_check(ship.vx < -2.0 and ship.x < 115000.0, "sinks when gravity beats the engines")
	return true


func _test_floor() -> bool:
	var planets := _planet()
	var ship := _ship_above()
	_fly(ship, 120.0, 0.0, planets, false)
	_check(absf(_distance(ship) - 100000.0) < 0.01, "a fall stops at the ground: %f" % _distance(ship))
	_check(ship.speed == 0.0, "and stays stopped: %f" % ship.speed)
	# Nose away from the planet (+X).
	ship.orientation = Quaternion(Vector3.FORWARD, Vector3.RIGHT)
	_fly(ship, 5.0, 1.0, planets, false)
	_check(_distance(ship) > 100100.0, "thrust lifts off again: %f" % _distance(ship))
	return true


func _test_cruise_without_assist() -> bool:
	var planets := _planet()
	var ship := _ship_above()
	ship.orientation = Quaternion(Vector3.FORWARD, Vector3.RIGHT)
	_fly(ship, 2.0, 1.0, planets, false, true)
	_check(ship.drive_active and ship.vx > 100.0 and absf(ship.vy) < 1e-6 * ship.vx and absf(ship.vz) < 1e-6 * ship.vx,
			"cruise goes straight, ignoring gravity and assist")
	_fly(ship, 8.0, 0.0, planets, false)
	_check(not ship.drive_active and ship.speed <= 100.0 + 1e-6, "winds down to normal speed: %f" % ship.speed)
	var before := ship.vx
	_fly(ship, 1.0, 0.0, planets, false)
	_check(ship.vx < before - 1.0, "then gravity takes over")
	return true


func _test_flight_data() -> bool:
	var ship := _ship_above()
	ship.vx = 3.0
	ship.vz = 4.0
	var data := ship.flight_data(_planet())
	_check(absf(data["vertical"] - 3.0) < 1e-9 and absf(data["horizontal"] - 4.0) < 1e-9,
			"splits speed into vertical and horizontal")
	_check(absf(data["orbital"] - sqrt(9.8 * 1e10 / 115000.0)) < 1e-6, "orbital speed")
	var empty: Array[Planet] = []
	_check(ship.flight_data(empty).is_empty(), "no data without planets")
	return true


func _test_game_data() -> bool:
	var planets := PlanetList.load_file("res://data/planets.json")
	_check(planets.size() == 4, "the sun, both planets and the moon load")
	for planet in planets.slice(1):  # not the sun: only cruise gets away from it
		_check(planet.surface_gravity > 0.0 and planet.surface_gravity < _limits.acceleration,
				"%s pulls, but the ship can escape" % planet.name)
	return true


func _test_wind_down_across_nose() -> bool:
	var ship := Ship.new()
	ship.vx = 900.0  # across the nose
	var empty: Array[Planet] = []
	ship.step(0, 0, 0, 0, _limits, DT, true, empty, [], false)
	_fly(ship, 0.5, 0.0, empty, false)
	_check(not ship.drive_active and ship.speed <= 100.0 + 1e-6,
			"cruise winds down quickly whichever way the nose points: %f" % ship.speed)
	return true
