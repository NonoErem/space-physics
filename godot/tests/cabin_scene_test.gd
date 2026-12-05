# The gravity generator in the running game: floating, thrust, turning, landing,
# pushing off and throwing. Run headless:
# godot --headless --fixed-fps 60 --path godot --script res://tests/cabin_scene_test.gd
extends SceneTree

const ErrorCounter := preload("res://tests/error_counter.gd")
const LooseBody := preload("res://loose_body.gd")

const FLOOR := -1.3

var _failures := 0
var _errors := ErrorCounter.new()
var _main: Node
var _steps: Array[Callable] = []
var _step := 0
var _frames := 0  # in this step
var _total := 0
var _from := Vector3.ZERO


func _initialize() -> void:
	OS.add_logger(_errors)
	_main = load("res://main.tscn").instantiate()
	root.add_child(_main)
	_steps = [_with_generator, _in_orbit, _push_off, _throw, _thrust, _roll, _landed, _generator_back, _solid, _stranded, _hands]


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


func _character() -> CharacterBody3D:
	return _main.get("_character")


func _ball() -> LooseBody:
	return _main.get("_aboard").bodies()[0]


func _crate() -> LooseBody:
	return _main.get("_aboard").bodies()[1]


func _text() -> String:
	return _main.get_node("Hud/Label").text


func _key(code: Key, pressed: bool) -> InputEventKey:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = pressed
	return event


func _press(code: Key) -> void:
	_main.call("_unhandled_key_input", _key(code, true))


func _hold(code: Key, pressed: bool) -> void:
	Input.parse_input_event(_key(code, pressed))


# Puts the ball, crate and player at rest in fixed places.
func _arrange(player := Vector3(0.0, FLOOR + 0.01, 3.0)) -> void:
	var places: Array = [[_ball(), Vector3(1.2, 0.0, 0.0)], [_crate(), Vector3(-1.0, 0.0, 0.0)]]
	for place: Array in places:
		var body: LooseBody = place[0]
		body.position = place[1]
		body.rotation = Vector3.ZERO
		body.linear_velocity = Vector3.ZERO
		body.angular_velocity = Vector3.ZERO
	_character().position = player
	_character().velocity = Vector3.ZERO
	_character().rotation = Vector3.ZERO
	_character().camera.rotation = Vector3.ZERO


# Out of every planet's reach of air, coasting round Cradle with the engines off.
func _coast() -> void:
	var state: RefCounted = _ship().get_state()
	var cradle: RefCounted = _ship().planets[1]
	state.landed_on = null
	state.x = cradle.x
	state.y = cradle.y + cradle.radius + 15000.0
	state.z = cradle.z
	state.orientation = Quaternion.IDENTITY
	state.vx = cradle.vx + sqrt(cradle.surface_gravity * cradle.radius * cradle.radius / (cradle.radius + 15000.0))
	state.vy = cradle.vy
	state.vz = cradle.vz
	state.turn_x = 0.0
	state.turn_y = 0.0
	state.turn_z = 0.0
	_ship().assisted = false
	_ship().cruising = false
	_main.set("_throttle", 0.0)


func _with_generator() -> bool:
	if _frames < 90:
		return false
	_check(_ship().generator_on() and "Gravity generator ON" in _text(), _text())
	_check(absf(_ball().position.y - (FLOOR + 0.11)) < 0.03 and absf(_crate().position.y - (FLOOR + 0.25)) < 0.03,
			"they rest on the floor: %s, %s" % [_ball().position, _crate().position])
	return true


func _in_orbit() -> bool:
	if _frames == 0:
		_coast()
		_press(KEY_H)
		_arrange(Vector3(0.0, -0.9, 3.0))
	if _frames < 180:
		return false
	_check(not _ship().generator_on() and _character().is_floating(), "generator off")
	_check("you feel 0.00 g" in _text() and "Push off" in _text(), _text())
	_check(_ball().position.distance_to(Vector3(1.2, 0.0, 0.0)) < 0.02, "the ball floats: %s" % _ball().position)
	_check(_crate().position.distance_to(Vector3(-1.0, 0.0, 0.0)) < 0.02, "and the crate: %s" % _crate().position)
	_check(_character().position.distance_to(Vector3(0.0, -0.9, 3.0)) < 0.02,
			"and the player: %s" % _character().position)
	return true


