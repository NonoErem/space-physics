# Bodies pulling each other. Run headless:
# godot --headless --path godot --script res://tests/bodies_test.gd
extends SceneTree

const Planet := preload("res://core/planet.gd")
const Bodies := preload("res://core/bodies.gd")
const OrbitPath := preload("res://core/orbit_path.gd")
const ErrorCounter := preload("res://tests/error_counter.gd")

const SUN_MU := 1.0e14
const DISTANCE := 1.0e7
const STRETCH := 0.6

var _failures := 0
var _errors := ErrorCounter.new()


func _initialize() -> void:
	OS.add_logger(_errors)
	for test: Callable in [_test_ellipse, _test_turned_ellipse, _test_moon_momentum, _test_both_move, _test_conserved, _test_long_steps]:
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


# A sun, and a planet on a stretched orbit, starting at its nearest.
func _pair(planet_gravity := 0.0) -> Array[Planet]:
	var sun := Planet.new("s", 0.0, 0.0, 0.0, 1.0e5, SUN_MU / 1.0e10)
	var planet := Planet.new("p", 0.0, 0.0, 0.0, 1.0e4, planet_gravity)
	planet.orbit(sun, DISTANCE, 0.0, 0.0, STRETCH, 0.0)
	var made: Array[Planet] = [sun, planet]
	Bodies.balance(made)
	return made


func _apart(a: Planet, b: Planet) -> float:
	return a.altitude(b.x, b.y, b.z) + a.radius


func _speed(a: Planet, b: Planet) -> float:
	return sqrt(pow(a.vx - b.vx, 2) + pow(a.vy - b.vy, 2) + pow(a.vz - b.vz, 2))


# An ellipse comes out of the start alone: Kepler's, with one planet.
func _test_ellipse() -> bool:
	var made := _pair()
	var sun := made[0]
	var planet := made[1]
	var period := TAU * sqrt(pow(DISTANCE, 3.0) / SUN_MU)
	var start := Vector3(planet.x, planet.y, planet.z)
	var fast := _speed(sun, planet)
	_check(absf(_apart(sun, planet) - DISTANCE * (1.0 - STRETCH)) < 1e-3, "starts at its nearest")
	Bodies.advance(made, period / 2.0)
	_check(absf(_apart(sun, planet) - DISTANCE * (1.0 + STRETCH)) < DISTANCE * 5e-4,
			"half way round, at its farthest: %f" % _apart(sun, planet))
	_check(absf(fast / _speed(sun, planet) - (1.0 + STRETCH) / (1.0 - STRETCH)) < 0.01,
			"and slowest there: %f then %f" % [fast, _speed(sun, planet)])
	Bodies.advance(made, period / 2.0)
	var off := Vector3(planet.x, planet.y, planet.z).distance_to(start)
	_check(off < DISTANCE * 2e-3, "back after a period: %f" % off)
	var path := OrbitPath.of_body(planet)
	_check(path["end"] == "orbit" and absf(path["period"] - period) < period * 1e-3, "the map sees the same")
	return true


# Starting part of the way round a turned and tilted ellipse.
func _test_turned_ellipse() -> bool:
	var angle := 2.0
	var near_angle := 0.7
	var tilt := 0.5
	var sun := Planet.new("s", 0.0, 0.0, 0.0, 1.0e5, SUN_MU / 1.0e10)
	var planet := Planet.new("p", 0.0, 0.0, 0.0, 1.0e4, 0.0)
	planet.orbit(sun, DISTANCE, angle, tilt, STRETCH, near_angle)
	var made: Array[Planet] = [sun, planet]
	Bodies.balance(made)
	var away := DISTANCE * (1.0 - STRETCH * STRETCH) / (1.0 + STRETCH * cos(angle - near_angle))
	_check(absf(_apart(sun, planet) - away) < 1e-3, "starts that far out: %f" % _apart(sun, planet))
	var path := OrbitPath.of_body(planet)
	var n: PackedFloat64Array = path["normal"]
	_check(Vector3(n[0], n[1], n[2]).distance_to(Vector3(0.0, cos(tilt), sin(tilt))) < 1e-5, "in the tilted plane")
	var nearest := DISTANCE * (1.0 - STRETCH)
	var expected := Vector3(cos(near_angle), sin(near_angle) * sin(tilt), -sin(near_angle) * cos(tilt)) * nearest
	var mark: Dictionary = path["periapsis"]
	var found := Vector3(mark["x"], mark["y"], mark["z"])
	_check(found.distance_to(expected) < 10.0, "nearest where asked: %s, not %s" % [found, expected])
	Bodies.advance(made, mark["time"])
	var arrived := Vector3(planet.x - sun.x, planet.y - sun.y, planet.z - sun.z)
	_check(arrived.distance_to(expected) < DISTANCE * 2e-3, "and gets there then: %s" % arrived)
	return true


