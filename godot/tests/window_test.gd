# The cabin's windows: open to look through, solid to touch. Run headless:
# godot --headless --path godot --script res://tests/window_test.gd
extends SceneTree

const Interior := preload("res://interior.gd")
const ErrorCounter := preload("res://tests/error_counter.gd")

var _failures := 0
var _errors := ErrorCounter.new()
var _interior := Interior.new()
var _frames := 0


func _initialize() -> void:
	OS.add_logger(_errors)
	root.add_child(_interior)


func _physics_process(_delta: float) -> bool:
	_frames += 1
	if _frames < 3:
		return false  # the shapes take a frame to be in place
	# From inside to outside: through the middle of each window.
	var sides: Array[Array] = []
	for window in Interior.SIDE_WINDOWS:
		for x: float in [-1.0, 1.0]:
			var middle := window.get_center()
			sides.append(["side", Vector3(0, middle.y, middle.x), Vector3(x * 3.0, middle.y, middle.x)])
	var back := Interior.BACK_WINDOWS[0].get_center()
	var up := Interior.SKYLIGHTS[0].get_center()
	var down := Interior.FLOOR_WINDOWS[0].get_center()
	sides.append(["back", Vector3(back.x, back.y, 3.0), Vector3(back.x, back.y, 7.0)])
	sides.append(["skylight", Vector3(up.x, 0, up.y), Vector3(up.x, 3.0, up.y)])
	sides.append(["floor", Vector3(down.x, 0, down.y), Vector3(down.x, -3.0, down.y)])
	sides.append(["front", Vector3(0, 0.25, -3.0), Vector3(0, 0.25, -7.0)])
	for entry in sides:
		var from: Vector3 = entry[1]
		var to: Vector3 = entry[2]
		_check(not _hidden(from, to), "%s window is clear to %s" % [entry[0], to])
		_check(_solid(from, to), "%s window is solid at %s" % [entry[0], to])
	# Beside the windows there is wall to see.
	for entry: Array in [
			[Vector3(0, 0.2, -0.4), Vector3(3.0, 0.2, -0.4)],  # between side windows
			[Vector3(0, -0.9, 1.5), Vector3(-3.0, -0.9, 1.5)],  # under one
			[Vector3(1.6, 0.2, 3.0), Vector3(1.6, 0.2, 7.0)],
			[Vector3(1.5, 0, 0), Vector3(1.5, 3.0, 0)],
			[Vector3(0, 0, 2.0), Vector3(0, -3.0, 2.0)],  # where one starts
			[Vector3(0.8, 0, -3.6), Vector3(0.8, -3.0, -3.6)]]:  # beside the seat
		_check(_hidden(entry[0], entry[1]), "wall towards %s" % entry[1])
	_check(_errors.count == 0 and _errors.script_count == 0,
			"%d engine error(s), %d script error(s)" % [_errors.count, _errors.script_count])
	print("OK" if _failures == 0 else "FAIL: %d check(s)" % _failures)
	quit(0 if _failures == 0 else 1)
	return true


func _check(passed: bool, what: String) -> void:
	if not passed:
		_failures += 1
		print("FAIL ", what)


# Whether any part of the cabin is seen along the way.
func _hidden(from: Vector3, to: Vector3) -> bool:
	for child in _interior.get_children():
		var mesh := child as MeshInstance3D
		if mesh != null and (mesh.transform * mesh.get_aabb()).intersects_segment(from, to) != null:
			return true
	return false


func _solid(from: Vector3, to: Vector3) -> bool:
	var ray := PhysicsRayQueryParameters3D.create(from, to)
	return not _interior.get_world_3d().direct_space_state.intersect_ray(ray).is_empty()
