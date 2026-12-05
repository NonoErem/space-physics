# Tests for the flight model.
# Run: godot --headless --path godot --script res://tests/flight_test.gd
extends SceneTree

const Ship := preload("res://core/ship.gd")
const ShipLimits := preload("res://core/ship_limits.gd")
const ErrorCounter := preload("res://tests/error_counter.gd")

const QUARTER_TURN := PI / 2.0
const HUGE := 1.79769e308
# Orientations are single precision, so directions are less exact than speeds.
const DIRECTION_TOLERANCE := 1e-5

var _failures := 0
var _errors := ErrorCounter.new()
# Top speed 100 m/s, 10 m/s^2, and a quarter turn per second on every axis.
var _limits := ShipLimits.new(100.0, 10.0, QUARTER_TURN, QUARTER_TURN, QUARTER_TURN)


func _initialize() -> void:
	OS.add_logger(_errors)
	for test: Callable in [_test_speed, _test_turning, _test_velocity_follows_nose,
			_test_turning_path, _test_bad_input, _test_bad_dt, _test_huge_values,
			_test_no_acceleration, _test_braking_never_negative, _test_orientation_stays_unit,
			_test_large_turn_rate, _test_far_from_origin]:
		if not test.call():
			_fail("%s did not finish" % test.get_method())
		# Stop at the first error: looping tests would log it thousands of times.
		if _errors.count > 0:
			break
	if _errors.count > 0:
		_fail("%d engine or script error(s), see above" % _errors.count)
	print("PASS: flight tests" if _failures == 0 else "FAIL: %d check(s)" % _failures)
	quit(0 if _failures == 0 else 1)


func _fail(what: String) -> void:
	printerr("FAIL ", what)
	_failures += 1


func _near(actual: float, expected: float, what: String, tolerance := 1e-9) -> void:
	# Written with "not <=" so that a NaN result counts as a failure.
	if not (absf(actual - expected) <= tolerance):
		_fail("%s: got %.12f, expected %.12f" % [what, actual, expected])


func _direction(ship: Ship, local: Vector3, expected: Vector3, what: String) -> void:
	var actual := ship.orientation * local
	_near(actual.x, expected.x, what, DIRECTION_TOLERANCE)
	_near(actual.y, expected.y, what, DIRECTION_TOLERANCE)
	_near(actual.z, expected.z, what, DIRECTION_TOLERANCE)


func _test_speed() -> bool:
	var ship := Ship.new()
	ship.step(0.5, 0, 0, 0, _limits, 2.0)
	_near(ship.speed, 20.0, "speeds up at the acceleration limit")
	_near(ship.z, -20.0, "moves forward while speeding up")

	# Reaches 50 m/s after 3 s (105 m), then holds it for 1 s (50 m).
	ship.step(0.5, 0, 0, 0, _limits, 4.0)
	_near(ship.speed, 50.0, "stops at the target speed")
	_near(ship.z, -175.0, "distance across the end of the ramp")

	# Brakes to 0 in 5 s (125 m).
	ship.step(0, 0, 0, 0, _limits, 8.0)
	_near(ship.speed, 0.0, "zero throttle stops the ship")
	_near(ship.z, -300.0, "braking distance")
	_near(ship.x, 0.0, "straight flight (x)")
	_near(ship.y, 0.0, "straight flight (y)")
	return true


func _test_turning() -> bool:
	var pitched := Ship.new()
	pitched.step(0, 1, 0, 0, _limits, 1.0)
	_direction(pitched, Vector3.FORWARD, Vector3.UP, "positive pitch raises the nose")

	var yawed := Ship.new()
	yawed.step(0, 0, 1, 0, _limits, 1.0)
	_direction(yawed, Vector3.FORWARD, Vector3.RIGHT, "positive yaw turns right")

	var rolled := Ship.new()
	rolled.step(0, 0, 0, 1, _limits, 1.0)
	_direction(rolled, Vector3.RIGHT, Vector3.DOWN, "positive roll drops the right wing")

	# Controls act relative to the ship: after rolling right, "up" is world right.
	rolled.step(0, 1, 0, 0, _limits, 1.0)
	_direction(rolled, Vector3.FORWARD, Vector3.RIGHT, "pitch is relative to the ship")
	return true


func _test_velocity_follows_nose() -> bool:
	var ship := Ship.new()
	ship.speed = 100.0
	ship.step(1, 0, 1, 0, _limits, 1.0)
	var before_x := ship.x
	var before_z := ship.z
	ship.step(1, 0, 0, 0, _limits, 1.0)
	_near(ship.x - before_x, 100.0, "no sideways drift (x)", 1e-3)
	_near(ship.z - before_z, 0.0, "no sideways drift (z)", 1e-3)
	return true