# With a moon too, the system as a whole stays where it is.
func _test_moon_momentum() -> bool:
	var made := _pair(SUN_MU / 100.0 / 1.0e8)
	var moon := Planet.new("m", 0.0, 0.0, 0.0, 1.0e3, made[1].mu() / 20.0 / 1.0e6)
	moon.orbit(made[1], 1.0e5, 1.0)
	made.append(moon)
	Bodies.balance(_fresh(made))
	var scale := made[1].mu() * _speed(made[0], made[1])
	for axis: int in 3:
		var momentum := 0.0
		for body in made:
			momentum += body.mu() * [body.vx, body.vy, body.vz][axis]
		_check(absf(momentum) < 1e-9 * scale, "momentum is nothing: %f" % (momentum / scale))
	return true


# The same bodies with their orbits started anew, ready to be balanced once.
func _fresh(made: Array[Planet]) -> Array[Planet]:
	made[0].vx = 0.0
	made[0].vy = 0.0
	made[0].vz = 0.0
	for body in made:
		if body.parent != null:
			body.orbit(body.parent, body.orbit_distance, body.orbit_angle, body.orbit_tilt,
					body.eccentricity, body.periapsis_angle)
	return made


# The planet pulls the sun too, and the two swing about the point between them.
func _test_both_move() -> bool:
	var made := _pair(SUN_MU / 100.0 / 1.0e8)  # a hundredth of the sun's pull
	var sun := made[0]
	var planet := made[1]
	var share := planet.mu() / (sun.mu() + planet.mu())
	var middle := lerpf(sun.x, planet.x, share)
	_check(sun.speed_squared() > 0.0, "the sun moves from the start")
	Bodies.advance(made, TAU * sqrt(pow(DISTANCE, 3.0) / (sun.mu() + planet.mu())) / 2.0)
	_check(Vector2(sun.x, sun.z).length() > 1000.0, "the sun has swung: %f %f" % [sun.x, sun.z])
	_check(absf(lerpf(sun.x, planet.x, share) - middle) < 10.0, "the point between them has not")
	return true


# Energy and momentum stay, over many orbits.
func _test_conserved() -> bool:
	var made := _pair(SUN_MU / 1000.0 / 1.0e8)
	var energy := _energy(made)
	var period := TAU * sqrt(pow(DISTANCE, 3.0) / SUN_MU)
	var worst := 0.0
	for i in 200:  # twenty orbits
		Bodies.advance(made, period / 10.0)
		worst = maxf(worst, absf(_energy(made) / energy - 1.0))
	_check(worst < 1e-3, "energy within %f" % worst)
	for axis: int in 3:
		var momentum := 0.0
		for body in made:
			momentum += body.mu() * [body.vx, body.vy, body.vz][axis]
		_check(absf(momentum) < 1e-3 * made[1].mu(), "momentum stays nothing: %f" % momentum)
	return true


# One long step lands where many short ones do, and motion() says where first.
func _test_long_steps() -> bool:
	var long := _pair()
	var short := _pair()
	Bodies.prepare(long, 5000.0)
	var predicted := long[1].motion(5000.0).duplicate()
	var from := long[1].x
	Bodies.advance(long, 5000.0)
	_check(long[1].x - from == predicted[0] and long[1].vx == predicted[3], "as predicted")
	for i in 5000:
		Bodies.advance(short, 1.0)
	var off := absf(long[1].x - short[1].x) + absf(long[1].z - short[1].z)
	_check(off < DISTANCE * 5e-4, "long and short steps agree: %f" % off)
	for dt: float in [NAN, INF]:
		Bodies.advance(long, dt)
	_check(is_finite(long[1].x), "nonsense is ignored")
	return true


# Kinetic and pulling energy, each times G (mu stands for mass).
func _energy(made: Array[Planet]) -> float:
	var total := 0.0
	for i in made.size():
		total += 0.5 * made[i].mu() * made[i].speed_squared()
		for j in range(i + 1, made.size()):
			total -= made[i].mu() * made[j].mu() / _apart(made[i], made[j])
	return total
