# Docks and undocks in the real scene, using key presses.
# Run: godot --headless --path godot --script res://tests/dock_scene_test.gd
extends SceneTree

const ErrorCounter := preload("res://tests/error_counter.gd")

var _errors := ErrorCounter.new()
var _main: Node
var _step := 0
var _failures := 0


func _initialize() -> void:
	OS.add_logger(_errors)
	var scene: PackedScene = load("res://main.tscn")
	_main = scene.instantiate()
	root.add_child(_main)


func _check(passed: bool, what: String) -> void:
	print("%s: %s" % ["PASS" if passed else "FAIL", what])
	if not passed:
		_failures += 1


func _key(code: Key) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventKey.new()
		event.physical_keycode = code
		event.pressed = pressed
		Input.parse_input_event(event)
	Input.flush_buffered_events()


# One action per frame.
func _process(_delta: float) -> bool:
	if _errors.count > 0:
		printerr("FAIL: engine or script error, see above")
		quit(1)
		return true
	var ship: Node3D = _main.get_node("Ship")
	var prompt: Label = _main.get("_prompt")
	_step += 1
	match _step:
		2:
			var character: Node3D = _main.get("_character")
			character.position.z = -2.5  # next to the seat
			_key(KEY_R)
			_check(_main.get("_seated"), "R sits down next to the seat")
		3:
			_key(KEY_F)
			_check(ship.docked_at == null, "cannot dock far from a station")
			var station: RefCounted = ship.stations[0]
			var state: RefCounted = ship.get_state()
			state.x = station.x
			state.y = station.y
			state.z = station.z + 300.0
			ship.match_reference()
			ship.cruising = true
		5:
			_key(KEY_F)
			_check(ship.docked_at != null, "F docks near the station")
			_check(not ship.cruising and ship.get_speed() == 0.0, "docking leaves cruise and stops")
			_key(KEY_R)
			_check(_main.get("_seated"), "cannot stand up while docked")
			_key(KEY_V)
			_check(_main.get_node("Ship/Exterior").visible, "V looks from outside while docked")
			_key(KEY_V)
		7:
			_key(KEY_SPACE)
			_check(not ship.cruising, "cruise is ignored while docked")
		9:
			_check(prompt.text.begins_with("Docked at"), "the screen says so: " + prompt.text)
			_key(KEY_F)
		11:
			_check(ship.docked_at == null and not prompt.text.begins_with("Docked"), "F undocks")
			_key(KEY_F)
		13:
			_check(ship.docked_at != null, "can dock again")
			_key(KEY_F)
		19:
			_check(ship.docked_at == null, "and undock again")
			_key(KEY_SPACE)
			_key(KEY_G)
		21:
			_check(not ship.assisted and not ship.cruising and _main.get("_throttle") == 0.0,
					"G turns assist off, leaves cruise and cuts the throttle")
			_key(KEY_SPACE)
			_key(KEY_SPACE)
		23:
			_check(not ship.cruising and _main.get("_throttle") == 0.0,
					"leaving cruise without assist cuts the thrust")
			ship.get_state().drive_active = false
			ship.match_reference()
			ship.get_state().y += 5000.0  # clear of the station, still near Ember
		40:
			_check(ship.get_speed() > 0.1, "the node passes assist off to the model: it falls")
			quit(0 if _failures == 0 else 1)
	return false
