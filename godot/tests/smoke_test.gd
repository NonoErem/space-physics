# Checks that the ship node passes state both ways.
# Run: godot --headless --path godot --script res://tests/smoke_test.gd
extends SceneTree

const ErrorCounter := preload("res://tests/error_counter.gd")
const FRAMES := 60

var _straight: Node3D
var _yawing: Node3D
var _rotated: Node3D
var _cruiser: Node3D
var _blocked: Node3D
const Planet := preload("res://core/planet.gd")
var _frames := 0
var _errors := ErrorCounter.new()
var _ship_script: GDScript


func _initialize() -> void:
	OS.add_logger(_errors)
	# Loaded here instead of with preload: if the ship scripts do not compile,
	# this test must still run, so that it can fail instead of hanging.
	_ship_script = load("res://ship_node.gd")
	if _ship_script == null or not _ship_script.can_instantiate() or _errors.count > 0:
		printerr("FAIL: the ship scripts do not load")
		quit(1)
		return
	_straight = _spawn(Transform3D.IDENTITY, 0.0)
	_yawing = _spawn(Transform3D.IDENTITY, 1.0)
	# Starts away from the origin, turned a quarter turn to the left (nose to -X).
	_rotated = _spawn(Transform3D(Basis(Vector3.UP, PI / 2.0), Vector3(10, 20, 30)), 0.0)
	_cruiser = _spawn(Transform3D.IDENTITY, 0.0)
	_cruiser.cruising = true
	# A planet straight ahead whose ground this ship starts on (4 m under it).
	var wall: Array[Planet] = [Planet.new("wall", 0, 0, -11000.0, 10996.0)]
	_blocked = _spawn(Transform3D.IDENTITY, 0.0)
	_blocked.planets = wall


func _spawn(start: Transform3D, yaw: float) -> Node3D:
	var ship: Node3D = _ship_script.new()
	ship.transform = start
	root.add_child(ship)
	ship.set_controls(1.0, 0.0, yaw, 0.0)
	return ship


func _physics_process(_delta: float) -> bool:
	# Also ends the run if an error stops it from reaching the checks below.
	if _errors.count > 0:
		printerr("FAIL: engine or script error, see above")
		quit(1)
		return true
	_frames += 1
	if _frames == 1:
		# An unusable start transform: reported once, and the node still reset.
		var broken := _spawn(Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ONE), 0.0)
		if broken.transform != Transform3D.IDENTITY or _errors.count != 1:
			printerr("FAIL: an unusable start transform is not reported and reset")
			quit(1)
			return true
		broken.free()
		_errors.count = 0
	if _frames < FRAMES:
		return false

	var straight: RefCounted = _straight.get_state()
	var ok := _check("flies forward", _straight.get_speed() > 20.0 and straight.z < -10.0
			and absf(straight.x) < 0.001 and absf(straight.y) < 0.001)
	var heading: Vector3 = _yawing.get_state().orientation * Vector3.FORWARD
	ok = _check("positive yaw turns right", heading.x > 0.5) and ok
	var rotated: RefCounted = _rotated.get_state()
	ok = _check("keeps its start transform", rotated.x < 0.0
			and absf(rotated.y - 20.0) < 0.001 and absf(rotated.z - 30.0) < 0.001) and ok
	ok = _check("node stays still at the origin", _rotated.transform == Transform3D.IDENTITY) and ok

	ok = _check("passes cruise to the model", _cruiser.get_speed() > 1000.0) and ok
	ok = _check("passes planets to the model", absf(_blocked.get_state().z) < 0.01) and ok

	for ship in [_straight, _yawing, _rotated, _cruiser, _blocked]:
		ship.queue_free()
	quit(0 if ok else 1)
	return false


func _check(what: String, passed: bool) -> bool:
	print("%s: %s" % ["PASS" if passed else "FAIL", what])
	return passed
