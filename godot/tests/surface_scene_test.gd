# Going outside in the running game. Run headless:
# godot --headless --path godot --script res://tests/surface_scene_test.gd
extends SceneTree

const ErrorCounter := preload("res://tests/error_counter.gd")
const Surface := preload("res://core/surface.gd")
# Lines of approach to the back of the hull, some of which once trapped the player.
const APPROACHES: Array[float] = [-2.4, -1.7, -1.0, -0.4, 0.3, 1.1, 1.8, 2.5]

var _failures := 0
var _errors := ErrorCounter.new()
var _main: Node
var _step := 0
var _waited := 0
var _total := 0
var _approach := 0
var _stopped_at := 0.0


func _initialize() -> void:
	OS.add_logger(_errors)
	_main = load("res://main.tscn").instantiate()
	root.add_child(_main)


func _check(passed: bool, what: String) -> void:
	if not passed:
		_failures += 1
		print("FAIL ", what)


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


# Puts the ship down on top of a planet.
func _land(planet: RefCounted) -> void:
	var ship: Node3D = _main.get_node("Ship")
	var state: RefCounted = ship.get_state()
	state.landed_on = null
	state.x = planet.x
	state.y = planet.y + planet.radius + 4.0
	state.z = planet.z
	ship.match_reference()


func _next() -> void:
	_step += 1
	_waited = 0


# Moves on after this many physics frames.
func _after(frames: int) -> bool:
	_waited += 1
	if _waited < frames:
		return false
	_next()
	return true