func _test_turning_path() -> bool:
	# A quarter circle at 100 m/s: radius = speed / turn rate.
	var ship := Ship.new()
	ship.speed = 100.0
	for i in 60:
		ship.step(1, 0, 1, 0, _limits, 1.0 / 60.0)
	var radius := 100.0 / QUARTER_TURN
	_near(ship.x, radius, "turn path x", 0.01)
	_near(ship.z, -radius, "turn path z", 0.01)
	return true


func _test_bad_input() -> bool:
	var ship := Ship.new()
	ship.step(5.0, 0, 0, 0, _limits, 20.0)
	_near(ship.speed, 100.0, "throttle is clamped to 1")
	ship.step(-5.0, 0, 0, 0, _limits, 20.0)
	_near(ship.speed, 0.0, "negative throttle does not reverse")
	ship.step(NAN, NAN, NAN, NAN, _limits, 1.0)
	_near(ship.speed, 0.0, "NaN throttle counts as 0")
	_direction(ship, Vector3.FORWARD, Vector3.FORWARD, "NaN steering counts as 0")
	ship.step(0, 9.0, 0, 0, _limits, 1.0)
	_direction(ship, Vector3.FORWARD, Vector3.UP, "steering is clamped")

	var stuck := Ship.new()
	stuck.step(1, 1, 1, 1, ShipLimits.new(NAN, -1.0, INF, -1.0, NAN), 1.0)
	_near(stuck.speed, 0.0, "invalid limits count as 0 (speed)")
	_direction(stuck, Vector3.FORWARD, Vector3.FORWARD, "invalid limits count as 0 (turning)")
	return true


func _test_bad_dt() -> bool:
	var ship := Ship.new()
	ship.speed = 50.0
	for dt: float in [0.0, -1.0, NAN, INF]:
		ship.step(1, 1, 1, 1, _limits, dt)
	_near(ship.speed, 50.0, "invalid dt is ignored (speed)")
	_near(absf(ship.x) + absf(ship.y) + absf(ship.z), 0.0, "invalid dt is ignored (position)")
	_direction(ship, Vector3.FORWARD, Vector3.FORWARD, "invalid dt is ignored (orientation)")
	return true


func _finite(ship: Ship, what: String) -> void:
	if not (is_finite(ship.x) and is_finite(ship.y) and is_finite(ship.z)
			and ship.orientation.is_finite()):
		_fail("%s: state is not finite" % what)


func _test_huge_values() -> bool:
	var long_step := Ship.new()
	long_step.step(1, 1, 1, 1, _limits, 1e308)
	_finite(long_step, "huge dt")

	var huge := ShipLimits.new(HUGE, HUGE, HUGE, HUGE, HUGE)
	var fast := Ship.new()
	for i in 3:
		fast.step(1, 1, 1, 1, huge, 2.0)
	_finite(fast, "huge limits")
	return true


func _test_no_acceleration() -> bool:
	var ship := Ship.new()
	ship.speed = 50.0
	ship.step(0, 0, 0, 0, ShipLimits.new(100.0), 2.0)
	_near(ship.speed, 50.0, "no acceleration holds the speed")
	_near(ship.z, -100.0, "no acceleration keeps moving")
	return true


func _test_braking_never_negative() -> bool:
	for i in range(1, 1001):
		var dt := i * 0.001
		var ship := Ship.new()
		ship.speed = 10.0 * dt  # exactly one step of braking, before rounding
		ship.step(0, 0, 0, 0, _limits, dt)
		if ship.speed < 0.0:
			_fail("braking went below zero at dt %f" % dt)
			break
	return true


func _test_orientation_stays_unit() -> bool:
	var ship := Ship.new()
	for i in 100000:
		ship.step(0, 0.3, -0.7, 1.0, _limits, 1.0 / 60.0)
	_near(ship.orientation.length_squared(), 1.0, "orientation stays unit", 1e-6)
	return true


func _test_large_turn_rate() -> bool:
	# Squaring this rate would overflow. The ship must still turn.
	var ship := Ship.new()
	ship.step(0, 1, 0, 0, ShipLimits.new(0.0, 0.0, 1e200), 1e-200)
	_direction(ship, Vector3.FORWARD, Vector3(0, sin(1.0), -cos(1.0)), "very large turn rate")
	return true


func _test_far_from_origin() -> bool:
	# Fails if positions are ever stored in single precision.
	var ship := Ship.new()
	ship.z = -1.0e12
	ship.speed = 100.0
	ship.step(1, 0, 0, 0, _limits, 1.0 / 60.0)
	_near(ship.z + 1.0e12, -100.0 / 60.0, "small moves are kept far from the origin", 1e-3)
	return true
