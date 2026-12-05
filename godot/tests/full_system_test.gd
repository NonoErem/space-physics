# The full-size star system of main_full.tscn. Run headless:
# godot --headless --path godot --script res://tests/full_system_test.gd
extends SceneTree

const Bodies := preload("res://core/bodies.gd")
const PlanetList := preload("res://core/planet_list.gd")
const Planet := preload("res://core/planet.gd")
const Ship := preload("res://core/ship.gd")
const ViewMath := preload("res://view_math.gd")
const Ground := preload("res://ground.gd")
const Stars := preload("res://stars.gd")
const ErrorCounter := preload("res://tests/error_counter.gd")

const DT := 1.0 / 60.0

var _failures := 0
var _errors := ErrorCounter.new()
var _main: Node
var _frames := 0


func _initialize() -> void:
	OS.add_logger(_errors)
	_main = load("res://main_full.tscn").instantiate()
	root.add_child(_main)


func _physics_process(_delta: float) -> bool:
	_frames += 1
	if _frames < 10:
		return false
	_test_start()
	_test_drawing()
	_test_cruise()
	_check(_errors.count == 0 and _errors.script_count == 0,
			"%d error(s), %d script error(s)" % [_errors.count, _errors.script_count])
	print("OK" if _failures == 0 else "FAIL: %d check(s)" % _failures)
	quit(0 if _failures == 0 else 1)
	return true


func _check(passed: bool, what: String) -> void:
	if not passed:
		_failures += 1
		print("FAIL ", what)


func _test_start() -> void:
	var ship: Node3D = _main.get_node("Ship")
	var planets: Array[Planet] = ship.planets
	_check(planets.size() == 4 and ship.stations.size() == 1, "four bodies and a station")
	var state: Ship = ship.get_state()
	var cradle := planets[1]
	_check(cradle.radius == 6371000.0, "Earth's size")
	var up := cradle.altitude(state.x, state.y, state.z)
	_check(absf(up - 115000.0) < 10.0, "starts above the air: %f" % up)
	_check(state.reference_body(planets) == cradle and ship.get_speed() < 0.1, "at rest beside it")
	_check(cradle.corotation(state.x, state.y, state.z) == 1.0, "with its turning air")
	_check(ship.cruise_speed == 5.0e8, "the faster cruise")


# Even the two bodies farthest apart stay within the cameras' reach.
func _test_drawing() -> void:
	var planets: Array[Planet] = _main.get_node("Ship").planets
	var farthest := 0.0
	for body in planets:
		if body.parent != null:
			farthest = maxf(farthest, 2.0 * body.orbit_distance)
	var drawn := ViewMath.drawn_distance(farthest)
	_check(drawn < 2000000.0, "%f m away is drawn at %f" % [farthest, drawn])
	# The ground is drawn at its true distance, so wherever it is shown its
	# horizon must be nearer than the moon behind it and than the stars.
	var cradle := planets[1]
	var height := maxf(Ground.SHOW_BELOW, cradle.radius * Ground.SHOW_BELOW_OF_RADIUS)
	var horizon := sqrt(height * (2.0 * cradle.radius + height))
	var moon := ViewMath.drawn_distance(planets[3].orbit_distance - cradle.radius)
	_check(horizon < minf(moon, Stars.DISTANCE), "horizon %f, moon drawn at %f" % [horizon, moon])


# The moon is about a minute away.
func _test_cruise() -> void:
	var node: Node3D = _main.get_node("Ship")
	var planets := PlanetList.load_file("res://data/planets_full.json")
	var moon := planets[3]
	var ship := Ship.new()
	ship.match_reference(planets)
	var seconds := 0.0
	while seconds < 120.0 and moon.altitude(ship.x, ship.y, ship.z) > 100000.0:
		var toward := Vector3(moon.x - ship.x, moon.y - ship.y, moon.z - ship.z).normalized()
		ship.orientation = Quaternion(Basis.looking_at(toward))
		ship.step(1.0, 0.0, 0.0, 0.0, node.get_limits(), DT, true, planets)
		Bodies.advance(planets, DT)
		seconds += DT
	_check(seconds > 20.0 and seconds < 120.0, "to the moon in %f s" % seconds)
