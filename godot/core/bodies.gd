# Moves the sun, planets and moons: every body pulls every other. Their paths
# are not worked out ahead; ellipses come out of where they start and how fast.
#
# The method is velocity Verlet: move with the present speed and pull, then
# change the speed by the average of the pull before and after. Unlike the
# plainest method, its errors do not pile up into orbits that slowly grow.
#
# A step is prepared and then applied, so that what flies beside a body can know
# where that body is about to be (Planet.motion) before it moves.
extends RefCounted

const Planet := preload("res://core/planet.gd")

# A long step is split so that the quickest orbit gets this many parts at least,
# and more for a stretched one, which rushes round its near end.
const STEPS_PER_ORBIT := 500.0
# A step so long that it would need more parts than this is less exact instead.
const MOST_PARTS := 10000


# Works out every body's next step of dt seconds, without moving it. Cheap to
# call again: nothing is redone until the step is applied. Only dt is compared, so
# whatever else moves a body by hand must set its next_dt to NAN.
static func prepare(planets: Array[Planet], dt: float) -> void:
	var ready := true
	for planet in planets:
		ready = ready and planet.next_dt == dt
	if ready or not is_finite(dt):
		return
	var count := planets.size()
	var from := PackedFloat64Array()
	var velocity := PackedFloat64Array()
	var shortest := INF  # time to go round, of all the orbits, as at their near ends
	for planet in planets:
		from.append_array([planet.x, planet.y, planet.z])
		velocity.append_array([planet.vx, planet.vy, planet.vz])
		if planet.parent != null and planet.orbit_rate > 0.0:
			shortest = minf(shortest, TAU / planet.orbit_rate * pow(1.0 - planet.eccentricity, 1.5))
	var parts := 1 if shortest == INF \
			else clampi(ceili(minf(absf(dt) * STEPS_PER_ORBIT / shortest, MOST_PARTS)), 1, MOST_PARTS)
	var step := dt / parts
	var moved := PackedFloat64Array()  # kept apart from the position, to stay exact
	moved.resize(3 * count)
	moved.fill(0.0)
	var at := from.duplicate()
	var pull := _pulls(planets, at)
	for part in parts:
		for i in 3 * count:
			moved[i] += velocity[i] * step + 0.5 * pull[i] * step * step
			at[i] = from[i] + moved[i]
		var after := _pulls(planets, at)
		for i in 3 * count:
			velocity[i] += 0.5 * (pull[i] + after[i]) * step
		pull = after
	for i in count:
		var planet := planets[i]
		planet.next_step = PackedFloat64Array([moved[3 * i], moved[3 * i + 1], moved[3 * i + 2],
				velocity[3 * i], velocity[3 * i + 1], velocity[3 * i + 2]])
		planet.next_dt = dt


# Moves and spins every body on by dt seconds. Give all the bodies at once.
static func advance(planets: Array[Planet], dt: float) -> void:
	if not is_finite(dt):
		return
	prepare(planets, dt)
	for planet in planets:
		planet.apply_step()


# Sets velocities so that each body with moons goes round its own orbit together
# with them, and the whole system stays where it is. Call once, with parents
# listed before their children.
static func balance(planets: Array[Planet]) -> void:
	var relative := {}  # child -> velocity about its parent, as given
	var mass := {}      # of a body with everything that orbits it
	var drift := {}     # that lot's velocity, from the body's own, times mass
	for planet in planets:
		mass[planet] = planet.mu()
		drift[planet] = PackedFloat64Array([0.0, 0.0, 0.0])
		var parent: Planet = planet.parent
		if parent != null:
			relative[planet] = PackedFloat64Array([planet.vx - parent.vx, planet.vy - parent.vy,
					planet.vz - parent.vz])
	for i in range(planets.size() - 1, -1, -1):
		var planet := planets[i]
		var parent: Planet = planet.parent
		if parent == null:
			continue
		mass[parent] += mass[planet]
		var of_parent: PackedFloat64Array = drift[parent]
		for k in 3:
			# The velocity given is that of the body with its moons, as one.
			of_parent[k] += mass[planet] * relative[planet][k]
		drift[parent] = of_parent
	for planet in planets:
		var parent: Planet = planet.parent
		var velocity := PackedFloat64Array([0.0, 0.0, 0.0])
		for k in 3:
			var own: float = drift[planet][k] / mass[planet] if mass[planet] > 0.0 else 0.0
			velocity[k] = -own
			if parent != null:
				velocity[k] += relative[planet][k] + [parent.vx, parent.vy, parent.vz][k]
		planet.vx = velocity[0]
		planet.vy = velocity[1]
		planet.vz = velocity[2]
		planet.next_dt = NAN


# The pull of all the others on each body, in m/s^2, with the bodies at
# `at` (x, y, z of each in turn).
static func _pulls(planets: Array[Planet], at: PackedFloat64Array) -> PackedFloat64Array:
	var pulls := PackedFloat64Array()
	pulls.resize(at.size())
	pulls.fill(0.0)
	for i in planets.size():
		var mu: float = planets[i].mu()
		if mu <= 0.0:
			continue
		for j in planets.size():
			var dx := at[3 * i] - at[3 * j]
			var dy := at[3 * i + 1] - at[3 * j + 1]
			var dz := at[3 * i + 2] - at[3 * j + 2]
			var square := dx * dx + dy * dy + dz * dz
			if i == j or square == 0.0:
				continue
			var strength := mu / (square * sqrt(square))
			pulls[3 * j] += dx * strength
			pulls[3 * j + 1] += dy * strength
			pulls[3 * j + 2] += dz * strength
	return pulls
