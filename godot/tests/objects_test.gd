# Loose objects: the data and the rules. Run headless:
# godot --headless --path godot --script res://tests/objects_test.gd
extends SceneTree

const ObjectKind := preload("res://core/object_kind.gd")
const ObjectList := preload("res://core/object_list.gd")
const PlanetList := preload("res://core/planet_list.gd")
const ErrorCounter := preload("res://tests/error_counter.gd")

const DT := 1.0 / 60.0

var _failures := 0
var _errors := ErrorCounter.new()


func _initialize() -> void:
	OS.add_logger(_errors)
	for test: Callable in [_test_data, _test_drag, _test_hands, _test_bad_data]:
		if not test.call():
			_check(false, "%s did not finish" % test.get_method())
		if _errors.script_count > 0:
			break
	_check(_errors.script_count == 0, "%d script error(s)" % _errors.script_count)
	print("OK" if _failures == 0 else "FAIL: %d check(s)" % _failures)
	quit(0 if _failures == 0 else 1)


func _check(passed: bool, what: String) -> void:
	if not passed:
		_failures += 1
		print("FAIL ", what)


func _near(a: float, b: float, margin := 1e-3) -> bool:
	return absf(a - b) <= margin


func _kinds() -> Array:
	return ObjectList.load_file("res://data/objects.json")


func _test_data() -> bool:
	var kinds := _kinds()
	var names := kinds.map(func(kind: RefCounted) -> String: return kind.name)
	_check(names == ["ball", "crate", "heavy block", "sheet"], "kinds: %s" % [names])
	_check(kinds[0].is_sphere and not kinds[1].is_sphere, "shapes")
	_check(_near(kinds[1].weight(9.8), 98.0) and _near(kinds[1].weight(1.6), 16.0), "weight follows gravity")
	_check(_errors.count == 0, "the data loads without errors")
	return true


func _test_drag() -> bool:
	var kinds := _kinds()
	var planets := PlanetList.load_file("res://data/planets.json")
	var air := ObjectKind.air_on(planets[1])
	_check(air > 1.0 and ObjectKind.air_on(planets[2]) == 0.0 and ObjectKind.air_on(planets[3]) == 0.0,
			"only Cradle has air")
	var fast := Vector3(10.0, -4.0, 0.0)
	_check(ObjectKind.after_drag(fast, 1.0, 0.3, 0.0, DT) == fast, "no air, no drag")
	# Falling, each settles at its terminal speed: the sheet slowest.
	var speeds: Array[float] = []
	for kind: RefCounted in kinds:
		var velocity := Vector3.ZERO
		for i in 60 * 60:
			velocity.y -= 9.8 * DT
			velocity = ObjectKind.after_drag(velocity, kind.mass, kind.drag_area, air, DT)
		var expected: float = kind.terminal_speed(9.8, air)
		_check(absf(-velocity.y - expected) < 0.03 * expected,
				"%s falls at %f, expected %f" % [kind.name, -velocity.y, expected])
		speeds.append(expected)
	_check(speeds[3] < 4.0 and speeds[0] > speeds[3] and speeds[1] > speeds[0] and speeds[2] > speeds[1],
			"terminal speeds %s" % [speeds])
	_check(kinds[3].terminal_speed(9.8, 0.0) == INF, "no limit without air")
	# However strong, drag never turns a velocity round.
	var stopped := ObjectKind.after_drag(Vector3(1000, 0, 0), 0.01, 5.0, 1.2, 1.0)
	_check(stopped.x > 0.0 and stopped.x < 1.0 and stopped.y == 0.0, "no overshoot: %s" % stopped)
	return true


func _test_hands() -> bool:
	var kinds := _kinds()
	_check(kinds[0].throw_speed() == ObjectKind.THROW_SPEED and kinds[3].throw_speed() == ObjectKind.THROW_SPEED,
			"light things leave as fast as the arm")
	_check(_near(kinds[1].throw_speed(), sqrt(30.0)) and _near(kinds[2].throw_speed(), sqrt(6.0)),
			"heavy ones slower")
	# A light thing is brought to the walker's speed at once.
	var ball := ObjectKind.push_impulse(3.0, 0.43, 9.8, DT)
	_check(_near(ball / 0.43, 3.0, 0.05), "the ball is kicked: %f" % ball)
	# A heavy one only as hard as the feet grip, so less in low gravity.
	var strong := ObjectKind.push_impulse(3.0, 50.0, 9.8, DT)
	var weak := ObjectKind.push_impulse(3.0, 50.0, 1.6, DT)
	_check(_near(strong, 0.8 * 9.8 * 80.0 * DT) and _near(weak, 0.8 * 1.6 * 80.0 * DT),
			"limited by grip: %f, %f" % [strong, weak])
	_check(ObjectKind.push_impulse(-1.0, 5.0, 9.8, DT) == 0.0, "no pull")
	return true


func _test_bad_data() -> bool:
	var path := "user://bad_objects.json"
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string('[{"name": "ok", "shape": "box", "size": [1, 1, 1], "mass": 2, "drag_area": 0},'
			+ '{"name": "weightless", "shape": "box", "size": [1, 1, 1], "mass": 0, "drag_area": 0},'
			+ '{"name": "flat", "shape": "box", "size": [1, 1], "mass": 1, "drag_area": 0},'
			+ '{"name": "odd", "shape": "cone", "size": [1, 1, 1], "mass": 1, "drag_area": 0}, 7]')
	file.close()
	var kinds := ObjectList.load_file(path)
	DirAccess.remove_absolute(path)
	_check(kinds.size() == 1 and kinds[0].name == "ok", "only the valid entry: %d" % kinds.size())
	return true
