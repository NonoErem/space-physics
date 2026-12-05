# The stars: points far behind everything, in fixed directions. Add under the
# World node. No game rules here.
extends MeshInstance3D

const COUNT := 4000
# Beyond anything else drawn, within the cameras' reach of 2000 km.
const DISTANCE := 1900000.0
const SIZE := 2.0  # pixels

var _material := StandardMaterial3D.new()


func _init() -> void:
	var random := RandomNumberGenerator.new()
	random.seed = 7  # the same sky every time
	var points := PackedVector3Array()
	var colors := PackedColorArray()
	for i in COUNT:
		# Even over the sphere: the height is uniform, and so is the angle round.
		var up := random.randf_range(-1.0, 1.0)
		var turn := random.randf() * TAU
		var out := sqrt(1.0 - up * up)
		points.append(Vector3(out * cos(turn), up, out * sin(turn)) * DISTANCE)
		# Many faint ones, few bright ones, from bluish to yellowish.
		var light := 0.25 + 0.75 * pow(random.randf(), 4.0)
		var warmth := random.randf_range(-0.12, 0.12)
		colors.append(Color(light * (1.0 + warmth), light, light * (1.0 - warmth)))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_COLOR] = colors
	var stars := ArrayMesh.new()
	stars.add_surface_from_arrays(Mesh.PRIMITIVE_POINTS, arrays)
	mesh = stars
	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_material.vertex_color_use_as_albedo = true
	_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_material.use_point_size = true
	_material.point_size = SIZE
	_material.render_priority = -1  # under the haze of an atmosphere
	material_override = _material


# 1 in space, 0 where the daylight of a sky drowns them.
func set_strength(strength: float) -> void:
	_material.albedo_color.a = clampf(strength, 0.0, 1.0)
	visible = strength > 0.0


func strength() -> float:
	return _material.albedo_color.a if visible else 0.0
