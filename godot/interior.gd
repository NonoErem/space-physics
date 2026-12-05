# The inside of the ship, built from plain boxes, in the ship's own frame (+X
# right, +Y up, -Z forward). The ship never moves or turns in the scene (main.gd
# turns the world instead), so "down" in here is always -Y.
extends Node3D

# Render layer of everything in here, so that the sun can leave it out.
const LAYER := 2
const FLOOR := -1.3  # height of the floor surface
const SEAT := Vector3(0.0, FLOOR, -3.6)
const SIT_RANGE := 1.5
const DOOR_FROM := 3.5  # the door is at the back: from here on
const ENTRY := Vector3(0.0, FLOOR + 0.01, 4.3)  # where one comes in
# Camera near distance in here. Much closer, with a far limit of 2000 km, the
# renderer runs out of precision and draws nothing at all.
const NEAR := 0.15
const SEATED_EYE := Vector3(0.0, -0.05, -3.55)

# Windows besides the front one: openings in a wall, floor or ceiling, as seen
# straight through it. The two coordinates are those along the surface.
const SIDE_WINDOWS: Array[Rect2] = [  # z, y
	Rect2(-3.9, -0.5, 2.8, 1.4), Rect2(0.3, -0.5, 2.8, 1.4)]
const BACK_WINDOWS: Array[Rect2] = [Rect2(-1.2, -0.5, 2.4, 1.4)]  # x, y
const SKYLIGHTS: Array[Rect2] = [Rect2(-1.0, -3.0, 2.0, 5.0)]     # x, z
const FLOOR_WINDOWS: Array[Rect2] = [Rect2(-0.9, -2.0, 1.8, 2.8)]  # x, z

const WALL_COLOR := Color(0.42, 0.45, 0.5)
const FLOOR_COLOR := Color(0.2, 0.21, 0.24)
const CONSOLE_COLOR := Color(0.12, 0.16, 0.22)
const SEAT_COLOR := Color(0.55, 0.25, 0.12)

# The pilot's view through the front window.
var seat_camera := Camera3D.new()

var _body := StaticBody3D.new()  # holds every collision shape


func _init() -> void:
	add_child(_body)

	# Floor, ceiling, sides and back.
	_pierced(Vector3(4.4, 0.2, 10.4), Vector3(0, FLOOR - 0.1, 0), FLOOR_COLOR, 0, 2, FLOOR_WINDOWS)
	_pierced(Vector3(4.4, 0.2, 10.4), Vector3(0, 1.4, 0), WALL_COLOR, 0, 2, SKYLIGHTS)
	for side: float in [-1.0, 1.0]:
		_pierced(Vector3(0.2, 2.6, 10.4), Vector3(side * 2.1, 0, 0), WALL_COLOR, 2, 1, SIDE_WINDOWS)
	_pierced(Vector3(4, 2.6, 0.2), Vector3(0, 0, 5.1), WALL_COLOR, 0, 1, BACK_WINDOWS)

	# The front is a frame around the window. One shape closes all of it.
	_mesh(Vector3(4, 0.8, 0.2), Vector3(0, -0.9, -5.1), WALL_COLOR)
	_mesh(Vector3(4, 0.3, 0.2), Vector3(0, 1.15, -5.1), WALL_COLOR)
	for side: float in [-1.0, 1.0]:
		_mesh(Vector3(0.25, 1.5, 0.2), Vector3(side * 1.875, 0.25, -5.1), WALL_COLOR)
	_shape(Vector3(4, 2.6, 0.2), Vector3(0, 0, -5.1))

	_solid(Vector3(2.4, 0.7, 0.5), Vector3(0, FLOOR + 0.35, -4.7), CONSOLE_COLOR)
	_solid(Vector3(0.6, 0.45, 0.6), SEAT + Vector3(0, 0.225, 0), SEAT_COLOR)
	_solid(Vector3(0.6, 0.9, 0.12), SEAT + Vector3(0, 0.9, 0.35), SEAT_COLOR)

	for z: float in [-2.5, 2.5]:
		var lamp := OmniLight3D.new()
		lamp.position = Vector3(0, 1.0, z)
		lamp.omni_range = 6.0
		lamp.light_energy = 0.8
		lamp.light_cull_mask = LAYER
		add_child(lamp)

	seat_camera.position = SEATED_EYE
	seat_camera.near = NEAR
	seat_camera.far = 2000000.0
	add_child(seat_camera)


# Whether someone standing here can reach the seat.
func can_sit(feet: Vector3) -> bool:
	return Vector2(feet.x - SEAT.x, feet.z - SEAT.z).length() <= SIT_RANGE


# Whether someone standing here can use the door.
func can_exit(feet: Vector3) -> bool:
	return feet.z >= DOOR_FROM


func _solid(size: Vector3, at: Vector3, color: Color) -> void:
	_mesh(size, at, color)
	_shape(size, at)


# A slab with windows: seen with openings, but one whole shape, so that nothing
# passes through. u and v are the axes (0 x, 1 y, 2 z) of the windows' rectangles,
# which must lie within the slab.
func _pierced(size: Vector3, at: Vector3, color: Color, u: int, v: int, windows: Array[Rect2]) -> void:
	_shape(size, at)
	# Cut along every window edge, and keep the pieces that are in no window.
	var along_u: Array[float] = [at[u] - size[u] / 2.0, at[u] + size[u] / 2.0]
	var along_v: Array[float] = [at[v] - size[v] / 2.0, at[v] + size[v] / 2.0]
	for window in windows:
		along_u.append_array([window.position.x, window.end.x])
		along_v.append_array([window.position.y, window.end.y])
	along_u.sort()
	along_v.sort()
	for i in along_u.size() - 1:
		for j in along_v.size() - 1:
			var piece := Rect2(along_u[i], along_v[j], along_u[i + 1] - along_u[i], along_v[j + 1] - along_v[j])
			var open := windows.any(func(window: Rect2) -> bool: return window.has_point(piece.get_center()))
			if open or piece.size.x < 0.001 or piece.size.y < 0.001:
				continue
			var part := size
			part[u] = piece.size.x
			part[v] = piece.size.y
			var middle := at
			middle[u] = piece.get_center().x
			middle[v] = piece.get_center().y
			_mesh(part, middle, color)


func _mesh(size: Vector3, at: Vector3, color: Color) -> void:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	var box := BoxMesh.new()
	box.size = size
	box.material = material
	var instance := MeshInstance3D.new()
	instance.mesh = box
	instance.position = at
	instance.layers = LAYER
	add_child(instance)


func _shape(size: Vector3, at: Vector3) -> void:
	var box := BoxShape3D.new()
	box.size = size
	var collision := CollisionShape3D.new()
	collision.shape = box
	collision.position = at
	_body.add_child(collision)
