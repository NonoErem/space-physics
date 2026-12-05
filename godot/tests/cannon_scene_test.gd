# The cannon in the running game: firing from the seat, the target, the readout.
# Run headless:
# godot --headless --fixed-fps 60 --path godot --script res://tests/cannon_scene_test.gd
extends SceneTree

const ErrorCounter := preload("res://tests/error_counter.gd")
const Gunnery := preload("res://core/gunnery.gd")

var _failures := 0
var _errors := ErrorCounter.new()
var _main: Node
var _steps: Array[Callable] = []
var _step := 0
var _frames := 0  # in this step
var _total := 0
var _from := 0.0


func _initialize() -> void:
	OS.add_logger(_errors)
	_main = load("res://main.tscn").instantiate()
	root.add_child(_main)
	_steps = [_on_foot, _shoot_target, _held_fire, _warp, _orbit, _landed]


func _physics_process(_delta: float) -> bool:
	_total += 1
	if _errors.count > 0 or _errors.script_count > 0 or _total > 6000:
		print("FAIL: errors, or the test did not finish (step %d)" % _step)
		quit(1)
		return true
	if _total < 5:
		return false
	if _steps[_step].call():
		_step += 1
		_frames = 0
		if _step == _steps.size():
			print("OK" if _failures == 0 else "FAIL: %d check(s)" % _failures)
			quit(0 if _failures == 0 else 1)
			return true
	else:
		_frames += 1
	return false


func _check(passed: bool, what: String) -> void:
	if not passed:
		_failures += 1
		print("FAIL ", what)


func _ship() -> Node3D:
	return _main.get_node("Ship")


func _gunnery() -> Gunnery:
	return _ship().gunnery()


func _text() -> String:
	return _main.get_node("Hud/Label").text


func _press(code: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = true
	_main.call("_unhandled_key_input", event)


func _button(pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	Input.parse_input_event(event)


# Far out in empty space, at rest, so that nothing pulls much.
func _out() -> void:
	var state: RefCounted = _ship().get_state()
	var cradle: RefCounted = _ship().planets[1]
	state.landed_on = null
	state.x = cradle.x
	state.y = cradle.y + cradle.radius + 60000.0
	state.z = cradle.z
	state.orientation = Quaternion.IDENTITY
	_ship().match_reference()
	_ship().assisted = false
	_ship().cruising = false
	_main.set("_throttle", 0.0)


func _on_foot() -> bool:
	match _frames:
		0:
			_out()
			_button(true)
		10:
			_button(false)
			_check(_gunnery().fired == 0, "no cannon on foot")
			_main.call("_set_seated", true)
		20:
			_check("hold click to fire" in _text() and _main.get("_sight").visible, _text())
			return true
	return false


func _shoot_target() -> bool:
	match _frames:
		0:
			_out()
			_press(KEY_B)
		5:
			_check(_gunnery().target != null and "Target 500" in _text(), _text())
			_button(true)
		6:
			_button(false)
		12:
			_check(_gunnery().fired == 1 and _gunnery().shells.size() == 1, "one shot: %d" % _gunnery().fired)
			_check("Fired 1: 0.05 m/s" in _text() and "Last shell:" in _text(), _text())
		60:
			_check(_gunnery().report.begins_with("Hit the target"), _gunnery().report)
			_check(_gunnery().report in _text(), _text())
			print(_gunnery().report)
			return true
	return false


# A second of holding gives about five shots, and the ship goes slower for it.
func _held_fire() -> bool:
	match _frames:
		0:
			_out()
			_from = _along()
			_button(true)
		60:
			_button(false)
		90:
			var shots := _gunnery().fired - 1
			_check(shots == 5, "%d shots in a second" % shots)
			# Falling at the same time: only the way along the nose is compared.
			var gained := _along() - _from
			_check(absf(gained - 0.05 * shots) < 0.02, "pushed back %f m/s" % gained)
			return true
	return false


# The ship's speed along +Z beside Cradle, which itself moves round the sun.
func _along() -> float:
	return _ship().get_state().vz - _ship().planets[1].vz


func _warp() -> bool:
	match _frames:
		0:
			_out()
			_press(KEY_PERIOD)
		5:
			_check(_ship().time_warp().factor() > 1, "time warp, %s" % _main.get("_warp_message"))
			_from = _gunnery().fired
			_button(true)
		15:
			_button(false)
			_check(_gunnery().fired == int(_from), "no firing in time warp")
			_press(KEY_COMMA)
		20:
			return true
	return false


# Level and fast enough, a shell goes round the planet.
func _orbit() -> bool:
	match _frames:
		0:
			_out()
			_button(true)
		2:
			_button(false)
		10:
			var shell: RefCounted = _gunnery().shells[-1]
			var cradle: RefCounted = _ship().planets[1]
			var radius: float = Vector3(shell.x - cradle.x, shell.y - cradle.y, shell.z - cradle.z).length()
			shell.vx = cradle.vx + sqrt(cradle.surface_gravity * cradle.radius * cradle.radius / radius)
			shell.vy = cradle.vy
			shell.vz = cradle.vz
		20:
			_check("in orbit around Cradle" in _text(), _text())
			return true
	return false


func _landed() -> bool:
	var state: RefCounted = _ship().get_state()
	match _frames:
		0:
			var cradle: RefCounted = _ship().planets[1]
			state.landed_on = null
			state.x = cradle.x
			state.y = cradle.y + cradle.radius + 4.0
			state.z = cradle.z
			state.orientation = Quaternion.IDENTITY
			_ship().match_reference()
		60:
			_check(state.landed_on != null, "landed")
			_from = _gunnery().fired
			_button(true)
			_button(false)  # a press shorter than a step still counts
		120:
			_check(_gunnery().fired == int(_from) + 1, "fired on the ground")
			_check(state.landed_on != null, "the gear takes the recoil")
			return true
	return false
