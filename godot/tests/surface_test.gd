# On foot on a planet: the rules. Run headless:
# godot --headless --path godot --script res://tests/surface_test.gd
extends SceneTree

const Ship := preload("res://core/ship.gd")
const ShipLimits := preload("res://core/ship_limits.gd")
const Planet := preload("res://core/planet.gd")
const Station := preload("res://core/station.gd")
const Surface := preload("res://core/surface.gd")
const TimeWarp := preload("res://core/time_warp.gd")
const ErrorCounter := preload("res://tests/error_counter.gd")

const DT := 1.0 / 60.0

var _failures := 0
var _errors := ErrorCounter.new()


func _initialize() -> void:
	OS.add_logger(_errors)
	for test: Callable in [_test_jumps, _test_grip, _test_ground, _test_leaving, _test_boarding, _test_tilt]:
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


func _near(a: float, b: float, margin := 1e-3) -> bool:
	return absf(a - b) <= margin


func _test_jumps() -> bool:
	for case: Array in [[9.8, 0.459, 0.612], [6.0, 0.75, 1.0], [1.6, 2.8125, 3.75]]:
		_check(_near(Surface.jump_height(case[0]), case[1]), "height under %f" % case[0])
		_check(_near(Surface.jump_time(case[0]), case[2]), "time under %f" % case[0])
	_check(Surface.jump_height(0.0) == INF and Surface.jump_time(0.0) == INF, "without gravity")
	return true


func _test_grip() -> bool:
	var wanted := Vector2(Surface.WALK_SPEED, 0)
	for gravity: float in [9.8, 1.6]:
		var velocity := Vector2.ZERO
		var seconds := 0.0
		while not velocity.is_equal_approx(wanted) and seconds < 10.0:
			velocity = Surface.walk(velocity, wanted, gravity, DT)
			seconds += DT
		_check(_near(seconds, 3.0 / (0.8 * gravity), DT), "up to speed under %f: %f s" % [gravity, seconds])
	_check(Surface.walk(wanted, Vector2.ZERO, 1.6, 1.0).length() > 1.7, "and slow to stop in low gravity")
	return true


func _test_ground() -> bool:
	_check(Surface.ground_drop(100000.0, 0.0) == 0.0, "level under the ship")
	_check(_near(Surface.ground_drop(100000.0, 200.0), -0.2, 1e-5), "Cradle at 200 m")
	_check(_near(Surface.ground_drop(20000.0, -200.0), -1.000025, 1e-5), "Thimble, behind")
	_check(is_finite(Surface.ground_drop(100.0, 500.0)), "beyond the planet")
	return true


func _landed() -> Array:
	var planets: Array[Planet] = [Planet.new("p", 0, 0, 0, 100000.0, 9.8)]
	var limits := ShipLimits.new(100.0, 25.0, 1.2, 0.8, 2.0)
	limits.ground_clearance = 4.0
	limits.lift_speed = 20.0
	limits.lift_acceleration = 15.0
	var ship := Ship.new()
	ship.y = 100004.0
	ship.step(0, 0, 0, 0, limits, DT, false, planets)
	return [ship, planets, limits]


func _test_leaving() -> bool:
	_check(not Surface.can_go_out(Ship.new()), "not in flight")
	_check(not Surface.step_out(Ship.new()), "no stepping out into space")
	var made := _landed()
	var ship: Ship = made[0]
	_check(ship.landed_on != null and Surface.can_go_out(ship), "landed and level")
	ship.docked_at = Station.new("s", 0, 0, 0)
	_check(not Surface.step_out(ship), "not while docked")
	ship.docked_at = null
	made[1][0].surface_gravity = 0.0
	_check(not Surface.step_out(ship), "not without gravity")
	made[1][0].surface_gravity = 9.8
	_check(not Surface.get_in(ship, 0.0, 0.0), "already aboard")
	_check(Surface.step_out(ship) and ship.crew_outside and not Surface.step_out(ship), "out, once")
	_check(not Surface.get_in(ship, 50.0, 0.0) and ship.crew_outside, "too far to get in")
	_check(Surface.get_in(ship, 0.0, 9.5) and not ship.crew_outside, "in")
	ship.orientation = Quaternion(Vector3.FORWARD, 0.1)
	_check(not Surface.can_go_out(ship), "not while still tilted")
	var docks: Array[Station] = []
	for i in 60:
		ship.step(0, 0, 0, 0, made[2], DT, false, made[1], docks)
	_check(Surface.can_go_out(ship), "once settled")
	# Nobody aboard: no take-off, and time stays normal.
	ship.crew_outside = true
	for i in 120:
		ship.step(1, 0, 0, 0, made[2], DT, false, made[1], docks, true, 1.0)
	_check(ship.landed_on != null and _near(ship.y, 100004.0, 0.01), "stays down")
	var warp := TimeWarp.new()
	_check(not warp.faster(ship, made[1], made[2], 0.0, false, false, true)
			and warp.block == TimeWarp.Block.OUTSIDE, "no time warp")
	ship.crew_outside = false
	_check(warp.faster(ship, made[1], made[2], 0.0, false, false, true), "back aboard")
	ship.crew_outside = true
	warp.advance(ship, made[2], DT, made[1], docks, 0, 0, 0, 0, false, true, 0, false)
	_check(warp.factor() == 1, "going out ends warp")
	ship.crew_outside = false
	for i in 120:
		ship.step(0, 0, 0, 0, made[2], DT, false, made[1], docks, true, 1.0)
	_check(ship.landed_on == null, "then takes off")
	return true


# Level enough to go out is a very small angle, which must be told from none.
func _test_tilt() -> bool:
	var planet := Planet.new("p", 0, 0, 0, 100000.0, 9.8)
	var ship := Ship.new()
	ship.y = 100004.0
	for angle: float in [0.0, 5e-5, 3e-4, 0.5, 3.0]:
		ship.orientation = Quaternion(Vector3.FORWARD, angle)
		_check(absf(ship.tilt(planet) - angle) < 1e-6 + angle * 1e-3, "%f rad read as %f" % [angle, ship.tilt(planet)])
	return true


func _test_boarding() -> bool:
	_check(Surface.can_get_in(0.0, 9.5), "by the ship")
	_check(not Surface.can_get_in(10.0, 10.0), "not from afar")
	_check(Surface.within_range(Vector2(3000, 4000)).is_equal_approx(Vector2(600, 800)), "held in range")
	_check(Surface.within_range(Vector2(3, 4)) == Vector2(3, 4), "left alone inside it")
	return true
