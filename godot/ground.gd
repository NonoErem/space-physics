# The surface of a planet close up. No game rules here.
#
# The whole-planet sphere is too coarse near the ground (its flat faces sit up to
# 30 m below the true surface). This mesh covers the same planet with rings that
# are metres apart under the ship and kilometres apart far away. Its vertices
# are computed relative to an anchor point on the ground, in double precision,
# so that they stay exact. It is rebuilt when the ship has moved some way.
extends Node3D

const Planet := preload("res://core/planet.gd")

# Below this altitude, or this part of the radius if more, the plain sphere's
# flat faces would show. Higher up it is fine. It must stay low: the ground is
# drawn at its true distance while far things are drawn closer (view_math.gd), so
# its horizon has to be nearer than anything it should hide.
const SHOW_BELOW := 20000.0  # m
const SHOW_BELOW_OF_RADIUS := 0.01
# ...but not so high that the horizon is farther than this: on a giant the ground
# would reach past the stars and the cameras.
const MOST_HORIZON := 900000.0  # m
const RINGS := 64
const SEGMENTS := 128
const FIRST_RING := 2.0      # m
const MIN_REBUILD := 40.0    # m moved over the ground
const ROCK_CELL := 20.0      # m, at most one rock in each cube this size
const ROCK_RANGE := 200.0
const ROCKS_BELOW := 500.0

var _surface := MeshInstance3D.new()
var _rocks := MultiMeshInstance3D.new()
var _noise := FastNoiseLite.new()
var _planet: Planet
# The anchor, from the planet's centre, in the planet's own turning coordinates
# (double precision).
var _ax := 0.0
var _ay := 0.0
var _az := 0.0
var _built_height := 0.0


func _init() -> void:
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.roughness = 1.0
	_surface.material_override = material
	add_child(_surface)

	var cube := BoxMesh.new()
	var stone := StandardMaterial3D.new()
	stone.albedo_color = Color(0.45, 0.42, 0.4)
	cube.material = stone
	var rocks := MultiMesh.new()
	rocks.transform_format = MultiMesh.TRANSFORM_3D
	rocks.mesh = cube
	_rocks.multimesh = rocks
	add_child(_rocks)
	_noise.frequency = 1.0
	visible = false


# The altitude below which the detailed ground is shown.
static func show_height(planet: Planet) -> float:
	return minf(maxf(SHOW_BELOW, planet.radius * SHOW_BELOW_OF_RADIUS),
			MOST_HORIZON * MOST_HORIZON / (2.0 * planet.radius))


# Call every frame with the planet below (or null) and the ship's position.
# Returns whether this mesh now stands in for the planet's sphere.
func update(planet: Planet, color: Color, x: float, y: float, z: float) -> bool:
	if planet == null or planet.altitude(x, y, z) > show_height(planet):
		visible = false
		return false
	var own := planet.turned(x - planet.x, y - planet.y, z - planet.z, -planet.spin_angle)
	var dx := own[0]
	var dy := own[1]
	var dz := own[2]
	var distance := sqrt(dx * dx + dy * dy + dz * dz)
	if distance == 0.0:
		visible = false
		return false
	var scale_to_ground := planet.radius / distance
	var gx := dx * scale_to_ground
	var gy := dy * scale_to_ground
	var gz := dz * scale_to_ground
	var height := distance - planet.radius
	var moved := sqrt(pow(gx - _ax, 2) + pow(gy - _ay, 2) + pow(gz - _az, 2))
	if planet != _planet or moved > maxf(MIN_REBUILD, height * 0.1) \
			or (height < ROCKS_BELOW) != (_built_height < ROCKS_BELOW):
		_planet = planet
		_ax = gx
		_ay = gy
		_az = gz
		_built_height = height
		_build_surface(color)
		_build_rocks()
	# From the ship to the anchor, turned and subtracted in double precision.
	var anchor := planet.turned(_ax, _ay, _az, planet.spin_angle)
	position = Vector3(planet.x + anchor[0] - x, planet.y + anchor[1] - y, planet.z + anchor[2] - z)
	basis = Basis(Vector3(planet.axis_x, planet.axis_y, planet.axis_z).normalized(), planet.spin_angle)
	visible = true
	return true