func _physics_process(_delta: float) -> bool:
	_total += 1
	if _errors.count > 0 or _errors.script_count > 0 or _total > 6000:
		print("FAIL: errors, or the test did not finish (step %d)" % _step)
		quit(1)
		return true
	if _total < 5:
		return false
	var ship: Node3D = _main.get_node("Ship")
	var state: RefCounted = ship.get_state()
	var character: CharacterBody3D = _main.get("_character")
	var exterior: Node3D = _main.get_node("Ship/Exterior")
	var label: Label = _main.get_node("Hud/Label")
	var prompt: Label = _main.get("_prompt")
	var door := Vector3(0.0, -1.29, 4.3)
	match _step:
		0:
			character.position = door
			_press(KEY_F)
			_check(_main.get("_on_planet") == null, "no way out in flight")
			_land(ship.planets[1])
			_next()
		1:
			if _after(30):
				_check(state.landed_on == ship.planets[1], "landed on Cradle")
				character.position = Vector3(0.0, -1.29, 0.0)
				_press(KEY_F)
				_check(_main.get("_on_planet") == null, "only from the back of the cabin")
				character.position = door
				# Not while tilted, and going out ends a time warp.
				state.orientation = Quaternion(Vector3.FORWARD, 0.1)
				_press(KEY_F)
				_check(_main.get("_on_planet") == null, "not while tilted")
				_hold(KEY_SPACE, true)  # already down on the way out: it must not jump
		2:
			if _after(30):
				_check("go outside" in prompt.text, "the prompt: " + prompt.text)
				_press(KEY_PERIOD)
				_check(ship.time_warp().factor() == 10, "warping before going out")
				_press(KEY_F)
				_check(_main.get("_on_planet") == ship.planets[1] and state.crew_outside, "outside")
		3:
			# Released a while before it is pressed again.
			if _waited == 30:
				_check(character.jump_time == 0.0, "a held key does not jump")
				_hold(KEY_SPACE, false)
			if _after(60):
				_check(character.is_on_floor() and absf(character.position.y + 4.0) < 0.05,
						"standing on the ground: %s" % character.position)
				_check(exterior.visible and character.camera.current, "sees the ship from outside")
				_check("Outside on Cradle" in label.text and "air" in label.text, label.text)
				_check("get back in" in prompt.text, prompt.text)
				_check(ship.time_warp().factor() == 1, "time is normal outside")
				var spot := character.position
				character.position = Vector3(0.0, -3.99, -3.6)  # under the seat's place
				_press(KEY_R)
				_check(not _main.get("_seated"), "no sitting from outside")
				character.position = spot
				_hold(KEY_UP, true)  # flight keys do nothing out here
				_press(KEY_PERIOD)
				_check(ship.time_warp().factor() == 1 and "get back in" in _main.get("_warp_message"), "no warp")
				_hold(KEY_SPACE, true)
		4:
			if _after(80):
				_hold(KEY_UP, false)
				_check(state.landed_on != null and _main.get("_throttle") == 0.0, "the ship stays put")
				_check(absf(character.jump_height - Surface.jump_height(9.8)) < 0.03
						and absf(character.jump_time - Surface.jump_time(9.8)) < 0.05,
						"a jump on Cradle: %f m, %f s" % [character.jump_height, character.jump_time])
				_check(character.is_on_floor() and "Last jump" in label.text, "down again, once: " + label.text)
				_hold(KEY_SPACE, false)
				# Walk into the ship's back.
				character.position = Vector3(APPROACHES[0], -3.99, 9.5)
				_hold(KEY_W, true)
		5:
			# Long enough to stop: against the hull, or past its edge against a foot.
			if _waited == 150:
				_hold(KEY_W, false)
				_stopped_at = character.position.z
				_check(_stopped_at > 4.5 and _stopped_at < 9.0, "the ship is solid: %s" % character.position)
				_hold(KEY_S, true)  # and one can always walk away again
			if _after(240):
				_hold(KEY_S, false)
				_check(character.position.z > _stopped_at + 1.5,
						"not stuck at x %f: %s" % [APPROACHES[_approach], character.position])
				_approach += 1
				if _approach < APPROACHES.size():
					_step = 5
					character.position = Vector3(APPROACHES[_approach], -3.99, 9.5)
					_hold(KEY_W, true)
					return false
				# From the nose, under the hull towards the rear feet.
				character.position = Vector3(-1.2, -3.99, -9.5)
				character.rotation.y = PI
				_hold(KEY_W, true)
		6:
			if _waited == 400:
				_hold(KEY_W, false)
				_stopped_at = character.position.z
				_hold(KEY_S, true)
			if _after(520):
				_hold(KEY_S, false)
				_check(character.position.z < _stopped_at - 1.5,
						"not stuck under the hull: %s" % character.position)
				# Slightly aslant into the back of the ship: it slides along.
				character.position = Vector3(1.0, -3.99, 8.5)
				character.rotation.y = deg_to_rad(10.0)
				_hold(KEY_W, true)
		7:
			if _waited == 60:
				_stopped_at = character.position.x
			if _after(180):
				_hold(KEY_W, false)
				_check(_stopped_at - character.position.x > 0.8,
						"slides along the ship: %f to %s" % [_stopped_at, character.position])
				character.rotation.y = 0.0
				character.position = Vector3(0.0, -3.99, Surface.RANGE - 1.0)
				_hold(KEY_S, true)
		8:
			if _after(120):
				_hold(KEY_S, false)
				var away := Vector2(character.position.x, character.position.z).length()
				_check(absf(away - Surface.RANGE) < 0.1, "no farther than the range: %f" % away)
				_check(character.is_on_floor(), "the ground is there: %s" % character.position)
				_check("as far as you may go" in label.text, label.text)
				_press(KEY_F)
				_check(_main.get("_on_planet") != null, "no getting in from there")
				character.position = Vector3(0.0, -3.99, 9.5)
				_press(KEY_F)
				_check(_main.get("_on_planet") == null and not state.crew_outside, "back in")
		9:
			if _after(30):
				_check(character.is_on_floor() and absf(character.position.y + 1.3) < 0.05,
						"on the cabin floor: %s" % character.position)
				_check(not exterior.visible and state.landed_on != null, "inside, still landed")
				_land(ship.planets[3])
		10:
			if _after(30):
				_check(state.landed_on == ship.planets[3], "landed on Thimble")
				character.position = door
				_press(KEY_F)
		11:
			if _after(60):
				_check(_main.get("_on_planet") == ship.planets[3] and "no air" in label.text, label.text)
				_check(character.is_on_floor(), "standing: %s" % character.position)
				_hold(KEY_SPACE, true)
		12:
			if _after(300):
				_hold(KEY_SPACE, false)
				_check(absf(character.jump_height - Surface.jump_height(1.6)) < 0.1
						and absf(character.jump_time - Surface.jump_time(1.6)) < 0.1,
						"a jump on Thimble: %f m, %f s" % [character.jump_height, character.jump_time])
				_check(_errors.count == 0 and _errors.script_count == 0,
						"%d engine error(s), %d script error(s)" % [_errors.count, _errors.script_count])
				print("OK" if _failures == 0 else "FAIL: %d check(s)" % _failures)
				quit(0 if _failures == 0 else 1)
	return false
