# The predicted path against the simulated flight. Run headless:
# godot --headless --path godot --script res://tests/orbit_path_test.gd
extends SceneTree

const Ship := preload("res://core/ship.gd")
const ShipLimits := preload("res://core/ship_limits.gd")
const Planet := preload("res://core/planet.gd")
const Station := preload("res://core/station.gd")
const OrbitPath := preload("res://core/orbit_path.gd")
const ErrorCounter := preload("res://tests/error_counter.gd")

const DT := 1.0 / 20.0
const RADIUS := 100000.0
const MU := 9.8 * RADIUS * RADIUS

var _failures := 0
var _errors := ErrorCounter.new()


func _initialize() -> void:
	OS.add_logger(_errors)
	for test: Callable in [_test_circle, _test_ellipse, _test_from_high_point, _test_impact,
			_test_escape, _test_edge, _test_nearly_straight, _test_flyby, _test_parabola,
			_test_for_ship, _test_no_path]:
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


func _within(a: float, b: float, margin: float) -> bool:
	return absf(a - b) <= margin


# A ship on a tilted plane, at distance r from the centre, with the given
# vertical and level speeds.
func _ship(r: float, vertical: float, level: float) -> Ship:
	var ship := Ship.new()
	var up := Vector3(1, 1, 0).normalized()
	var ahead := Vector3(-1, 1, 1).normalized()
	ship.x = r * up.x
	ship.y = r * up.y
	ship.z = r * up.z
	ship.vx = vertical * up.x + level * ahead.x
	ship.vy = vertical * up.y + level * ahead.y
	ship.vz = vertical * up.z + level * ahead.z
	return ship


func _path(ship: Ship, edge := 0.0) -> Dictionary:
	return OrbitPath.read(ship.x, ship.y, ship.z, ship.vx, ship.vy, ship.vz, MU, RADIUS, edge)


func _distance(ship: Ship) -> float:
	return sqrt(ship.x * ship.x + ship.y * ship.y + ship.z * ship.z)


# Lets the ship coast for the given time.
func _coast(ship: Ship, seconds: float) -> void:
	var planets: Array[Planet] = [Planet.new("p", 0, 0, 0, RADIUS, 9.8)]
	var docks: Array[Station] = []
	var limits := ShipLimits.new(100.0, 25.0)
	var left := seconds
	while left > 0.0:
		ship.step(0, 0, 0, 0, limits, minf(DT, left), false, planets, docks, false)
		left -= DT


func _gap(ship: Ship, mark: Dictionary) -> float:
	return sqrt(pow(ship.x - mark["x"], 2) + pow(ship.y - mark["y"], 2) + pow(ship.z - mark["z"], 2))


func _point(path: Dictionary, index: int) -> Vector3:
	var points: PackedFloat64Array = path["points"]
	return Vector3(points[index * 3], points[index * 3 + 1], points[index * 3 + 2])


func _test_circle() -> bool:
	var r := 130000.0
	var ship := _ship(r, 0.0, sqrt(MU / r))
	var path := _path(ship)
	_check(path["end"] == "orbit" and not path.has("periapsis") and not path.has("ground"), "a circle closes")
	_check(_within(path["period"], TAU * sqrt(r * r * r / MU), 0.1), "period %f" % path["period"])
	var count := _count(path)
	for i in count:
		if not _within(_point(path, i).length(), r, 0.1):
			_check(false, "point %d off the circle" % i)
			break
	_check(_point(path, 0).distance_to(Vector3(ship.x, ship.y, ship.z)) < 0.1, "starts at the ship")
	_check(_point(path, count - 1).distance_to(_point(path, 0)) < 0.1, "and returns to it")
	var normal: PackedFloat64Array = path["normal"]
	var expected := Vector3(ship.x, ship.y, ship.z).cross(Vector3(ship.vx, ship.vy, ship.vz)).normalized()
	_check(Vector3(normal[0], normal[1], normal[2]).distance_to(expected) < 1e-5, "normal")
	_check(_point(path, 1).distance_to(Vector3(ship.x, ship.y, ship.z) + Vector3(ship.vx, ship.vy, ship.vz).normalized()
			* _point(path, 1).distance_to(_point(path, 0))) < 100.0, "runs the way the ship goes")
	return true