func _push_off() -> bool:
	match _frames:
		0:
			_arrange()
		5:
			_hold(KEY_W, true)
		35:
			_hold(KEY_W, false)
			_check(_character().velocity.z < -0.5, "pushes off the floor: %s" % _character().velocity)
			_from = _character().velocity
		65:
			_check(_character().velocity.distance_to(_from) < 0.05, "and drifts on: %s" % _character().velocity)
			_hold(KEY_C, true)
		100:
			_hold(KEY_C, false)
			_check(_character().velocity.length() < 0.05, "holding on stops: %s" % _character().velocity)
			_hold(KEY_SPACE, true)
		130:
			_hold(KEY_SPACE, false)
			_check(_character().position.y > -0.95, "up: %s" % _character().position)
			_hold(KEY_CTRL, true)
		200:
			_hold(KEY_CTRL, false)
			_check(_character().position.y < -1.2, "and down: %s" % _character().position)
		205:
			# Floating into the crate: both are knocked, momentum kept.
			_arrange(Vector3(-1.0, -0.9, 2.0))
			_character().velocity = Vector3(0.0, 0.0, -1.0)
		400:
			var crate_speed := -_crate().linear_velocity.z
			_check(_crate().position.z < -0.5 and crate_speed > 0.2, "the crate is knocked on: %s" % _crate().position)
			var momentum := 10.0 * crate_speed - 80.0 * _character().velocity.z
			_check(momentum > 60.0 and momentum < 81.0, "momentum, less what air takes: %f" % momentum)
			return true
	return false


# A thrown thing goes straight, and the thrower the other way.
func _throw() -> bool:
	match _frames:
		0:
			_arrange(Vector3(0.0, -0.9, 3.0))
			var aboard: Node3D = _main.get("_aboard")
			aboard.held = _crate()
			_crate().set_held(true)
		10:
			var event := InputEventMouseButton.new()
			event.button_index = MOUSE_BUTTON_LEFT
			event.pressed = true
			_character().call("_unhandled_input", event)
			_check(_main.get("_aboard").held == null, "thrown")
			_check(_character().velocity.z > 0.5, "recoil: %s" % _character().velocity)
			_from = _crate().position
		40:
			_check(_crate().position.z < _from.z - 1.5 and absf(_crate().position.y - _from.y) < 0.1,
					"straight on: %s to %s" % [_from, _crate().position])
			return true
	return false


func _thrust() -> bool:
	match _frames:
		0:
			_coast()
			_arrange(Vector3(0.0, -0.9, 0.0))
			_main.set("_throttle", 1.0)
		400:  # the ball bounces a while first
			_check("you feel 2.55 g" in _text(), _text())
			for body: LooseBody in [_ball(), _crate()]:
				_check(body.position.z > 4.5 and body.position.z < 5.0, "%s on the back wall: %s" % [body.kind.name, body.position])
			_check(_character().position.z > 4.5 and _character().position.z < 5.0,
					"and the player: %s" % _character().position)
			_main.set("_throttle", 0.0)
		410:
			return true
	return false


func _roll() -> bool:
	if _frames == 0:
		_coast()
		_arrange()
		_ship().get_state().turn_z = 1.0
	if _frames < 400:
		return false
	# Flung outwards, to the walls, floor or ceiling.
	for body: LooseBody in [_ball(), _crate()]:
		var at := body.position
		_check(absf(at.x) > 1.5 or absf(at.y) > 0.9, "%s flung out: %s" % [body.kind.name, at])
		_check(absf(at.x) < 2.0 and at.y > FLOOR and at.y < 1.3 and absf(at.z) < 5.0, "but inside: %s" % at)
	_ship().get_state().turn_z = 0.0
	return true


