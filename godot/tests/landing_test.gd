# Tests for vertical thrusters, touchdown, landing and take-off.
# Run: godot --headless --path godot --script res://tests/landing_test.gd
extends SceneTree

const Ship := preload("res://core/ship.gd")
const ShipLimits := preload("res://core/ship_limits.gd")
const Planet := preload("res://core/planet.gd")
const ErrorCounter := preload("res://tests/error_counter.gd")

const DT := 1.0 / 60.0
const RADIUS := 100000.0
const GROUND := 100004.0  # distance from the centre when standing on the gear

var _failures := 0
var _errors := ErrorCounter.new()
var _limits := ShipLimits.new(100.0, 25.0, 1.0, 1.0, 1.0)
var _planets: Array[Planet] = [Planet.new("p", 0, 0, 0, RADIUS, 9.8)]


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
	for test: Callable in [_test_thrusters, _test_assisted_landing, _test_take_off,
			_test_unassisted_landing, _test_hard_landing, _test_sliding_contact,
			_test_tilted, _test_auto_level, _test_cruise_floor, _test_cruise_while_landed,
			_test_shallow_cruise_slide]:
		if not test.call():
			_check(false, "%s did not finish" % test.get_method())
		if _errors.count > 0:
			break
	_check(_errors.count == 0, "%d engine or script error(s)" % _errors.count)
	print("PASS: landing tests" if _failures == 0 else "FAIL: %d check(s)" % _failures)
	quit(0 if _failures == 0 else 1)


func _check(passed: bool, what: String) -> void:
	if not passed:
		printerr("FAIL ", what)
		_failures += 1


# A level ship at this height of its gear above the ground. There, "up" is +Y
# and the nose points to -Z.
func _ship_at(height: float) -> Ship:
	var ship := Ship.new()
	ship.y = GROUND + height
	return ship


func _fly(ship: Ship, seconds: float, lift: float, assist := true, throttle := 0.0,
		cruise := false) -> void:
	for i in roundi(seconds / DT):
		ship.step(throttle, 0, 0, 0, _limits, DT, cruise, _planets, [], assist, lift)


func _height(ship: Ship) -> float:
	return ship.height_above(_planets[0], _limits)


func _test_thrusters() -> bool:
	var ship := _ship_at(500.0)
	_fly(ship, 2.0, 1.0)
	_check(absf(ship.vy - 20.0) < 1e-6 and absf(ship.vz) < 1e-6, "assisted lift climbs: %f" % ship.vy)
	_fly(ship, 2.0, 0.0)
	_check(ship.speed < 1e-6, "and stops when released: %f" % ship.speed)
	var forward := _ship_at(500.0)
	_fly(forward, 6.0, 1.0, true, 1.0)
	_check(absf(forward.speed - sqrt(100.0 * 100.0 + 20.0 * 20.0)) < 0.5,
			"lift adds to forward flight: %f" % forward.speed)
	var raw := _ship_at(500.0)
	_fly(raw, 1.0, 1.0, false)
	_check(absf(raw.vy - (15.0 - 9.8)) < 0.1, "unassisted lift is thrust against gravity: %f" % raw.vy)
	return true


func _test_assisted_landing() -> bool:
	var ship := _ship_at(300.0)
	var fastest_near_ground := 0.0
	var seconds := 0.0
	while ship.landed_on == null and seconds < 120.0:
		ship.step(0, 0, 0, 0, _limits, DT, false, _planets, [], true, -1.0)
		seconds += DT
		if _height(ship) < 5.0:
			fastest_near_ground = maxf(fastest_near_ground, ship.speed)
	_check(ship.landed_on == _planets[0], "holding down lands: height %f" % _height(ship))
	_check(ship.landing_fault == Ship.Fault.NONE, "cleanly")
	_check(fastest_near_ground < 5.0, "slowing near the ground: %f" % fastest_near_ground)
	_check(ship.speed == 0.0 and absf(_height(ship)) < 0.05, "standing on the gear: %f" % _height(ship))
	return true


func _test_take_off() -> bool:
	for assist: bool in [true, false]:
		var ship := _ship_at(0.0)
		_fly(ship, 0.1, 0.0, assist)
		_check(ship.landed_on != null, "resting level lands, assist %s" % assist)
		var before := [ship.x, ship.y, ship.z]
		ship.step(1, 1, 1, 1, _limits, 1.0, true, _planets, [], assist, 0.0)
		_fly(ship, 1.0, -1.0, assist, 1.0)
		_check(ship.landed_on != null and [ship.x, ship.y, ship.z] == before,
				"throttle, steering, cruise and down thrust do not move a landed ship")
		_fly(ship, 3.0, 1.0, assist)
		_check(ship.landed_on == null and _height(ship) > 10.0,
				"up thrust takes off, assist %s: %f" % [assist, _height(ship)])
	return true


func _test_unassisted_landing() -> bool:
	var ship := _ship_at(1.0)  # falls 1 m: touches at about 4.4 m/s
	_fly(ship, 2.0, 0.0, false)
	_check(ship.landed_on != null and ship.landing_fault == Ship.Fault.NONE, "a short drop is fine")
	return true


