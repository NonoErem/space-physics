# The map in the running game. Run headless:
# godot --headless --path godot --script res://tests/map_scene_test.gd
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


func _check(passed: bool, what: String) -> void:
	if not passed:
		_failures += 1
		print("FAIL ", what)


# M and N are read by their letter, the other keys by their position.
func _press(code: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code if code != KEY_M and code != KEY_N else KEY_NONE
	event.pressed = true
	_main.call("_unhandled_key_input", event)


func _process(_delta: float) -> bool:
	_frames += 1
	if _errors.count > 0 or _errors.script_count > 0 or _frames > 100:
		print("FAIL: errors, or the test did not finish")
		quit(1)
		return true
	if _frames < 5:
		return false
	var map: Control = _main.get("_map")
	var label: Label = _main.get_node("Hud/Label")
	var ship: Node3D = _main.get_node("Ship")
	var state: RefCounted = ship.get_state()
	var cradle: RefCounted = ship.planets[1]
	match _frames:
		5:
			_check(not map.visible, "closed at the start")
			_press(KEY_M)
			_check(not _main.get("_map_open"), "not from outside the seat")
			_main.call("_set_seated", true)
			# In orbit around Cradle.
			state.x = cradle.x
			state.y = cradle.y + cradle.radius + 30000.0
			state.z = cradle.z
			ship.assisted = false
			state.vx = cradle.vx
			state.vy = cradle.vy
			state.vz = cradle.vz - sqrt(9.8 * cradle.radius * cradle.radius / (cradle.radius + 30000.0))
			_press(KEY_M)
		10:
			_check(map.visible and map.body == cradle, "M opens it, around Cradle")
			_check(map.path.get("end") == "orbit", "with the orbit: %s" % map.path.get("end"))
			_check("around Cradle" in map.title and "One orbit" in map.title, map.title)
			_check("M close the map" in label.text and not _main.get_node("Hud/Marker").visible, "readouts make room")
			_press(KEY_N)
		15:
			_check(map.wide and "whole system" in map.title, "N shows the system")
			_press(KEY_N)
			_press(KEY_R)
		20:
			_check(not map.visible, "hidden when standing")
			_main.call("_set_seated", true)  # without walking back to the seat
		25:
			_check(map.visible and not map.wide, "back with the seat")
			# Far from every planet: around the sun.
			state.x += 5000000.0
		30:
			_check(map.body == ship.planets[0] and not map.path.is_empty(), "the sun's path in open space")
			_press(KEY_M)
		35:
			_check(not map.visible, "M closes it")
			_press(KEY_N)
			_check(not map.wide, "N does nothing while closed")
			# Landed, there is no path to show.
			state.landed_on = cradle
			state.x = cradle.x
			state.y = cradle.y + cradle.radius + 4.0
			state.z = cradle.z
			ship.match_reference()
			_press(KEY_M)
		40:
			_check(map.path.is_empty() and "No path" in map.title, map.title)
			_check(_errors.count == 0 and _errors.script_count == 0,
					"%d engine error(s), %d script error(s)" % [_errors.count, _errors.script_count])
			print("OK" if _failures == 0 else "FAIL: %d check(s)" % _failures)
			quit(0 if _failures == 0 else 1)
	return false
