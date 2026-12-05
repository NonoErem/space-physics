# Turning with inertia. Run headless:
# godot --headless --path godot --script res://tests/rotation_test.gd
extends SceneTree

const Ship := preload("res://core/ship.gd")
const ShipLimits := preload("res://core/ship_limits.gd")
const Planet := preload("res://core/planet.gd")
const Station := preload("res://core/station.gd")
const ErrorCounter := preload("res://tests/error_counter.gd")

const DT := 1.0 / 60.0

var _failures := 0
var _errors := ErrorCounter.new()
var _limits: ShipLimits


func _initialize() -> void:
	OS.add_logger(_errors)
	for test: Callable in [_test_assisted, _test_free, _test_stop_key, _test_partial_steering,
			_test_switching_assist_on, _test_cruise, _test_instant, _test_step_size,
			_test_landed, _test_arrival, _test_levelling, _test_docked]:
		_limits = ShipLimits.new(100.0, 25.0, 1.0, 0.8, 2.0)
		_limits.pitch_acceleration = 2.0
		_limits.yaw_acceleration = 1.6
		_limits.roll_acceleration = 4.0
		_limits.cruise_speed = 5000.0
		_limits.cruise_acceleration = 500.0
		_limits.cruise_turn_factor = 0.5
		_limits.ground_clearance = 4.0
		_limits.level_altitude = 100.0
		_limits.lift_speed = 20.0
		_limits.lift_acceleration = 15.0
		if not test.call():
			_check(false, "%s did not finish" % test.get_method())
		if _errors.count > 0 or _errors.script_count > 0:
			break
	_check(_errors.count == 0 and _errors.script_count == 0,
			"%d engine error(s), %d script error(s)" % [_errors.count, _errors.script_count])
	print("OK" if _failures == 0 else "FAIL: %d check(s)" % _failures)
	quit(0 if _failures == 0 else 1)


func _check(passed: bool, what: String) -> void:
	if not passed:
		_failures += 1
		print("FAIL ", what)


func _fly(ship: Ship, seconds: float, pitch := 0.0, assist := true, stop := false,
		cruise := false, dt := DT) -> void:
	var none: Array[Planet] = []
	var docks: Array[Station] = []
	for i in roundi(seconds / dt):
		ship.step(0, pitch, 0, 0, _limits, dt, cruise, none, docks, assist, 0.0, stop)


# How far the nose is above where it started.
func _nose(ship: Ship) -> float:
	var forward := ship.orientation * Vector3.FORWARD
	return atan2(forward.y, -forward.z)


func _near(a: float, b: float, margin := 1e-3) -> bool:
	return absf(a - b) < margin


func _test_assisted() -> bool:
	var ship := Ship.new()
	_fly(ship, 0.25, 1.0)
	_check(_near(ship.turn_x, 0.5), "turning builds up: %f" % ship.turn_x)
	_check(_near(_nose(ship), 0.0625), "turned half of rate times time: %f" % _nose(ship))
	_fly(ship, 0.5, 1.0)
	_check(_near(ship.turn_x, 1.0), "and stops at the top rate")
	var before := _nose(ship)
	_fly(ship, 1.0)
	_check(ship.turn_x == 0.0, "released, it stops")
	_check(_near(_nose(ship) - before, 0.25), "after carrying on: %f" % (_nose(ship) - before))
	return true


func _test_free() -> bool:
	var ship := Ship.new()
	_fly(ship, 0.25, 1.0, false)
	_fly(ship, 1.0, 0.0, false)
	_check(_near(ship.turn_x, 0.5), "released, it keeps turning: %f" % ship.turn_x)
	_check(_near(_nose(ship), 0.0625 + 0.5), "and the nose keeps going: %f" % _nose(ship))
	_fly(ship, 3.0, 1.0, false)
	_check(_near(ship.turn_x, 1.0), "never faster than the top rate: %f" % ship.turn_x)
	_fly(ship, 0.5, -1.0, false)
	_check(_near(ship.turn_x, 0.0), "pushing back stops it: %f" % ship.turn_x)
	return true


func _test_stop_key() -> bool:
	var ship := Ship.new()
	ship.turn_x = 0.7
	ship.turn_y = -0.5
	ship.turn_z = 1.5
	_check(_near(ship.turn_speed(), sqrt(0.49 + 0.25 + 2.25)), "turn speed")
	_fly(ship, 0.25, 0.0, false, true)
	_check(_near(ship.turn_x, 0.2), "the stop key brakes at the same rate: %f" % ship.turn_x)
	_fly(ship, 1.0, 1.0, false, true)
	_check(ship.turn_speed() == 0.0, "the stop key ends all turning, whatever the steering")
	return true


func _test_partial_steering() -> bool:
	var ship := Ship.new()
	_fly(ship, 0.25, 0.5, false)
	_check(_near(ship.turn_x, 0.25), "a light push changes the rate slowly: %f" % ship.turn_x)
	ship = Ship.new()
	_fly(ship, 1.0, 0.5)
	_check(_near(ship.turn_x, 0.5), "assisted, it asks for half the top rate")
	return true


