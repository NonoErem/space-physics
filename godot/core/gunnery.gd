# The ship's cannon: firing it, the shells in flight, the target, and what they
# hit. The cannon points along the nose.
#
# Each step of the simulation: begin() before the ship moves, step() after it has
# and before the planets do, settle() after they have (see time_warp.gd).
extends RefCounted

const Ship := preload("res://core/ship.gd")
const Planet := preload("res://core/planet.gd")
const Shell := preload("res://core/shell.gd")
const Weapon := preload("res://core/weapon.gd")
const WeaponList := preload("res://core/weapon_list.gd")
const OrbitPath := preload("res://core/orbit_path.gd")

const MUZZLE_AHEAD := 10.0  # m ahead of the ship's centre
const SHIP_RADIUS := 8.0    # m, for a shell coming back
const SAFE_SECONDS := 1.0   # a new shell cannot hit the ship
const TARGET_AHEAD := 500.0  # m
const TARGET_RADIUS := 10.0
const TARGET_MASS := 100.0   # kg
const TARGET_DRAG := 1.0     # m^2
const MOST_SHELLS := 10     # more would make time warp stutter
const LONGEST := 7200.0        # s in flight before a shell is forgotten
const FARTHEST := 2000000.0    # m from the ship

var weapon: Weapon  # null if the data could not be read
var shells: Array[Shell] = []  # oldest first
var target: Shell              # null if there is none
var report := ""               # the last thing a shell or the target did
var fired := 0
var _cooldown := 0.0
var _ship_from := PackedFloat64Array([0.0, 0.0, 0.0])


func _init() -> void:
	var weapons := WeaponList.load_file("res://data/ship_weapons.json")
	if not weapons.is_empty():
		weapon = weapons[0]


# Not from a dock, nor while the cruise drive moves space round the ship.
func can_fire(ship: Ship) -> bool:
	return weapon != null and _cooldown <= 1e-9 and ship.docked_at == null and not ship.drive_active


# Returns whether a shell left. It takes momentum forwards, so the ship gains as
# much backwards.
func fire(ship: Ship) -> bool:
	if not can_fire(ship):
		return false
	_cooldown = weapon.interval
	var nose := (ship.orientation * Vector3.FORWARD).normalized()
	# A turning ship also swings its muzzle.
	var swing := (ship.orientation * Vector3(ship.turn_x, ship.turn_y, ship.turn_z)).cross(nose * MUZZLE_AHEAD)
	var shell := Shell.new()
	shell.mass = weapon.projectile_mass
	shell.drag_area = weapon.drag_area
	shell.x = ship.x + nose.x * MUZZLE_AHEAD
	shell.y = ship.y + nose.y * MUZZLE_AHEAD
	shell.z = ship.z + nose.z * MUZZLE_AHEAD
	shell.vx = ship.vx + swing.x + nose.x * weapon.muzzle_speed
	shell.vy = ship.vy + swing.y + nose.y * weapon.muzzle_speed
	shell.vz = ship.vz + swing.z + nose.z * weapon.muzzle_speed
	shells.append(shell)
	if shells.size() > MOST_SHELLS:
		shells.pop_front()
	fired += 1
	var recoil := weapon.recoil_speed(Ship.MASS)
	ship.kick(-nose.x * recoil, -nose.y * recoil, -nose.z * recoil)
	return true


# Puts a new target ahead, moving as the ship does. Nothing holds it up after.
func place_target(ship: Ship) -> void:
	var nose := (ship.orientation * Vector3.FORWARD).normalized()
	target = Shell.new()
	target.mass = TARGET_MASS
	target.drag_area = TARGET_DRAG
	target.x = ship.x + nose.x * TARGET_AHEAD
	target.y = ship.y + nose.y * TARGET_AHEAD
	target.z = ship.z + nose.z * TARGET_AHEAD
	target.vx = ship.vx
	target.vy = ship.vy
	target.vz = ship.vz


func begin(ship: Ship) -> void:
	_ship_from[0] = ship.x
	_ship_from[1] = ship.y
	_ship_from[2] = ship.z