func _build_surface(color: Color) -> void:
	var radius := _planet.radius
	var up := Vector3(_ax, _ay, _az).normalized()
	var side := up.cross(Vector3.RIGHT if absf(up.x) < 0.9 else Vector3.FORWARD).normalized()
	var other := up.cross(side)
	var anchor := Vector3(_ax, _ay, _az)

	var points := PackedVector3Array([Vector3.ZERO])
	var normals := PackedVector3Array([up])
	var colors := PackedColorArray([_shade(color, anchor, 0.0)])
	var first := FIRST_RING / radius  # angles seen from the planet's centre
	for ring in RINGS:
		var angle := first * pow(PI / first, float(ring) / (RINGS - 1))
		# cos(angle) - 1, written so that tiny angles keep their precision.
		var drop := -2.0 * pow(sin(angle / 2.0), 2)
		var out := sin(angle)
		for segment in SEGMENTS:
			var turn := TAU * segment / SEGMENTS
			var tangent := side * cos(turn) + other * sin(turn)
			var offset := up * (drop * radius) + tangent * (out * radius)
			points.append(offset)
			normals.append((up * (1.0 + drop) + tangent * out).normalized())
			colors.append(_shade(color, anchor + offset, angle * radius))

	# Triangles are clockwise seen from above, which Godot treats as the front.
	var indices := PackedInt32Array()
	for segment in SEGMENTS:
		var next := (segment + 1) % SEGMENTS
		indices.append_array([0, 1 + next, 1 + segment])
		for ring in RINGS - 1:
			var inner := 1 + ring * SEGMENTS
			var outer := inner + SEGMENTS
			indices.append_array([inner + segment, outer + next, outer + segment,
					inner + segment, inner + next, outer + next])

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_surface.mesh = mesh


# Patches that stay put on the planet. Each size fades out where the rings get
# too far apart to draw it.
func _shade(color: Color, at: Vector3, away: float) -> Color:
	var fine := _noise.get_noise_3dv(at / 25.0) * clampf(1.0 - away / 300.0, 0.0, 1.0)
	var broad := _noise.get_noise_3dv(at / 2500.0) * clampf(1.0 - away / 30000.0, 0.0, 1.0)
	var light := 1.0 + 0.5 * fine + 0.35 * broad
	return Color(color.r * light, color.g * light, color.b * light)


# The same cube of ground always holds the same rock.
func _build_rocks() -> void:
	var transforms: Array[Transform3D] = []
	if _built_height < ROCKS_BELOW:
		var centre := Vector3i(floori(_ax / ROCK_CELL), floori(_ay / ROCK_CELL), floori(_az / ROCK_CELL))
		var reach := ceili(ROCK_RANGE / ROCK_CELL)
		var random := RandomNumberGenerator.new()
		for i in range(-reach, reach + 1):
			for j in range(-reach, reach + 1):
				for k in range(-reach, reach + 1):
					var cell := centre + Vector3i(i, j, k)
					var px := (cell.x + 0.5) * ROCK_CELL
					var py := (cell.y + 0.5) * ROCK_CELL
					var pz := (cell.z + 0.5) * ROCK_CELL
					var length := sqrt(px * px + py * py + pz * pz)
					# Only cubes that the surface passes through.
					if absf(length - _planet.radius) > ROCK_CELL / 2.0:
						continue
					random.seed = hash(cell)
					px += random.randf_range(-0.5, 0.5) * ROCK_CELL
					py += random.randf_range(-0.5, 0.5) * ROCK_CELL
					pz += random.randf_range(-0.5, 0.5) * ROCK_CELL
					var to_ground := _planet.radius / sqrt(px * px + py * py + pz * pz)
					var at := Vector3(px * to_ground - _ax, py * to_ground - _ay, pz * to_ground - _az)
					if at.length() > ROCK_RANGE:
						continue
					var turn := Basis.from_euler(Vector3(random.randf(), random.randf(), random.randf()) * TAU)
					transforms.append(Transform3D(turn.scaled(Vector3.ONE * random.randf_range(0.3, 1.5)), at))
	var rocks := _rocks.multimesh
	rocks.instance_count = transforms.size()
	for i in transforms.size():
		rocks.set_instance_transform(i, transforms[i])
