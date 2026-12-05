# Tests for the orbit readouts and advice.
# Run: godot --headless --path godot --script res://tests/orbit_test.gd
extends SceneTree

const Ship := preload("res://core/ship.gd")
const ShipLimits := preload("res://core/ship_limits.gd")
const Planet := preload("res://core/planet.gd")
const OrbitGuide := preload("res://core/orbit_guide.gd")
const ErrorCounter := preload("res://tests/error_counter.gd")

const DT := 1.0 / 60.0
const RADIUS := 100000.0

var _failures := 0
var _errors := ErrorCounter.new()
var _limits := ShipLimits.new(100.0, 25.0, 1.2, 0.8, 2.0)
var _planet := Planet.new("p", 0, 0, 0, RADIUS, 9.8)


func _initialize() -> void:
	OS.add_logger(_errors)
	_limits.ground_clearance = 4.0
	for test: Callable in [_test_angles, _test_path_prediction, _test_circle_and_escape,
			_test_aim, _test_following_the_advice]:
		if not test.call():
			_check(false, "%s did not finish" % test.get_method())
		if _errors.count > 0:
			break
	_check(_errors.count == 0, "%d engine or script error(s)" % _errors.count)
	print("PASS: orbit tests" if _failures == 0 else "FAIL: %d check(s)" % _failures)
	quit(0 if _failures == 0 else 1)


func _check(passed: bool, what: String) -> void:
	if not passed:
		printerr("FAIL ", what)
		_failures += 1


# 15 km up, where "up" is +Y and the nose points to -Z.
func _ship() -> Ship:
	var ship := Ship.new()
	ship.y = RADIUS + 15000.0
	return ship


func _read(ship: Ship) -> Dictionary:
	return OrbitGuide.read(ship, _planet, _limits.acceleration)


func _turn(ship: Ship, pitch: float, yaw: float, roll: float, seconds: float) -> void:
	var none: Array[Planet] = []
	ship.step(0, pitch, yaw, roll, _limits, seconds, false, none, [], false)


# Each angle has the sign of the control that increases it.
func _test_angles() -> bool:
	var level := _read(_ship())
	_check(absf(level["pitch"]) < 1e-6 and absf(level["bank"]) < 1e-6, "level")
	var up := _ship()
	_turn(up, 1.0, 0, 0, 0.25)
	_check(absf(_read(up)["pitch"] - 0.3) < 1e-4, "nose up is positive: %f" % _read(up)["pitch"])
	var rolled := _ship()
	_turn(rolled, 0, 0, 1.0, 0.25)  # right wing down
	_check(absf(_read(rolled)["bank"] + 0.5) < 1e-4, "right wing down is negative bank")
	var drifting := _ship()
	drifting.vz = -300.0
	_turn(drifting, 0, -1.0, 0, 0.25)  # nose left, so the ship moves to its right
	_check(absf(_read(drifting)["drift"] - 0.2) < 1e-4, "drift: %f" % _read(drifting)["drift"])
	var inverted := _ship()
	inverted.orientation = Quaternion(Vector3.FORWARD, PI)
	_check(absf(absf(_read(inverted)["bank"]) - PI) < 1e-4, "upside down")
	return true


# The predicted nearest and farthest points match a coasting flight.
func _test_path_prediction() -> bool:
	var planets: Array[Planet] = [_planet]
	for start: Array in [[-950.0, 0.0], [-850.0, 60.0], [-1000.0, -40.0]]:
		var ship := _ship()
		ship.vz = start[0]
		ship.vy = start[1]
		var path := _read(ship)
		var low := INF
		var high := -INF
		for i in 20000:
			ship.step(0, 0, 0, 0, _limits, 0.1, false, planets, [], false)
			var altitude := _planet.altitude(ship.x, ship.y, ship.z)
			low = minf(low, altitude)
			high = maxf(high, altitude)
		_check(absf(low - maxf(path["lowest"], _limits.ground_clearance)) < 50.0 and absf(high - path["highest"]) < 50.0,
				"predicted %f to %f, flew %f to %f" % [path["lowest"], path["highest"], low, high])
	return true


func _test_circle_and_escape() -> bool:
	var ship := _ship()
	var needed: float = _read(ship)["needed"]
	ship.vz = -needed
	var circle := _read(ship)
	_check(absf(circle["lowest"] - 15000.0) < 1.0 and absf(circle["highest"] - 15000.0) < 1.0
			and circle["in_orbit"], "orbit speed gives a circle")
	ship.vz = -needed * 1.5
	var away := _read(ship)
	_check(away["highest"] == INF and not away["in_orbit"], "fast enough escapes")
	var still := _read(_ship())
	_check(still["lowest"] < 0.0 and not still["in_orbit"], "standing still falls to the ground")
	return true


func _test_aim() -> bool:
	var ship := _ship()
	var g := 9.8 * pow(RADIUS / 115000.0, 2)
	_check(absf(_read(ship)["aim"] - asin(g / 25.0)) < 1e-6, "at rest, thrust must hold the weight")
	ship.vz = -_read(ship)["needed"]
	_check(absf(_read(ship)["aim"]) < 1e-6, "at orbit speed, level")
	ship.vy = -20.0
	_check(_read(ship)["aim"] > 0.1, "falling: aim higher")
	ship.vy = 20.0
	_check(_read(ship)["aim"] < -0.1, "climbing: aim lower")
	return true


# A clumsy pilot: looks twice a second and gives one short tap when the nose is
# more than 4 degrees off. Before looking again, it stops the turn.
func _test_following_the_advice() -> bool:
	_limits.pitch_acceleration = 2.4  # as in the game
	_limits.yaw_acceleration = 1.6
	_limits.roll_acceleration = 4.0
	var planets: Array[Planet] = [_planet]
	for altitude: float in [200.0, 900.0, 2000.0, 5000.0, 15000.0, 30000.0]:
		var ship := Ship.new()
		ship.y = RADIUS + altitude
		var data := _read(ship)
		var seconds := 0.0
		var throttle := 0.0
		var tap := 0.0
		var lowest := INF
		while seconds < 120.0 and data["horizontal"] < data["needed"]:
			throttle = minf(throttle + 0.5 * DT, 1.0)  # as the arrow key does
			if fmod(seconds, 0.5) < DT:
				var error: float = data["aim"] - data["pitch"]
				tap = signf(error) if absf(error) > deg_to_rad(4.0) else 0.0
			var pitch := tap if fmod(seconds, 0.5) < 0.09 else 0.0
			var stop := fmod(seconds, 0.5) >= 0.4  # then stops the turn (C)
			ship.step(throttle, pitch, 0, 0, _limits, DT, false, planets, [], false, 0.0, stop)
			data = _read(ship)
			lowest = minf(lowest, _planet.altitude(ship.x, ship.y, ship.z))
			seconds += DT
		_check(data["in_orbit"] and lowest > minf(1000.0, altitude * 0.7),
				"from %d m: path %f to %f after %f s, dipped to %f" % [altitude, data["lowest"],
				data["highest"], seconds, lowest])
		print("from %d m: %.0f s, orbit %.0f to %.0f m" % [altitude, seconds, data["lowest"], data["highest"]])
	return true