func _test_switching_assist_on() -> bool:
	var ship := Ship.new()
	ship.turn_x = 1.0
	_fly(ship, 0.25)
	_check(_near(ship.turn_x, 0.5), "assist brakes the turn, not instantly: %f" % ship.turn_x)
	_fly(ship, 0.5)
	_check(ship.turn_x == 0.0, "until it stops")
	return true


func _test_cruise() -> bool:
	var ship := Ship.new()
	ship.turn_x = 1.0
	ship.vz = -5000.0  # well above normal top speed
	_fly(ship, 1.0, 0.0, false, false, true)
	_check(ship.turn_x == 0.0, "cruise stops turning even with assist off")
	_fly(ship, 3.0, 0.0, false, false, true)
	_fly(ship, 2.0, 1.0, false, false, true)
	_check(_near(ship.turn_x, 0.5), "and turns more gently at speed: %f" % ship.turn_x)
	return true


func _test_instant() -> bool:
	_limits.pitch_acceleration = 0.0
	var ship := Ship.new()
	_fly(ship, DT, 1.0, false)
	_check(_near(ship.turn_x, 1.0), "without an acceleration, turning starts at once")
	_fly(ship, DT, 0.0, false)
	_check(ship.turn_x == 0.0, "and stops at once")
	return true


func _test_step_size() -> bool:
	var fine := Ship.new()
	var coarse := Ship.new()
	for ship: Ship in [fine, coarse]:
		var dt := DT if ship == fine else 0.3
		_fly(ship, 0.9, 1.0, true, false, false, dt)
		_fly(ship, 0.9, 0.0, true, false, false, dt)
	_check(_near(_nose(fine), _nose(coarse), 1e-4),
			"the step size does not matter: %f, %f" % [_nose(fine), _nose(coarse)])
	_check(_near(_nose(fine), 0.9, 1e-4), "full turn: %f" % _nose(fine))
	return true


func _on_planet(height: float) -> Array:
	var planets: Array[Planet] = [Planet.new("p", 0, 0, 0, 100000.0, 9.8)]
	var ship := Ship.new()
	ship.y = 100000.0 + height
	return [ship, planets]


func _test_landed() -> bool:
	var made := _on_planet(4.0)
	var ship: Ship = made[0]
	var planets: Array[Planet] = made[1]
	var docks: Array[Station] = []
	ship.step(0, 0, 0, 0, _limits, DT, false, planets)
	_check(ship.landed_on != null, "landed")
	ship.turn_y = 0.5
	ship.step(0, 1, 1, 1, _limits, DT, false, planets, docks, false)
	_check(ship.landed_on != null and ship.turn_speed() == 0.0, "a landed ship does not turn")
	return true


func _test_arrival() -> bool:
	var made := _on_planet(4.5)
	var ship: Ship = made[0]
	var planets: Array[Planet] = made[1]
	var docks: Array[Station] = []
	ship.vy = -30.0
	ship.turn_y = 0.5
	ship.orientation = Quaternion(Vector3.FORWARD, 0.5)  # so that it cannot settle
	for i in 5:
		ship.step(0, 0, 0, 0, _limits, DT, false, planets, docks, false)
	_check(ship.landing_fault == Ship.Fault.TOO_FAST and ship.landed_on == null, "a hard landing")
	_check(ship.turn_speed() == 0.0, "which stops the turning")
	# A ship resting tilted can still be turned level.
	ship.orientation = Quaternion(Vector3.FORWARD, 0.5)
	ship.landing_fault = Ship.Fault.TILTED
	var tilt := ship.tilt(planets[0])
	for i in 30:
		ship.step(0, 0, 0, -1, _limits, DT, false, planets, docks, false)
	_check(absf(ship.tilt(planets[0]) - tilt) > 0.2, "a tilted ship turns on the ground")
	return true


# Assist levels the ship near the ground only once it has stopped turning.
func _test_levelling() -> bool:
	var made := _on_planet(50.0)
	var ship: Ship = made[0]
	var planets: Array[Planet] = made[1]
	var free := Ship.new()  # the same turn, with nothing to level to
	for each: Ship in [ship, free]:
		each.orientation = Quaternion(Vector3.FORWARD, 0.5)
		each.turn_z = 1.0
	ship.step(0, 0, 0, 0, _limits, DT, false, planets)
	free.step(0, 0, 0, 0, _limits, DT)
	_check(ship.orientation.is_equal_approx(free.orientation), "no levelling while turning")
	ship.turn_z = 0.0
	var tilt := ship.tilt(planets[0])
	for i in 30:
		ship.step(0, 0, 0, 0, _limits, DT, false, planets)
	_check(ship.tilt(planets[0]) < tilt - 0.2, "then it levels")
	return true


func _test_docked() -> bool:
	var ship := Ship.new()
	ship.turn_z = 1.0
	var docks: Array[Station] = [Station.new("s", 0, 0, -50.0)]
	_check(ship.dock(docks) and ship.turn_speed() == 0.0, "docking stops the turning")
	return true