func _test_hard_landing() -> bool:
	var ship := _ship_at(100.0)
	_fly(ship, 10.0, 0.0, false)
	_check(ship.landing_fault == Ship.Fault.TOO_FAST, "a long fall is reported: %d" % ship.landing_fault)
	_check(ship.landed_on != null and ship.speed == 0.0 and absf(_height(ship)) < 0.05,
			"without damage: it ends up standing on the ground")
	_fly(ship, 3.0, 1.0)
	_check(ship.landing_fault == Ship.Fault.NONE, "the report goes away after take-off")
	return true


func _test_sliding_contact() -> bool:
	var ship := _ship_at(0.05)
	ship.vy = -1.0
	ship.vz = -50.0
	ship.step(0, 0, 0, 0, _limits, 0.1, false, _planets, [], false)
	_check(ship.landing_fault == Ship.Fault.SLIDING, "arriving sideways is reported: %d" % ship.landing_fault)
	_check(ship.speed < 1e-9, "and stops the ship: %f" % ship.speed)
	var gentle := _ship_at(0.01)
	gentle.vy = -1.0
	gentle.vz = -1.5
	gentle.step(0, 0, 0, 0, _limits, 0.1, false, _planets, [], false)
	_check(gentle.landed_on != null and gentle.landing_fault == Ship.Fault.NONE, "a slow drift is accepted")
	return true


func _test_tilted() -> bool:
	var ship := _ship_at(0.5)
	ship.orientation = Quaternion(Vector3.FORWARD, deg_to_rad(30.0))
	_fly(ship, 2.0, 0.0, false)
	_check(ship.landed_on == null and ship.landing_fault == Ship.Fault.TILTED,
			"tilted is not landed: %d" % ship.landing_fault)
	_check(absf(rad_to_deg(ship.tilt(_planets[0])) - 30.0) < 0.1, "tilt is measured")
	_fly(ship, 2.0, 0.0, true)
	_check(ship.landed_on != null, "assist levels it and it lands")
	_check(ship.landing_fault == Ship.Fault.NONE, "and the tilt warning goes away")
	_fly(ship, 2.0, 0.0, true)
	_check(ship.tilt(_planets[0]) < 0.001, "and settles flat: %f" % ship.tilt(_planets[0]))
	return true


func _test_auto_level() -> bool:
	var tipped := Quaternion(Vector3.RIGHT, deg_to_rad(40.0))
	var low := _ship_at(50.0)
	low.orientation = tipped
	_fly(low, 2.0, 0.0)
	_check(low.tilt(_planets[0]) < 0.001, "levels below 100 m: %f" % low.tilt(_planets[0]))
	var high := _ship_at(200.0)
	high.orientation = tipped
	_fly(high, 2.0, 0.0)
	_check(high.orientation.is_equal_approx(tipped), "not higher up")
	var manual := _ship_at(50.0)
	manual.orientation = tipped
	_fly(manual, 0.5, 0.0, false)
	_check(manual.orientation.is_equal_approx(tipped), "not with assist off")
	var steering := _ship_at(50.0)
	steering.step(0, 1.0, 0, 0, _limits, 0.5, false, _planets, [], true)
	_check(steering.tilt(_planets[0]) > 0.4, "not while the pilot steers")
	var inverted := _ship_at(50.0)
	inverted.orientation = Quaternion(Vector3.FORWARD, PI)
	_fly(inverted, 8.0, 0.0)
	_check(inverted.tilt(_planets[0]) < 0.001, "rolls over from upside down")
	return true


func _test_cruise_floor() -> bool:
	# Nose straight down in cruise: stops at 1 km, and stays above it.
	var ship := _ship_at(5000.0)
	ship.orientation = Quaternion(Vector3.RIGHT, -PI / 2.0)
	_fly(ship, 120.0, 0.0, true, 1.0, true)
	var altitude := _planets[0].altitude(ship.x, ship.y, ship.z)
	_check(absf(altitude - 1000.0) < 0.1 and ship.landed_on == null, "cruise stops at 1 km: %f" % altitude)
	# Started below it, cruise goes no lower.
	var low := _ship_at(496.0)
	low.orientation = ship.orientation
	_fly(low, 5.0, 0.0, true, 1.0, true)
	altitude = _planets[0].altitude(low.x, low.y, low.z)
	_check(absf(altitude - 500.0) < 0.1, "cruise does not descend below where it started: %f" % altitude)
	return true


func _test_cruise_while_landed() -> bool:
	var ship := _ship_at(0.0)
	_fly(ship, 0.1, 0.0)
	ship.step(1, 0, 0, 0, _limits, DT, true, _planets, [], true, 1.0)
	_check(ship.landed_on == null and not ship.drive_active and _height(ship) > 0.0,
			"taking off ignores cruise on that step: %f" % _height(ship))
	return true


# Nose a little down in cruise at 1 km: slides, without beating the throttle.
func _test_shallow_cruise_slide() -> bool:
	var ship := _ship_at(996.0)
	ship.orientation = Quaternion(Vector3.RIGHT, deg_to_rad(-10.0))
	var fastest := 0.0
	var lowest := INF
	for i in 600:
		ship.step(0.001, 0, 0, 0, _limits, DT, true, _planets)  # 50 m/s asked
		fastest = maxf(fastest, ship.speed)
		lowest = minf(lowest, _planets[0].altitude(ship.x, ship.y, ship.z))
	_check(fastest <= 50.0 + 1e-6 and ship.speed > 40.0, "slides at the throttle: %f" % fastest)
	_check(lowest > 999.9, "on the cruise floor: %f" % lowest)
	return true