# Both ends of an ellipse, reached when and where predicted.
func _test_ellipse() -> bool:
	var ship := _ship(130000.0, 60.0, 950.0)
	var path := _path(ship)
	_check(path["end"] == "orbit" and path.has("periapsis") and path.has("apoapsis"), "an ellipse")
	for mark: String in ["apoapsis", "periapsis"]:
		var flown := _ship(130000.0, 60.0, 950.0)
		var at: Dictionary = path[mark]
		_coast(flown, at["time"])
		_check(_gap(flown, at) < 20.0, "%s where predicted: %f m off" % [mark, _gap(flown, at)])
		_check(_within(_distance(flown), at["radius"], 5.0), "%s height" % mark)
	var round_trip := _ship(130000.0, 60.0, 950.0)
	_coast(round_trip, path["period"])
	_check(_gap(round_trip, {"x": ship.x, "y": ship.y, "z": ship.z}) < 50.0, "back after one period")
	return true


# Sitting at the highest point, going slower than a circle needs.
func _test_from_high_point() -> bool:
	var path := _path(_ship(150000.0, 0.0, 750.0))
	_check(path["end"] == "orbit", "stays clear of the ground")
	var low: Dictionary = path["periapsis"]
	_check(_within(low["time"], path["period"] / 2.0, 0.1), "lowest point half a turn away")
	_check(low["radius"] > RADIUS and low["radius"] < 150000.0, "below the ship")
	return true


func _test_impact() -> bool:
	for start: Array in [[130000.0, 100.0, 500.0], [130000.0, -50.0, 600.0]]:
		var path := _path(_ship(start[0], start[1], start[2]))
		_check(path["end"] == "ground" and path.has("ground") and not path.has("periapsis"), "hits: %s" % [start])
		_check((path.has("apoapsis")) == (start[1] > 0.0), "top only when still climbing: %s" % [start])
		var at: Dictionary = path["ground"]
		var ship := _ship(start[0], start[1], start[2])
		_coast(ship, at["time"] - 1.0)
		_check(_distance(ship) > RADIUS + 1.0, "not yet down a second before: %f" % (_distance(ship) - RADIUS))
		_coast(ship, 1.0)
		_check(_gap(ship, at) < 50.0, "at the predicted spot: %f m off" % _gap(ship, at))
		_coast(ship, 0.5)
		_check(_distance(ship) < RADIUS + 5.0, "down on time: %f" % (_distance(ship) - RADIUS))
		_check(_within(_point(path, _count(path) - 1).length(), RADIUS, 0.5), "the line stops at the ground")
		_check(_within(path["lowest"], RADIUS, 0.5), "lowest is the ground")
	return true


func _test_escape() -> bool:
	var path := _path(_ship(130000.0, 0.0, 1500.0))
	_check(path["end"] == "open" and path["period"] == INF and not path.has("apoapsis"), "escapes")
	_check(_within(_point(path, _count(path) - 1).length(), 130000.0 * OrbitPath.OPEN_REACH, 100.0), "cut far out")
	_check(_within(path["lowest"], 130000.0, 0.5), "already at its lowest")
	# A distant edge is still reached.
	path = _path(_ship(130000.0, 0.0, 1500.0), 130000.0 * 30.0)
	_check(path["end"] == "edge" and path.has("edge"), "a distant edge: %s" % path["end"])
	return true


func _test_edge() -> bool:
	for speed: float in [1500.0, 1080.0]:  # a hyperbola, and a large ellipse
		var path := _path(_ship(130000.0, 20.0, speed), 300000.0)
		_check(path["end"] == "edge" and path.has("edge") and not path.has("apoapsis"), "leaves: %f" % speed)
		var at: Dictionary = path["edge"]
		_check(_within(at["radius"], 300000.0, 0.1), "at the edge")
		var ship := _ship(130000.0, 20.0, speed)
		_coast(ship, at["time"])
		_check(_gap(ship, at) < 50.0, "when predicted: %f m off" % _gap(ship, at))
	return true


func _test_no_path() -> bool:
	_check(_path(_ship(130000.0, 0.0, 0.0)).is_empty(), "at rest")
	_check(_path(_ship(130000.0, -100.0, 0.0)).is_empty(), "straight down")
	_check(_path(_ship(RADIUS - 1.0, 0.0, 500.0)).is_empty(), "below the ground")
	_check(OrbitPath.read(130000, 0, 0, 0, 800, 0, 0.0, RADIUS).is_empty(), "nothing pulls")
	_check(OrbitPath.read(NAN, 0, 0, 0, 800, 0, MU, RADIUS).is_empty(), "unusable position")
	return true


