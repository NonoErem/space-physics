# The zoom and the stars in the running game. Run headless:
# godot --headless --fixed-fps 60 --path godot --script res://tests/view_scene_test.gd
extends SceneTree

const ErrorCounter := preload("res://tests/error_counter.gd")

var _failures := 0
var _errors := ErrorCounter.new()
var _main: Node
var _frames := 0


func _initialize() -> void:
	OS.add_logger(_errors)
	_main = load("res://main.tscn").instantiate()
	root.add_child(_main)


func _physics_process(_delta: float) -> bool:
	_frames += 1
	var camera: Camera3D = _main.get("_character").camera
	match _frames:
		10:
			_check(camera.fov == 75.0 and _main.get("_stars").strength() == 1.0, "stars in space")
			_button(true)
		15:
			# Ten times closer: the tangent of half the angle is a tenth.
			var times := tan(deg_to_rad(37.5)) / tan(deg_to_rad(camera.fov / 2.0))
			_check(absf(times - 10.0) < 0.001, "zoomed %f times" % times)
			_check(_main.get("_character").zoom == 10.0, "and looking slower")
			_button(false)
		20:
			_check(camera.fov == 75.0 and _main.get("_character").zoom == 1.0, "back")
			# At the surface of Cradle, on the side facing the sun.
			var ship: Node3D = _main.get_node("Ship")
			var state: RefCounted = ship.get_state()
			var sun: RefCounted = ship.planets[0]
			var cradle: RefCounted = ship.planets[1]
			var up := Vector3(sun.x - cradle.x, sun.y - cradle.y, sun.z - cradle.z).normalized()
			state.x = cradle.x + up.x * (cradle.radius + 100.0)
			state.y = cradle.y + up.y * (cradle.radius + 100.0)
			state.z = cradle.z + up.z * (cradle.radius + 100.0)
			ship.match_reference()
		30:
			_check(_main.get("_stars").strength() == 0.0, "none by day: %f" % _main.get("_stars").strength())
			_main.call("_set_seated", true)  # the map is read from the seat
			_main.set("_map_open", true)
			_button(true)
		40:
			var seat: Camera3D = _main.get_viewport().get_camera_3d()
			_check(_main.get("_map").visible and seat.fov == 75.0 and _main.get("_character").zoom == 1.0,
					"no zoom on the map")
			_button(false)
			_check(_errors.count == 0 and _errors.script_count == 0, "errors")
			print("OK" if _failures == 0 else "FAIL: %d check(s)" % _failures)
			quit(0 if _failures == 0 else 1)
			return true
	return false


func _check(passed: bool, what: String) -> void:
	if not passed:
		_failures += 1
		print("FAIL ", what)


func _button(pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_RIGHT
	event.pressed = pressed
	event.button_mask = MOUSE_BUTTON_MASK_RIGHT if pressed else 0
	Input.parse_input_event(event)