func _landed() -> bool:
	var state: RefCounted = _ship().get_state()
	if _frames == 0:
		var thimble: RefCounted = _ship().planets[3]
		_coast()
		state.y = thimble.y + thimble.radius + 4.0
		state.x = thimble.x
		state.z = thimble.z
		_ship().assisted = true
		_ship().match_reference()
		_arrange(Vector3(0.0, -0.9, 3.0))
	if _frames < 500:
		return false
	_check(state.landed_on != null and "you feel 0.16 g" in _text(), _text())
	_check("Space jump" in _text() and not "Push off" in _text(), _text())
	_check(absf(_crate().position.y - (FLOOR + 0.25)) < 0.05, "the crate lies on the floor: %s" % _crate().position)
	_check(absf(_character().position.y - FLOOR) < 0.05, "and the player stands: %s" % _character().position)
	if _frames == 500:
		_from = _character().position
	return true


func _generator_back() -> bool:
	match _frames:
		0:
			_hold(KEY_S, true)
		90:
			_hold(KEY_S, false)
			_check(_character().position.z > _from.z + 0.5, "walks in low gravity: %s" % _character().position)
			_coast()
			_arrange(Vector3(0.0, -0.8, 3.0))
		100:
			_press(KEY_H)
		190:
			_check(_ship().generator_on(), "on again")
			_check(absf(_character().position.y - FLOOR) < 0.05, "back on the floor: %s" % _character().position)
			_check(absf(_crate().position.y - (FLOOR + 0.25)) < 0.05, "the crate too: %s" % _crate().position)
			return true
	return false


# Walking into the crate against the back wall: it is not walked through.
func _solid() -> bool:
	match _frames:
		0:
			_arrange(Vector3(0.0, FLOOR + 0.01, 3.0))
			_character().rotation.y = PI  # facing the back
			_crate().position = Vector3(0.0, FLOOR + 0.25, 4.74)
		20:
			_hold(KEY_W, true)
		120:
			_hold(KEY_W, false)
			_check(_character().position.z < 4.3, "stopped by the crate: %s" % _character().position)
			_check(_crate().position.z > 4.6 and _crate().position.z < 4.8, "crate: %s" % _crate().position)
			return true
	return false


# At rest in the middle, out of reach of everything, one can still get away.
func _stranded() -> bool:
	match _frames:
		0:
			_coast()
			_press(KEY_H)
			_arrange(Vector3(0.0, -0.9, 0.0))
		30:
			_check(_character().position.distance_to(Vector3(0.0, -0.9, 0.0)) < 0.01, "at rest mid-air")
			_hold(KEY_CTRL, true)
		150:
			_hold(KEY_CTRL, false)
			_check(_character().position.y < -1.0, "swims down: %s" % _character().position)
			return true
	return false


# Taking and putting down, letting go on sitting or going out, and H outside.
func _hands() -> bool:
	var aboard: Node3D = _main.get("_aboard")
	match _frames:
		0:
			_press(KEY_H)  # on again
			_arrange(Vector3(-1.0, FLOOR + 0.01, 1.2))
			_crate().position = Vector3(-1.0, FLOOR + 0.25, 0.0)
		60:
			_character().camera.rotation.x = deg_to_rad(-50.0)
		70:
			_press(KEY_E)
			_check(aboard.held == _crate(), "takes the crate")
		80:
			_press(KEY_E)
			_check(aboard.held == null, "and puts it down")
			_press(KEY_E)
		90:
			_character().position = Vector3(0.0, FLOOR + 0.01, -2.8)
			_press(KEY_R)
			_check(_main.get("_seated") and aboard.held == null and not _crate().freeze, "sitting lets go")
			_press(KEY_R)
		100:
			_land_ship()
		200:
			_arrange(Vector3(0.0, FLOOR + 0.01, 4.3))
			aboard.held = _crate()
			_crate().set_held(true)
			_press(KEY_F)
			_check(_main.get("_on_planet") != null and aboard.held == null, "going out lets go")
		230:
			_press(KEY_H)
			_check(_ship().generator_on(), "no switching from outside")
			return true
	return false


func _land_ship() -> void:
	var state: RefCounted = _ship().get_state()
	var cradle: RefCounted = _ship().planets[1]
	_coast()
	state.x = cradle.x
	state.y = cradle.y + cradle.radius + 4.0
	state.z = cradle.z
	_ship().assisted = true
	_ship().match_reference()

