# Time warp in the running game. Run headless:
# godot --headless --path godot --script res://tests/warp_scene_test.gd
extends SceneTree

const ErrorCounter := preload("res://tests/error_counter.gd")

var _failures := 0
var _errors := ErrorCounter.new()
var _main: Node
var _frames := 0
var _angle := 0.0
var _ticks := 0  # physics steps at the start of the warp


func _initialize() -> void:
	OS.add_logger(_errors)
	_main = load("res://main.tscn").instantiate()
	root.add_child(_main)


func _check(passed: bool, what: String) -> void:
	if not passed:
		_failures += 1
		print("FAIL ", what)


func _press(code: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = true
	_main.call("_unhandled_key_input", event)


func _process(_delta: float) -> bool:
	_frames += 1
	if _errors.count > 0 or _errors.script_count > 0 or _frames > 2000:
		print("FAIL: errors, or the test did not finish")
		quit(1)
		return true
	if _frames < 5:
		return false
	var ship: Node3D = _main.get_node("Ship")
	var warp: RefCounted = ship.time_warp()
	var state: RefCounted = ship.get_state()
	var cradle: RefCounted = ship.planets[1]
	var label: Label = _main.get("_warp_label")
	match _frames:
		5:
			_main.call("_set_seated", true)
			# In orbit, assist still on.
			state.x = cradle.x
			state.y = cradle.y + cradle.radius + 30000.0
			state.z = cradle.z
			state.vx = cradle.vx
			state.vy = cradle.vy
			state.vz = cradle.vz - sqrt(9.8 * cradle.radius * cradle.radius / (cradle.radius + 30000.0))
			state.turn_y = 0.5
			_press(KEY_PERIOD)
			_check(warp.factor() == 1 and "No time warp: stop turning" in _main.get("_warp_message"),
					_main.get("_warp_message"))
			state.turn_y = 0.0
			_press(KEY_PERIOD)
		10:
			# x10 is allowed with assist on, anything faster is not.
			_check(warp.factor() == 10 and "TIME x10" in label.text, "x10 with assist: " + label.text)
			_press(KEY_PERIOD)
			_check(warp.factor() == 10 and "No faster time: switch assist off" in _main.get("_warp_message"),
					_main.get("_warp_message"))
			_press(KEY_G)
			_press(KEY_PERIOD)
			_angle = cradle.spin_angle
			_ticks = Engine.get_physics_frames()
		60:
			if Engine.get_physics_frames() - _ticks < 30:
				_frames -= 1  # wait for the physics, which is what moves time
				return false
			_check(warp.factor() == 100 and "TIME x100" in label.text, "warping: " + label.text)
			_check(fposmod(cradle.spin_angle - _angle, TAU) > 0.05, "Cradle turns fast")
			_press(KEY_COMMA)
			_check(warp.factor() == 10, "slower")
			_press(KEY_R)  # stands up: time stays fast
			ship.assisted = true
			_press(KEY_PERIOD)
			_check("sit down and switch assist off" in _main.get("_warp_message"), _main.get("_warp_message"))
			ship.assisted = false
			warp.level = 1
		70:
			_check(warp.factor() == 10 and "TIME x10" in label.text, "also on foot")
			_main.call("_set_seated", true)
			var click := InputEventMouseButton.new()
			click.button_index = MOUSE_BUTTON_LEFT
			click.pressed = true
			_main.call("_unhandled_input", click)
			_check("No firing" in _main.get("_warp_message"), _main.get("_warp_message"))
			click.pressed = false
			_main.call("_unhandled_input", click)
			# At rest at x10,000, there is no target to be had.
			var state_now: Variant = _main.get_node("Ship").get_state()
			state_now.landed_on = _main.get_node("Ship").planets[1]
			var level: int = warp.level
			warp.level = 4
			_press(KEY_B)
			_check("No target" in _main.get("_warp_message"), _main.get("_warp_message"))
			warp.level = level
			state_now.landed_on = null
			Input.parse_input_event(_held(KEY_E, true))
		80:
			_check(warp.factor() == 1 and "Time back to normal" in label.text, "steering ends it: " + label.text)
			Input.parse_input_event(_held(KEY_E, false))
			_check(_errors.count == 0 and _errors.script_count == 0,
					"%d engine error(s), %d script error(s)" % [_errors.count, _errors.script_count])
			print("OK" if _failures == 0 else "FAIL: %d check(s)" % _failures)
			quit(0 if _failures == 0 else 1)
	return false


func _held(code: Key, pressed: bool) -> InputEventKey:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = pressed
	return event