func _count(path: Dictionary) -> int:
	@warning_ignore("integer_division")
	return (path["points"] as PackedFloat64Array).size() / 3


func _starts_at_ship(path: Dictionary, ship: Ship) -> bool:
	return _point(path, 0).distance_to(Vector3(ship.x, ship.y, ship.z)) < 1.0


# Almost straight up or down is still worked out properly.
func _test_nearly_straight() -> bool:
	for vertical: float in [100.0, -100.0]:
		var ship := _ship(130000.0, vertical, 0.5)
		var path := _path(ship)
		_check(path.get("end") == "ground" and _starts_at_ship(path, ship), "nearly vertical: %f" % vertical)
		var at: Dictionary = path["ground"]
		_check(_within(at["radius"], RADIUS, 0.5), "lands on the surface: %f" % at["radius"])
		_coast(ship, at["time"])
		_check(_gap(ship, at) < 50.0, "when predicted: %f m off" % _gap(ship, at))
	return true


# Coming in faster than escape speed, past the lowest point and away.
func _test_flyby() -> bool:
	var ship := _ship(200000.0, -300.0, 1400.0)
	var path := _path(ship)
	_check(path["end"] == "open" and path.has("periapsis"), "a fly-by")
	var low: Dictionary = path["periapsis"]
	_check(_within(path["lowest"], low["radius"], 0.5), "its lowest point")
	_coast(ship, low["time"])
	_check(_gap(ship, low) < 20.0, "reached as predicted: %f m off" % _gap(ship, low))
	return true


# Just below, at and above escape speed.
func _test_parabola() -> bool:
	var escape := sqrt(2.0 * MU / 130000.0)
	for share: float in [1.0 - 1e-4, 1.0 - 1e-8, 1.0, 1.0 + 1e-4]:
		var ship := _ship(130000.0, 0.0, escape * share)
		var path := _path(ship, 300000.0)
		_check(path.get("end") == "edge" and _starts_at_ship(path, ship), "near escape speed: %f" % share)
		var at: Dictionary = path["edge"]
		_coast(ship, at["time"])
		_check(_gap(ship, at) < 100.0, "edge reached as predicted: %f m off" % _gap(ship, at))
	# Barely out of round.
	var round_speed := sqrt(MU / 130000.0)
	var nearly := _path(_ship(130000.0, 0.0, round_speed * 1.001))
	_check(nearly["end"] == "orbit" and nearly.has("apoapsis"), "a slight ellipse")
	var flown := _ship(130000.0, 0.0, round_speed * 1.001)
	_coast(flown, nearly["apoapsis"]["time"])
	_check(_gap(flown, nearly["apoapsis"]) < 20.0, "its high point: %f m off" % _gap(flown, nearly["apoapsis"]))
	return true


func _test_for_ship() -> bool:
	var world := Planet.new("sun", 0, 0, 0, 1000000.0, 98.0)
	var body := Planet.new("p", 0, 0, 0, RADIUS, 9.8)
	body.orbit(world, 30000000.0, 0.0)
	var planets: Array[Planet] = [world, body]
	var ship := Ship.new()
	ship.x = body.x
	ship.y = body.y + 130000.0
	ship.z = body.z
	ship.vx = body.vx + sqrt(MU / 130000.0)
	ship.vy = body.vy
	ship.vz = body.vz
	var shown := OrbitPath.for_ship(ship, planets)
	_check(shown["body"] == body and shown["path"].get("end") == "orbit", "around the near body")
	_check(not shown["dips_into_air"], "no air to dip into")
	body.set_atmosphere(40000.0, 100.0)
	_check(OrbitPath.for_ship(ship, planets)["dips_into_air"], "a circle inside the air")
	body.set_atmosphere(20000.0, 100.0)
	_check(not OrbitPath.for_ship(ship, planets)["dips_into_air"], "a circle above it")
	# In the air and climbing out, the low point behind it.
	ship.y = body.y + 110000.0
	ship.vx = body.vx + 1000.0
	ship.vy = body.vy + 200.0
	_check(OrbitPath.for_ship(ship, planets)["dips_into_air"], "leaving through the air")
	ship.landed_on = body
	_check(OrbitPath.for_ship(ship, planets)["path"].is_empty(), "no path while landed")
	ship.landed_on = null
	ship.x += 10000000.0
	_check(OrbitPath.for_ship(ship, planets)["body"] == world, "the sun outside every influence")
	var none: Array[Planet] = []
	_check(OrbitPath.for_ship(ship, none)["body"] == null, "nothing pulls")
	return true
