# Time warp: runs the simulation faster by taking many small steps per frame, or
# for a ship at rest one long one.
# Step the ship and planets through advance().
#
# Up to FACTORS[POWERED] the ship may fly with its engines, anywhere: each step
# is as long as at normal speed, so everything behaves the same, only sooner.
# Faster than that, steps are longer and nothing may need a pilot. Beyond
# FACTORS[COASTING] the ship must be landed or docked: it is then only carried
# along, which one long step does exactly.
extends RefCounted

const Ship := preload("res://core/ship.gd")
const ShipLimits := preload("res://core/ship_limits.gd")
const Planet := preload("res://core/planet.gd")
const Bodies := preload("res://core/bodies.gd")
const Station := preload("res://core/station.gd")
const Gunnery := preload("res://core/gunnery.gd")

const FACTORS: Array[int] = [1, 10, 100, 1000, 10000, 100000]
const POWERED := 1     # the highest level that allows flying
const COASTING := 3    # the highest level that allows being in flight
const MAX_STEP := 0.5  # s of game time, short enough to keep orbits steady
# Coasting, time stays normal below this height over any surface or air...
const MARGIN := 5000.0  # m
# ...and while there would not be this long at normal speed, plus the distance
# the engines need to stop, before getting that low.
const NOTICE := 10.0  # s
const STILL := 1e-4  # rad/s, slower counts as not turning

# Why time cannot run faster.
enum Block { NONE, CONTROLS, OUTSIDE, ASSIST, ENGINE, SLOWING, TURNING, TOO_CLOSE, NOT_RESTING }

var level := 0  # index into FACTORS
var block := Block.NONE   # what the last check found
var block_planet: Planet  # the one too close
var _dropped := false
var _docked_at: Station  # to notice docking and undocking, which end warp


func factor() -> int:
	return FACTORS[level]


# Whether time was brought back to normal by itself since the last call.
func take_dropped() -> bool:
	var was := _dropped
	_dropped = false
	return was


# Whether these controls (as for Ship.step) turn the ship by hand, or stop it
# turning. The vertical thrusters do not count: they are engines.
static func is_steering(pitch: float, yaw: float, roll: float, stop_turning: bool) -> bool:
	return pitch != 0.0 or yaw != 0.0 or roll != 0.0 or stop_turning


# Whether time may run at the speed of level at (by default the fastest in flight). Never
# while steering, with the crew outside, or in a flying ship that is turning.
# Above COASTING the ship must be at rest. Above POWERED, a landed or docked ship must also be left alone, and a flying one
# coasting well clear of everything.
func check(ship: Ship, planets: Array[Planet], limits: ShipLimits, throttle: float, steering: bool,
		cruise: bool, assist: bool, lift := 0.0, at := COASTING) -> Block:
	var coasting := at > POWERED
	var resting := ship.docked_at != null or ship.landed_on != null
	block_planet = null
	block = Block.NONE
	if steering or (coasting and lift != 0.0):
		block = Block.CONTROLS
	elif ship.crew_outside:
		block = Block.OUTSIDE  # whoever is out there lives in normal time
	elif resting:
		pass
	elif at > COASTING:
		block = Block.NOT_RESTING
	elif not coasting:
		if ship.turn_speed() > STILL:
			block = Block.TURNING  # it would look ten times as fast
	elif assist:
		block = Block.ASSIST
	elif cruise or throttle > 0.0:
		block = Block.ENGINE
	elif ship.drive_active:
		block = Block.SLOWING
	elif ship.turn_speed() > STILL:
		block = Block.TURNING
	else:
		block_planet = _too_close(ship, planets, limits.acceleration)
		if block_planet != null:
			block = Block.TOO_CLOSE
	return block


# One step up, if allowed. Returns whether it was.
func faster(ship: Ship, planets: Array[Planet], limits: ShipLimits, throttle: float, steering: bool,
		cruise: bool, assist: bool, lift := 0.0) -> bool:
	if check(ship, planets, limits, throttle, steering, cruise, assist, lift, level + 1) != Block.NONE:
		return false
	_docked_at = ship.docked_at
	level = mini(level + 1, FACTORS.size() - 1)
	return true


func slower() -> void:
	level = maxi(level - 1, 0)


# Moves the ship and planets on by dt seconds of real time. Arguments from dt on
# are those of Ship.step. stop_turning counts as steering. The shells of gunnery
# move along.
func advance(ship: Ship, limits: ShipLimits, dt: float, planets: Array[Planet],
		stations: Array[Station], throttle: float, pitch: float, yaw: float, roll: float,
		cruise: bool, assist: bool, lift: float, stop_turning: bool, gunnery: Gunnery = null) -> void:
	if not is_finite(dt) or dt <= 0.0:
		return
	var steering := is_steering(pitch, yaw, roll, stop_turning)
	if ship.docked_at != _docked_at:
		_docked_at = ship.docked_at
		level = 0
	if level > 0:
		_drop_if_blocked(ship, planets, limits, throttle, steering, cruise, assist, lift)
	var total := dt * factor()
	var count := factor() if level <= POWERED else maxi(ceili(total / MAX_STEP), 1)
	if level > COASTING:
		count = 1
		if gunnery != null:  # shells cannot be followed in such long steps
			gunnery.shells.clear()
			gunnery.target = null
			gunnery = null
	var step := total / count
	for i in count:
		if gunnery != null:
			gunnery.begin(ship)
		ship.step(throttle, pitch, yaw, roll, limits, step, cruise, planets, stations, assist, lift,
				stop_turning)
		if gunnery != null:
			gunnery.step(step, ship, planets)
		Bodies.advance(planets, step)  # after the ship, which expects it
		if gunnery != null:
			gunnery.settle(ship, planets)
		if level > 0 and _drop_if_blocked(ship, planets, limits, throttle, steering, cruise, assist, lift):
			return  # the rest of this frame's time is not wanted


# Back to normal speed, not one step down, if the present one is not allowed.
func _drop_if_blocked(ship: Ship, planets: Array[Planet], limits: ShipLimits, throttle: float,
		steering: bool, cruise: bool, assist: bool, lift: float) -> bool:
	if check(ship, planets, limits, throttle, steering, cruise, assist, lift, level) == Block.NONE:
		return false
	level = 0
	_dropped = true
	return true


# The first planet the ship is, or is about to be, too close to; or null. Where
# one pulls harder than the engines is always too close.
func _too_close(ship: Ship, planets: Array[Planet], acceleration: float) -> Planet:
	for planet in planets:
		var rx := ship.x - planet.x
		var ry := ship.y - planet.y
		var rz := ship.z - planet.z
		var distance := sqrt(rx * rx + ry * ry + rz * rz)
		var room := distance - planet.radius - planet.atmosphere_height - MARGIN
		var closing := 0.0
		if distance > 0.0:
			closing = -((ship.vx - planet.vx) * rx + (ship.vy - planet.vy) * ry
					+ (ship.vz - planet.vz) * rz) / distance
		var speed := maxf(closing, 0.0)
		var needed := speed * NOTICE
		if acceleration > 0.0:
			needed += speed * speed / (2.0 * acceleration)
		var ratio := planet.radius / maxf(distance, planet.radius)
		if room < needed or planet.surface_gravity * ratio * ratio > acceleration:
			return planet
	return null
