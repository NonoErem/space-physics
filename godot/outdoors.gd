# What can be walked on and bumped into outside a landed ship. It sits in the
# ship's frame, where a landed ship and the ground around it stand still. No game
# rules here.
extends Node3D

const Surface := preload("res://core/surface.gd")

const LAYER := 2  # physics layer, apart from the ship's inside
const SPACING := 8.0  # m between ground heights
const CELLS := 280    # across: 2240 m, beyond how far the player may go
const HEADROOM := 2.3  # m: lower than this under the hull is closed off
const SIDES := 16      # flat faces around the hull's shape

var _tip := Vector3.ZERO  # the hull, a cone pointing along -Z
var _length := 0.0
var _radius := 0.0
var _parts: Array[AABB] = []  # the space each part of the ship takes

var _body := StaticBody3D.new()
var _ground := CollisionShape3D.new()
var _under_hull := CollisionShape3D.new()
var _made_for := Vector2.ZERO  # the radius and ground height of the shapes


func _init() -> void:
	_body.collision_layer = LAYER
	_body.collision_mask = 0
	add_child(_body)
	_body.add_child(_ground)
	_body.add_child(_under_hull)


# The hull, wings and legs of the ship as seen from outside.
func add_ship(exterior: Node3D) -> void:
	for child in exterior.get_children():
		var part := child as MeshInstance3D
		if part == null:
			continue
		var shape := CollisionShape3D.new()
		var cone := part.mesh as CylinderMesh
		if cone != null:
			shape.shape = _cone_shape(cone)
		else:
			shape.shape = part.mesh.create_convex_shape()
		shape.transform = part.transform
		_body.add_child(shape)
		_parts.append(part.transform * part.mesh.get_aabb())
		if cone != null:
			_tip = part.transform * Vector3(0.0, cone.height / 2.0, 0.0)
			_length = cone.height
			_radius = cone.bottom_radius


# Few faces, all on the drawn surface: with many, a player can jam.
func _cone_shape(cone: CylinderMesh) -> ConvexPolygonShape3D:
	var points := PackedVector3Array([Vector3(0.0, cone.height / 2.0, 0.0)])
	for i in SIDES:
		var around := TAU * i / SIDES
		points.append(Vector3(cos(around) * cone.bottom_radius, -cone.height / 2.0,
				sin(around) * cone.bottom_radius))
	var shape := ConvexPolygonShape3D.new()
	shape.points = points
	return shape


# Under the back of the hull the headroom is about the player's height, and the
# slope would press them into the ground until they jam. That space is filled,
# out to the feet standing there, leaving no nooks to jam in either. It reaches
# up to the hull's axis, too high to jump onto.
func _close_under_hull(ground_height: float) -> void:
	# How far under the hull's axis the filled space starts.
	var depth := _tip.y - ground_height - HEADROOM
	if depth <= 0.0 or depth >= _radius:
		_under_hull.shape = null
		return
	var points := PackedVector3Array()
	for i in 9:
		var radius := lerpf(depth, _radius, i / 8.0)  # of the hull there
		var z := _tip.z + _length * radius / _radius
		var half := sqrt(radius * radius - depth * depth)
		for x: float in [-half, half]:
			points.append(Vector3(x, ground_height - 1.0, z))  # into the ground
			points.append(Vector3(x, _tip.y, z))
	var start := _tip.z + _length * depth / _radius
	for part in _parts:
		if part.position.y <= ground_height + 0.05 and part.position.z > start:  # a rear foot
			for x: float in [part.position.x, part.end.x]:
				for z: float in [part.position.z, part.end.z]:
					points.append(Vector3(x, ground_height - 1.0, z))
					points.append(Vector3(x, _tip.y, z))
	var shape := ConvexPolygonShape3D.new()
	shape.points = points  # the shape is their convex hull
	_under_hull.shape = shape


# The ground of a planet of this radius, ground_height being where it is under
# the ship's centre (negative).
func set_ground(radius: float, ground_height: float) -> void:
	# Making it takes a while: not again for the same ground.
	if _made_for == Vector2(radius, ground_height):
		return
	_made_for = Vector2(radius, ground_height)
	var map := HeightMapShape3D.new()
	map.map_width = CELLS + 1
	map.map_depth = CELLS + 1
	var heights := PackedFloat32Array()
	for j in CELLS + 1:
		for i in CELLS + 1:
			var away := Vector2(i - CELLS / 2.0, j - CELLS / 2.0).length() * SPACING
			# In units of SPACING: the shape is scaled the same all round.
			heights.append(Surface.ground_drop(radius, away) / SPACING)
	map.map_data = heights
	_ground.shape = map
	_ground.scale = Vector3.ONE * SPACING
	_ground.position = Vector3(0.0, ground_height, 0.0)
	_close_under_hull(ground_height)