func step(dt: float, ship: Ship, planets: Array[Planet]) -> void:
	if not is_finite(dt) or dt <= 0.0:
		return
	_cooldown = maxf(_cooldown - dt, 0.0)
	var target_from := PackedFloat64Array()
	if target != null:
		target_from = PackedFloat64Array([target.x, target.y, target.z])
		target.step(dt, planets)
	for shell: Shell in shells.duplicate():
		var from := PackedFloat64Array([shell.x, shell.y, shell.z])
		shell.step(dt, planets)
		if target != null and _passes_within(from, shell, target_from,
				PackedFloat64Array([target.x, target.y, target.z]), TARGET_RADIUS):
			_hit_target(shell, ship)
		elif shell.age > SAFE_SECONDS and _passes_within(from, shell, _ship_from,
				PackedFloat64Array([ship.x, ship.y, ship.z]), SHIP_RADIUS):
			_hit_ship(shell, ship)


# Ends what has reached a surface or gone too long or far. The shells and the
# planets must be at the same time, so call this after the planets have moved.
func settle(ship: Ship, planets: Array[Planet]) -> void:
	for shell: Shell in shells.duplicate():
		var ground := shell.below_ground(planets)
		if ground != null:
			report = "A shell hit %s after %s" % [ground.name, time_text(shell.age)]
			shells.erase(shell)
		elif shell.age > LONGEST or _distance(shell, ship) > FARTHEST:
			shells.erase(shell)
	if target != null:
		var ground := target.below_ground(planets)
		if ground != null:
			report = "The target fell to %s" % ground.name
			target = null


# Where a shell is going, from where it is now, air left aside: OrbitPath.read()
# around the body that rules there, with "planet" added. {} if there is no path.
static func path_of(shell: Shell, planets: Array[Planet]) -> Dictionary:
	var body := Ship.reference_at(shell.x, shell.y, shell.z, planets)
	if body == null:
		for planet in planets:
			if planet.parent == null:
				body = planet
	if body == null:
		return {}
	var path := OrbitPath.read(shell.x - body.x, shell.y - body.y, shell.z - body.z,
			shell.vx - body.vx, shell.vy - body.vy, shell.vz - body.vz,
			body.surface_gravity * body.radius * body.radius, body.radius, body.influence)
	if not path.is_empty():
		path["planet"] = body
	return path


static func time_text(seconds: float) -> String:
	if seconds < 60.0:
		return "%.1f s" % seconds
	return "%d min %d s" % [floori(seconds / 60.0), floori(fmod(seconds, 60.0))]


func _distance(shell: Shell, ship: Ship) -> float:
	var a := shell.x - ship.x
	var b := shell.y - ship.y
	var c := shell.z - ship.z
	return sqrt(a * a + b * b + c * c)


# Whether, during the step, the shell came this close to something that moved
# from one place to another. Both are taken to move straight.
func _passes_within(from: PackedFloat64Array, shell: Shell, other_from: PackedFloat64Array,
		other_to: PackedFloat64Array, radius: float) -> bool:
	var px := from[0] - other_from[0]
	var py := from[1] - other_from[1]
	var pz := from[2] - other_from[2]
	var dx := shell.x - other_to[0] - px
	var dy := shell.y - other_to[1] - py
	var dz := shell.z - other_to[2] - pz
	var length := dx * dx + dy * dy + dz * dz
	var along := 0.0 if length == 0.0 else clampf(-(px * dx + py * dy + pz * dz) / length, 0.0, 1.0)
	var nx := px + dx * along
	var ny := py + dy * along
	var nz := pz + dz * along
	return nx * nx + ny * ny + nz * nz <= radius * radius


# The shell stops in what it hits, and the two keep their momentum.
func _hit_target(shell: Shell, ship: Ship) -> void:
	var share := shell.mass / (shell.mass + target.mass)
	var a := shell.vx - target.vx
	var b := shell.vy - target.vy
	var c := shell.vz - target.vz
	target.vx += a * share
	target.vy += b * share
	target.vz += c * share
	target.mass += shell.mass  # it stays in
	report = "Hit the target %d m away after %s, at %d m/s: it gains %.1f m/s" % [
		roundi(_distance(target, ship)), time_text(shell.age), roundi(sqrt(a * a + b * b + c * c)),
		sqrt(a * a + b * b + c * c) * share]
	shells.erase(shell)


func _hit_ship(shell: Shell, ship: Ship) -> void:
	var share := shell.mass / (shell.mass + Ship.MASS)
	ship.kick((shell.vx - ship.vx) * share, (shell.vy - ship.vy) * share, (shell.vz - ship.vz) * share)
	report = "Your own shell came back and hit the ship after %s" % time_text(shell.age)
	shells.erase(shell)
