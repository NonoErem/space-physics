# Test scene: reads the keyboard, passes the controls to the ship and draws the
# world around it. Flight rules live in core/, not here.
#
# The ship never moves or turns in the scene: the World node is turned the
# opposite way instead. This keeps the interior still for the character in it.
extends Node3D

const ShipNode := preload("res://ship_node.gd")
const Ship := preload("res://core/ship.gd")
const Planet := preload("res://core/planet.gd")
const PlanetList := preload("res://core/planet_list.gd")
const ViewMath := preload("res://view_math.gd")
const Station := preload("res://core/station.gd")
const StationList := preload("res://core/station_list.gd")
const Interior := preload("res://interior.gd")
const Character := preload("res://character.gd")
const Ground := preload("res://ground.gd")
const OrbitGuide := preload("res://core/orbit_guide.gd")
const Haze := preload("res://haze.gdshader")
const OrbitMap := preload("res://orbit_map.gd")
const TimeWarp := preload("res://core/time_warp.gd")
const Surface := preload("res://core/surface.gd")
const Outdoors := preload("res://outdoors.gd")
const LooseObjects := preload("res://loose_objects.gd")
const ObjectKind := preload("res://core/object_kind.gd")
const LooseBody := preload("res://loose_body.gd")
const Hands := preload("res://hands.gd")
const CabinObjects := preload("res://cabin_objects.gd")
const Gun := preload("res://gun.gd")
const Stars := preload("res://stars.gd")
const CannonView := preload("res://cannon_view.gd")
const Gunnery := preload("res://core/gunnery.gd")
const Shell := preload("res://core/shell.gd")
# Bodies larger than this get a finer sphere, or its flat faces would sit
# kilometres below the surface.
const LARGE_RADIUS := 1000000.0  # m
const VIEW := 75.0  # degrees from top to bottom, the cameras' usual
const ZOOM := 10.0  # how much the right button magnifies
const STEP_OUT_BEHIND := 9.5  # m behind the ship's centre
const WARP_MESSAGE_SECONDS := 4.0

const THROTTLE_PER_SECOND := 0.5
const DUST_COUNT := 400
const DUST_RANGE := 300.0
const DUST_CLEARANCE := 15.0  # no dust this close, or it would be in the cabin
# Dust only shows that the ship moves. Faster than this it would just flicker.
const DUST_MAX_SPEED := 400.0
const DUST_MIN_HEIGHT := 300.0  # space dust, so none close to the ground
const LANDING_HELP_BELOW := 200.0  # m of height
# Orbit advice: how far off each angle may be, in degrees, and the altitude
# below which it first suggests climbing.
const PITCH_MARGIN := 4.0
const BANK_MARGIN := 10.0
# Turn rates below this (deg/s) are not worth warning about: an orbit alone
# needs about 0.5.
const TURN_SHOWN := 1.0
const DRIFT_MARGIN := 10.0
const ORBIT_START_ALTITUDE := 5000.0
const SKY_COLOR := Color(0.35, 0.58, 0.9)
const NIGHT_LIGHT := 0.05  # how much of the sky colour is left at night
# In the order of data/planets_full.json: sun, Cradle, Ember, Thimble, Cinder,
# Veil, Anvil, Kiln, Quarry, Loom, Murk, Stray. data/planets.json has the first
# four.
const PLANET_COLORS: Array[Color] = [Color(1.0, 0.93, 0.65), Color(0.2, 0.45, 0.8),
		Color(0.8, 0.35, 0.2), Color(0.55, 0.55, 0.57), Color(0.48, 0.43, 0.38),
		Color(0.85, 0.76, 0.52), Color(0.72, 0.56, 0.42), Color(0.85, 0.74, 0.3),
		Color(0.6, 0.55, 0.5), Color(0.84, 0.74, 0.54), Color(0.72, 0.52, 0.24),
		Color(0.7, 0.66, 0.62)]

# The star system to fly in: main_full.tscn has one at full size.
@export_file("*.json") var planets_file := "res://data/planets.json"
@export_file("*.json") var stations_file := "res://data/stations.json"

var _throttle := 0.0
var _planets: Array[Planet] = []
var _planet_meshes: Array[MeshInstance3D] = []
var _haze_meshes: Dictionary[int, MeshInstance3D] = {}  # by planet index
var _space_color: Color
var _stations: Array[Station] = []
var _station_meshes: Array[Node3D] = []
var _target := 0  # planets first, then stations
var _ground := Ground.new()
var _dust := MultiMesh.new()
var _dust_instance := MultiMeshInstance3D.new()
var _dust_points: PackedVector3Array = []
var _dust_offset := Vector3.ZERO
var _interior := Interior.new()
var _character := Character.new()
var _seated := false
var _outside := false  # the seated player looks from outside the ship
var _map_open := false
var _map := OrbitMap.new()
var _outdoors := Outdoors.new()
var _loose := LooseObjects.new()
var _aboard: CabinObjects
var _gun: Gun
var _crosshair := Label.new()  # while the gun is drawn
var _cannon_view := CannonView.new()
var _sight := Label.new()  # where the cannon points, from the seat
var _trigger := false      # the mouse button went down for the cannon
var _clicked := false      # and has not been answered yet, however briefly
var _on_planet: Planet  # the one the player is standing on outside, or null
var _stars := Stars.new()
var _warp_label := Label.new()
var _warp_message := ""  # why time is, or stayed, normal
var _warp_message_left := 0.0

@onready var _ship: ShipNode = $Ship
@onready var _outside_camera: Camera3D = $Ship/Camera
@onready var _exterior: Node3D = $Ship/Exterior
@onready var _world: Node3D = $World
@onready var _sun: DirectionalLight3D = $World/Sun
@onready var _environment: Environment = $WorldEnvironment.environment.duplicate()
@onready var _label: Label = $Hud/Label
@onready var _marker: Label = $Hud/Marker
@onready var _prompt := Label.new()


func _ready() -> void:
	_planets = PlanetList.load_file(planets_file)
	_ship.planets = _planets
	_ship.match_reference()
	_stations = StationList.load_file(stations_file, _planets)
	_ship.stations = _stations
	# The first station is the starting destination.
	_target = _planets.size() if not _stations.is_empty() else maxi(_planets.size() - 1, 0)
	$WorldEnvironment.environment = _environment  # a copy: the sky changes it
	_space_color = _environment.background_color
	_add_planets()
	_add_stations()
	_world.add_child(_ground)
	_world.add_child(_stars)
	$Hud.add_child(_prompt)
	_crosshair.text = "+"
	_crosshair.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_crosshair.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_crosshair.grow_vertical = Control.GROW_DIRECTION_BOTH
	_crosshair.add_theme_constant_override("outline_size", 6)  # seen on white too
	_crosshair.add_theme_color_override("font_outline_color", Color.BLACK)
	_crosshair.visible = false
	$Hud.add_child(_crosshair)
	_sight.text = "(        )"  # open, so as not to hide a far target
	_sight.add_theme_constant_override("outline_size", 6)
	_sight.add_theme_color_override("font_outline_color", Color.BLACK)
	_sight.visible = false
	$Hud.add_child(_sight)
	_world.add_child(_cannon_view)
	_map.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_map.visible = false
	$Hud.add_child(_map)
	$Hud.move_child(_map, 0)  # the readouts stay on top
	_warp_label.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_warp_label.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_warp_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_warp_label.offset_left = -16.0
	_warp_label.offset_right = -16.0
	_warp_label.offset_top = 16.0
	$Hud.add_child(_warp_label)
	_add_dust()
	_turn_world()
	_aim_sunlight()
	_ship.add_child(_interior)
	_ship.add_child(_outdoors)
	_outdoors.add_ship(_exterior)
	_ship.add_child(_loose)
	_character.clicked.connect(_throw)
	_character.position = Vector3(0.0, Interior.FLOOR + 0.01, 2.0)
	_interior.add_child(_character)
	_character.ship = _ship
	_aboard = CabinObjects.new(_ship)
	_interior.add_child(_aboard)
	_gun = Gun.new(_interior)
	_ship.add_child(_gun)
	_set_seated(false)


# A parent is processed before its children, so the ship gets this frame's input.
func _physics_process(delta: float) -> void:
	# Loose things stay only as long as the ship is on the ground with them.
	if _loose.is_set_up() and _ship.get_state().landed_on == null:
		_loose.clear()
		_gun.clear_outside()
	# Shots in flight cannot be sped up with the rest.
	if _ship.time_warp().factor() > 1:
		_gun.clear_flying()
	_gun.advance(delta)
	_loose.follow(_character)
	_aboard.follow(_character)
	_trigger = _trigger and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
	if _ship.docked_at != null:
		return
	if (_trigger or _clicked) and _seated and not _map.visible:
		_ship.fire_cannon()  # as often as it can
	_clicked = false
	if not _seated:
		_ship.set_controls(_throttle, 0.0, 0.0, 0.0)
		return
	_throttle += _axis(KEY_DOWN, KEY_UP) * THROTTLE_PER_SECOND * delta
	if Input.is_physical_key_pressed(KEY_X):
		_throttle = 0.0
		_ship.cruising = false
	_throttle = clampf(_throttle, 0.0, 1.0)
	if _ship.get_state().landed_on != null:
		_throttle = 0.0  # or the ship would shoot forward on take-off
		_ship.cruising = false

	_ship.set_controls(_throttle, _axis(KEY_W, KEY_S), _axis(KEY_A, KEY_D), _axis(KEY_Q, KEY_E),
			_axis(KEY_CTRL, KEY_SHIFT), Input.is_physical_key_pressed(KEY_C))


# Holding the button fires the cannon, from the seat. Only a press that no
# button on the screen took counts.
func _unhandled_input(event: InputEvent) -> void:
	var click := event as InputEventMouseButton
	if click != null and click.button_index == MOUSE_BUTTON_LEFT:
		_trigger = click.pressed and _seated and _ship.docked_at == null and not _map.visible
		_clicked = _clicked or _trigger
		if _trigger and _ship.time_warp().factor() > 1:
			_say_no_firing()


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if not key.pressed or key.echo:
		return
	if key.physical_keycode == KEY_V and _seated:
		_outside = not _outside
		_update_view()
		return
	if key.physical_keycode == KEY_H and _on_planet == null:
		_ship.switch_generator()
		return
	# Time can be sped up from anywhere in the ship, docked or not.
	if key.physical_keycode == KEY_PERIOD:
		_faster_time()
		return
	if key.physical_keycode == KEY_COMMA:
		_ship.slower_time()
		return
	if _ship.docked_at != null:
		if key.physical_keycode == KEY_F:
			_undock()
		return
	if _on_planet != null:
		if key.physical_keycode == KEY_F:
			_get_in()
		elif key.physical_keycode == KEY_E:
			_gun.draw(false, _character)  # hands are needed
			_loose.use(_character)
		else:
			_gun_key(key.physical_keycode, _loose)
		return
	if key.physical_keycode == KEY_F and not _seated:
		_go_out()
		return
	if key.physical_keycode == KEY_E and not _seated:
		_gun.draw(false, _character)
		_aboard.use(_character)
		return
	if not _seated and _gun_key(key.physical_keycode, _aboard):
		return
	if key.physical_keycode == KEY_R:
		if _seated:
			_set_seated(false)
		elif _interior.can_sit(_character.position):
			_aboard.drop_held()
			_gun.draw(false, _character)
			_set_seated(true)
		return
	if not _seated:
		return
	# M and N by the letter on the key, wherever the keyboard has them.
	if key.keycode == KEY_M:
		_map_open = not _map_open
	elif key.keycode == KEY_N and _map_open:
		_map.wide = not _map.wide
	elif key.physical_keycode == KEY_F:
		_dock()
	elif key.physical_keycode == KEY_B:
		if _ship.time_warp().level > TimeWarp.COASTING:
			_warp_message = "No target in time this fast"
			_warp_message_left = WARP_MESSAGE_SECONDS
		else:
			_ship.place_target()
	elif key.physical_keycode == KEY_SPACE and _ship.get_state().landed_on == null:
		_ship.cruising = not _ship.cruising
		if _ship.cruising and _throttle == 0.0:
			_throttle = 1.0
		elif not _ship.cruising and not _ship.assisted:
			_throttle = 0.0  # it would otherwise become full thrust
	elif key.physical_keycode == KEY_G:
		# Throttle means something else in each mode, so start again from zero:
		# without assist the ship coasts, with it the ship brakes.
		_ship.assisted = not _ship.assisted
		_ship.cruising = false
		_throttle = 0.0
	elif key.physical_keycode == KEY_T and _planets.size() + _stations.size() > 0:
		_target = (_target + 1) % (_planets.size() + _stations.size())


func _process(delta: float) -> void:
	_turn_world()
	_aim_sunlight()
	_draw_planets()
	_draw_ground()
	_draw_sky()
	_zoom()
	_draw_stations()
	_cannon_view.show_state(_ship.gunnery(), _ship.get_state())
	_draw_dust(delta)
	_draw_map()
	_draw_hud()
	_draw_warp(delta)


func _faster_time() -> void:
	if _ship.faster_time():
		_warp_message_left = 0.0
	else:
		var what := "No faster time: " if _ship.time_warp().factor() > 1 else "No time warp: "
		_warp_message = what + _warp_block_text()
		_warp_message_left = WARP_MESSAGE_SECONDS


func _say_no_firing() -> void:
	_warp_message = "No firing in faster time"
	_warp_message_left = WARP_MESSAGE_SECONDS


func _warp_block_text() -> String:
	var warp := _ship.time_warp()
	var how := "" if _seated else "sit down and "  # these keys work from the seat
	match warp.block:
		TimeWarp.Block.OUTSIDE:
			return "get back in the ship"
		TimeWarp.Block.CONTROLS:
			return "release the flight controls"
		TimeWarp.Block.ASSIST:
			return "%sswitch assist off (%s)" % [how, _key_name(KEY_G)]
		TimeWarp.Block.ENGINE:
			return "%sstop the engines (%s)" % [how, _key_name(KEY_X)]
		TimeWarp.Block.SLOWING:
			return "wait for the cruise drive to slow down"
		TimeWarp.Block.TURNING:
			return "%sstop turning (%s)" % [how, _key_name(KEY_C)]
		TimeWarp.Block.TOO_CLOSE:
			return "too close to %s" % warp.block_planet.name
		TimeWarp.Block.NOT_RESTING:
			return "land or dock first"
	return ""


func _draw_warp(delta: float) -> void:
	var warp := _ship.time_warp()
	if warp.take_dropped():
		_warp_message = "Time back to normal: " + _warp_block_text()
		_warp_message_left = WARP_MESSAGE_SECONDS
	_warp_message_left = maxf(_warp_message_left - delta, 0.0)
	var lines := PackedStringArray()
	if warp.factor() > 1:
		lines.append("TIME x%d   %s slower, %s faster" % [warp.factor(), _key_sign(KEY_COMMA),
				_key_sign(KEY_PERIOD)])
	if _warp_message_left > 0.0:
		lines.append(_warp_message)
	_warp_label.text = "\n".join(lines)


# From the back of the cabin of a landed ship to the ground behind it.
func _go_out() -> void:
	if not _interior.can_exit(_character.position) or not _ship.step_out():
		return
	_on_planet = _ship.get_state().landed_on
	_aboard.drop_held()  # it stays aboard
	_throttle = 0.0
	var ground := -_ship.get_limits().ground_clearance
	_outdoors.set_ground(_on_planet.radius, ground)
	_character.go_outside(Vector3(0.0, ground + 0.05, STEP_OUT_BEHIND), _on_planet)
	_loose.set_up(_on_planet, ground)
	_gun.set_up(_on_planet, ground)
	_update_view()


func _get_in() -> void:
	if not _ship.get_in(_character.position.x, _character.position.z):
		return
	if not _loose.put_down(_character):  # it stays outside
		_loose.discard_held()
	_on_planet = null
	_character.go_inside(Interior.ENTRY)
	_update_view()


# Q draws or puts away the gun, 1 and 2 choose it. Returns whether the key was
# one of those. Drawing lets go of what is held.
func _gun_key(code: Key, hands: Hands) -> bool:
	if code == KEY_Q:
		# The hands must be empty first; there may be no room to put it down.
		if not _gun.drawn and not hands.put_down(_character):
			return true
		_gun.draw(not _gun.drawn, _character)
	elif code == KEY_1 or code == KEY_2:
		_gun.select(code - KEY_1)
	else:
		return false
	return true


# A click: fires the gun if it is drawn, else throws what is held.
func _throw() -> void:
	if _gun.drawn and not _seated and _ship.docked_at == null:
		if _ship.time_warp().factor() > 1:
			_say_no_firing()  # the shot could not be followed
			return
		var recoil: Variant = _gun.fire(_character, _ship, _on_planet)
		if recoil != null:
			_character.kick(recoil)
		return
	if _on_planet != null:
		_loose.throw(_character)
	elif not _seated and _ship.docked_at == null:
		_aboard.throw(_character)


func _draw_map() -> void:
	_map.visible = _map_open and _seated and _ship.docked_at == null
	if _map.visible:
		_map.show_state(_ship.get_state(), _planets, PLANET_COLORS)


func _set_seated(seated: bool) -> void:
	_seated = seated
	_character.active = not seated
	_update_view()


func _update_view() -> void:
	var outside := _seated and _outside
	_exterior.visible = outside or _on_planet != null
	_interior.visible = not _exterior.visible
	if outside:
		_outside_camera.make_current()
	elif _seated:
		_interior.seat_camera.make_current()
	else:
		_character.camera.make_current()


func _turn_world() -> void:
	_world.basis = Basis(_ship.get_state().orientation.inverse())


func _dock() -> void:
	if not _ship.dock():
		return
	_throttle = 0.0


func _undock() -> void:
	_ship.undock()


# -1, 0 or 1. Physical keys keep the same positions on any keyboard layout.
func _axis(negative: Key, positive: Key) -> float:
	return float(Input.is_physical_key_pressed(positive)) - float(Input.is_physical_key_pressed(negative))


# What is printed on that key with the player's layout (such as Z for W on AZERTY).
func _key_name(physical: Key) -> String:
	if DisplayServer.get_name() == "headless":
		return OS.get_keycode_string(physical)
	return OS.get_keycode_string(DisplayServer.keyboard_get_keycode_from_physical(physical))


# Like _key_name, but a punctuation key as its sign: ";" rather than "Semicolon".
func _key_sign(physical: Key) -> String:
	if DisplayServer.get_name() == "headless":
		return _key_name(physical)
	var code := DisplayServer.keyboard_get_keycode_from_physical(physical)
	return String.chr(code) if code > KEY_SPACE and code < 127 else OS.get_keycode_string(code)


# From the ship to a planet's centre. Subtracted in double precision first.
func _offset_to(planet: Planet) -> Vector3:
	var state := _ship.get_state()
	return Vector3(planet.x - state.x, planet.y - state.y, planet.z - state.z)


func _add_planets() -> void:
	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	sphere.radial_segments = 128
	sphere.rings = 64
	for i in _planets.size():
		var material := StandardMaterial3D.new()
		material.albedo_color = PLANET_COLORS[i % PLANET_COLORS.size()]
		if _planets[i].parent == null:
			material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED  # the sun glows
		var own := sphere
		if _planets[i].radius > LARGE_RADIUS:
			own = sphere.duplicate()
			own.radial_segments = 512
			own.rings = 256
		var mesh := MeshInstance3D.new()
		mesh.mesh = own
		if _planets[i].parent != null:
			# Patches, so that its spin can be seen.
			mesh.mesh = _patched(own, PLANET_COLORS[i % PLANET_COLORS.size()])
			material.vertex_color_use_as_albedo = true
			material.vertex_color_is_srgb = true  # the same shade as a plain colour
			material.albedo_color = Color.WHITE
		mesh.material_override = material
		_world.add_child(mesh)
		_planet_meshes.append(mesh)
		if _planets[i].atmosphere_height > 0.0:
			var haze := ShaderMaterial.new()
			haze.shader = Haze
			haze.set_shader_parameter("surface",
					_planets[i].radius / (_planets[i].radius + _planets[i].atmosphere_height))
			var shell := MeshInstance3D.new()
			shell.mesh = own
			shell.material_override = haze
			_world.add_child(shell)
			_haze_meshes[i] = shell


func _draw_planets() -> void:
	for i in _planets.size():
		var offset := _offset_to(_planets[i])
		var distance := offset.length()
		if distance == 0.0:
			continue
		var ratio := ViewMath.drawn_distance(distance) / distance
		_planet_meshes[i].position = offset * ratio
		_planet_meshes[i].basis = _spin_basis(_planets[i]) \
				* Basis.from_scale(Vector3.ONE * (_planets[i].radius * ratio))
		if _haze_meshes.has(i):
			var shell := _haze_meshes[i]
			var top := _planets[i].radius + _planets[i].atmosphere_height
			shell.position = _planet_meshes[i].position
			shell.scale = Vector3.ONE * (top * ratio)
			# Inside the air, the sky takes over little by little.
			var strength := clampf((distance - _planets[i].radius) / _planets[i].atmosphere_height, 0.0, 1.0)
			var haze := shell.material_override as ShaderMaterial
			haze.set_shader_parameter("strength", strength)
			haze.set_shader_parameter("sun_direction", _sun.global_basis.z.normalized())
			shell.visible = strength > 0.0


func _spin_basis(planet: Planet) -> Basis:
	return Basis(Vector3(planet.axis_x, planet.axis_y, planet.axis_z).normalized(), planet.spin_angle)


# A copy of the unit sphere with lighter and darker patches.
func _patched(sphere: SphereMesh, color: Color) -> ArrayMesh:
	var noise := FastNoiseLite.new()
	noise.frequency = 1.0
	var arrays := sphere.get_mesh_arrays()
	var colors := PackedColorArray()
	for point: Vector3 in arrays[Mesh.ARRAY_VERTEX]:
		var light := 1.0 + 0.6 * noise.get_noise_3dv(point * 2.5) + 0.25 * noise.get_noise_3dv(point * 9.0)
		colors.append(Color(color.r * light, color.g * light, color.b * light))
	arrays[Mesh.ARRAY_COLOR] = colors
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


# The light comes from where the sun is: the body that orbits nothing.
func _aim_sunlight() -> void:
	for planet in _planets:
		if planet.parent != null:
			continue
		var toward := _offset_to(planet).normalized()
		if toward != Vector3.ZERO:
			var up := Vector3.UP if absf(toward.y) < 0.99 else Vector3.RIGHT
			_sun.basis = Basis.looking_at(-toward, up)  # light travels along -Z
		return


# Close to a planet, a detailed surface replaces its sphere.
func _draw_ground() -> void:
	var state := _ship.get_state()
	var planet := state.nearest_planet(_planets)
	var index := _planets.find(planet)
	var color := PLANET_COLORS[maxi(index, 0) % PLANET_COLORS.size()]
	# The sun has no ground to draw.
	var shown := _ground.update(planet if planet != null and planet.parent != null else null,
			color, state.x, state.y, state.z)
	for i in _planet_meshes.size():
		_planet_meshes[i].visible = not (shown and i == index)
	# The ground is at its true distance, so its air must be too, or the glow
	# would be painted over it.
	if shown and _haze_meshes.has(index):
		var shell := _haze_meshes[index]
		shell.position = _offset_to(planet)
		shell.scale = Vector3.ONE * (planet.radius + planet.atmosphere_height)
	_dust_instance.visible = planet == null \
			or state.height_above(planet, _ship.get_limits()) > DUST_MIN_HEIGHT


# Inside an atmosphere the sky turns from black to blue on the way down.
func _draw_sky() -> void:
	var state := _ship.get_state()
	var color := _space_color
	var stars := 1.0
	for planet in _planets:
		var altitude := planet.altitude(state.x, state.y, state.z)
		if altitude < planet.atmosphere_height:
			var up := -_offset_to(planet).normalized()
			# The sun's light travels along its -Z, so +Z points at the sun.
			var daylight := clampf(up.dot(_sun.basis.z) * 4.0 + 0.5, NIGHT_LIGHT, 1.0)
			var amount := 1.0 - clampf(altitude / planet.atmosphere_height, 0.0, 1.0)
			color = color.lerp(SKY_COLOR, amount * daylight)
			stars *= 1.0 - clampf(amount * daylight * 2.0, 0.0, 1.0)  # gone well before noon blue
	_environment.background_color = color
	_stars.set_strength(stars)


# Holding the right button looks through a glass, from wherever one looks.
func _zoom() -> void:
	var zoom := ZOOM if Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT) and _ship.docked_at == null \
			and not _map.visible else 1.0
	var view := 2.0 * rad_to_deg(atan(tan(deg_to_rad(VIEW / 2.0)) / zoom))
	for camera: Camera3D in [_outside_camera, _interior.seat_camera, _character.camera]:
		camera.fov = view
	_character.zoom = zoom


# A ring around a hub: a placeholder shape.
func _add_stations() -> void:
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.75, 0.78, 0.8)
	var ring := TorusMesh.new()
	ring.inner_radius = 50.0
	ring.outer_radius = 65.0
	var hub := BoxMesh.new()
	hub.size = Vector3(20, 60, 20)
	for station in _stations:
		var node := Node3D.new()
		for shape: Mesh in [ring, hub]:
			var part := MeshInstance3D.new()
			part.mesh = shape
			part.material_override = material
			node.add_child(part)
		_world.add_child(node)
		_station_meshes.append(node)


func _draw_stations() -> void:
	var state := _ship.get_state()
	for i in _stations.size():
		var station := _stations[i]
		var offset := Vector3(station.x - state.x, station.y - state.y, station.z - state.z)
		var distance := offset.length()
		var ratio := 1.0 if distance == 0.0 else ViewMath.drawn_distance(distance) / distance
		_station_meshes[i].position = offset * ratio
		_station_meshes[i].scale = Vector3.ONE * ratio


func _add_dust() -> void:
	var cube := BoxMesh.new()
	cube.size = Vector3.ONE * 0.5
	_dust.transform_format = MultiMesh.TRANSFORM_3D
	_dust.mesh = cube
	_dust.instance_count = DUST_COUNT

	var random := RandomNumberGenerator.new()
	random.seed = 1
	for i in DUST_COUNT:
		_dust_points.append(Vector3(
			random.randf_range(-DUST_RANGE, DUST_RANGE),
			random.randf_range(-DUST_RANGE, DUST_RANGE),
			random.randf_range(-DUST_RANGE, DUST_RANGE)))

	_dust_instance.multimesh = _dust
	_world.add_child(_dust_instance)


# The dust stays in a box around the ship: a speck leaving one side comes back
# on the other.
func _draw_dust(delta: float) -> void:
	var state := _ship.get_state()
	var v := state.relative_velocity(_planets)
	# In time warp the ship covers that much more ground each second.
	var velocity := (Vector3(v[0], v[1], v[2]) * _ship.time_warp().factor()).limit_length(DUST_MAX_SPEED)
	_dust_offset = _wrapped(_dust_offset - velocity * delta)
	for i in DUST_COUNT:
		var point := _wrapped(_dust_points[i] + _dust_offset)
		var size := Basis.IDENTITY if point.length() > DUST_CLEARANCE else Basis.from_scale(Vector3.ZERO)
		_dust.set_instance_transform(i, Transform3D(size, point))


func _wrapped(point: Vector3) -> Vector3:
	return Vector3(
		wrapf(point.x, -DUST_RANGE, DUST_RANGE),
		wrapf(point.y, -DUST_RANGE, DUST_RANGE),
		wrapf(point.z, -DUST_RANGE, DUST_RANGE))


func _draw_hud() -> void:
	var speed := _ship.get_state().relative_speed(_planets)
	_label.text = "Throttle %d%%   Speed %s/s   Cruise %s\nUp/Down arrows throttle, %s stop, Space cruise, %s target, %s dock, %s assist\n%s/%s yaw, %s/%s roll, %s/%s nose up/down, Shift/Ctrl thrust up/down, %s stop turning" % [
		roundi(_throttle * 100.0), _distance_text(speed), "ON" if _ship.cruising else "off",
		_key_name(KEY_X), _key_name(KEY_T), _key_name(KEY_F), _key_name(KEY_G),
		_key_name(KEY_A), _key_name(KEY_D), _key_name(KEY_Q), _key_name(KEY_E),
		_key_name(KEY_S), _key_name(KEY_W), _key_name(KEY_C),
	]
	_label.text += "\n%s cockpit or outside view, %s stand up, M map, time %s slower %s faster, hold right button to zoom" % [
		_key_name(KEY_V), _key_name(KEY_R), _key_sign(KEY_COMMA), _key_sign(KEY_PERIOD)]
	if _map.visible:
		# The keys give way to the map's own.
		_label.text = "%s\nM close the map, N %s" % [_label.text.get_slice("\n", 0),
				"zoom in" if _map.wide else "whole system"]
	_label.text += "\n" + _gravity_text()
	var reference := _ship.get_state().reference_body(_planets)
	_label.text += "\nSpeeds are relative to %s%s" % [
			"the system's centre" if reference == null else reference.name, _frame_text()]
	_label.text += "\n" + _landing_text()
	_label.text += _turning_text()
	_label.text += _orbit_text()
	if _on_planet != null:
		_label.text = _surface_text()
	elif not _seated:
		_label.text = _walking_text(speed)
	elif not _map.visible:
		_label.text += "\n" + _generator_text() + _cannon_text()
	var flying := _ship.docked_at == null
	_label.visible = flying
	_draw_marker(speed)
	_marker.visible = _marker.visible and flying and _seated and not _map.visible
	_draw_prompt()
	_crosshair.visible = _gun.drawn and not _seated and _ship.docked_at == null
	_draw_sight()


# Marks the way the nose points, which is where shells leave.
func _draw_sight() -> void:
	var camera := get_viewport().get_camera_3d()
	var far := Vector3(0.0, 0.0, -10000.0)  # the ship stands still in the scene
	_sight.visible = _seated and _ship.docked_at == null and not _map.visible \
			and camera != null and not camera.is_position_behind(far)
	if _sight.visible:
		_sight.position = camera.unproject_position(far) - _sight.size / 2.0


# The cannon, its target and its latest shell. Starts with a line break.
func _cannon_text() -> String:
	var gunnery := _ship.gunnery()
	if gunnery.weapon == null:
		return ""
	var state := _ship.get_state()
	var recoil := gunnery.weapon.recoil_speed(Ship.MASS)
	var text := "\nCannon: hold click to fire (%s kg at %d m/s, each shot pushes you back %.2f m/s), %s new target" % [
		String.num(gunnery.weapon.projectile_mass, 2).trim_suffix(".0"), roundi(gunnery.weapon.muzzle_speed),
		recoil, _key_name(KEY_B)]
	if gunnery.fired > 0:
		text += "\nFired %d: %.2f m/s of recoil in all" % [gunnery.fired, gunnery.fired * recoil]
	var target := gunnery.target
	if target != null:
		var away := Vector3(target.x - state.x, target.y - state.y, target.z - state.z)
		var moving := Vector3(target.vx - state.vx, target.vy - state.vy, target.vz - state.vz)
		text += "\nTarget %s away, moving at %.1f m/s from you" % [_distance_text(away.length()), moving.length()]
	if not gunnery.shells.is_empty():
		text += "\n" + _shell_text(gunnery.shells[-1])
	if not gunnery.report.is_empty():
		text += "\n" + gunnery.report
	return text


func _shell_text(shell: Shell) -> String:
	var state := _ship.get_state()
	var away := Vector3(shell.x - state.x, shell.y - state.y, shell.z - state.z).length()
	var text := "Last shell: %s away after %s" % [_distance_text(away), Gunnery.time_text(shell.age)]
	var path := Gunnery.path_of(shell, _planets)
	if path.is_empty():
		return text
	var planet: Planet = path["planet"]
	var lowest: float = path["lowest"] - planet.radius
	match path["end"]:
		"orbit":
			var highest: float = lowest
			if path.has("apoapsis"):
				highest = path["apoapsis"]["radius"] - planet.radius
			text += ", in orbit around %s: %s to %s up, once round in %s" % [planet.name,
					_distance_text(lowest), _distance_text(highest), Gunnery.time_text(path["period"])]
			if lowest < planet.atmosphere_height:
				text += " (dips into the air)"
		"ground":
			text += ", falling to %s: about %s to go" % [planet.name, Gunnery.time_text(path["ground"]["time"])]
		_:
			text += ", leaving %s" % planet.name
	return text


func _walking_text(speed: float) -> String:
	var landed := _ship.get_state().landed_on
	var where := "" if landed == null else "\nLanded on %s" % landed.name
	var moves := "%s %s %s %s walk" % [_key_name(KEY_W), _key_name(KEY_A), _key_name(KEY_S), _key_name(KEY_D)]
	if _character.walks_light():
		moves += ", Space jump"
	elif _character.is_floating():
		moves = "Push off with %s %s %s %s, Space up, Ctrl down; %s holds on" % [_key_name(KEY_W),
				_key_name(KEY_A), _key_name(KEY_S), _key_name(KEY_D), _key_name(KEY_C)]
	var text := "%s, mouse look, right button zoom, Esc free the mouse\nShip speed %s/s   Throttle %d%%   Cruise %s   Assist %s%s" % [
		moves, _distance_text(speed), roundi(_throttle * 100.0), "ON" if _ship.cruising else "off",
		"ON" if _ship.assisted else "OFF", where,
	]
	text += "\n%s\n%s take or put down, click to throw" % [_generator_text(), _key_name(KEY_E)]
	return text + _gun_text() + _turning_text()


# Starts with a line break.
func _gun_text() -> String:
	var text := "\n%s draws the gun" % _key_name(KEY_Q)
	if _gun.drawn:
		var weapon := _gun.weapon()
		text = "\n%s: %d g at %d m/s, recoil %.2f m/s when floating. Click fires, 1 and 2 change, %s puts away" % [
			weapon.name.capitalize(), roundi(weapon.projectile_mass * 1000.0), roundi(weapon.muzzle_speed),
			weapon.recoil_speed(ObjectKind.PLAYER_MASS), _key_name(KEY_Q)]
	var flying := 0
	for shot in _gun.shots:
		if shot.done == 0.0 and shot.projectile.age > 2.0:
			flying += 1
			if flying == 1:
				text += "\nIn flight: %s away at %d m/s" % [_distance_text(shot.projectile.position().length()),
						roundi(shot.projectile.speed())]
	if not _gun.report.is_empty():
		text += "\n" + _gun.report
	return text


func _generator_text() -> String:
	if _ship.generator_on():
		return "Gravity generator ON (%s to switch)" % _key_name(KEY_H)
	return "Gravity generator OFF (%s): you feel %.2f g" % [_key_name(KEY_H), _ship.cabin_weight()]


func _surface_text() -> String:
	var air := "air" if _on_planet.atmosphere_height > 0.0 else "no air"
	var text := "Outside on %s: gravity %.1f m/s2, %s" % [_on_planet.name, _on_planet.surface_gravity, air]
	text += "\n%s %s %s %s walk, Space jump, mouse look, right button zoom, Esc free the mouse" % [
		_key_name(KEY_W), _key_name(KEY_A), _key_name(KEY_S), _key_name(KEY_D)]
	text += "
%s take or put down, click to throw. Things to try are on the rack, to the right of where you came out" % _key_name(KEY_E)
	if _loose.held != null:
		var kind := _loose.held.kind
		text += "
Holding the %s: %s kg, weighs %.1f N here" % [kind.name, String.num(kind.mass, 2).trim_suffix(".0"),
				kind.weight(_on_planet.surface_gravity)]
	if _character.jump_time > 0.0:
		text += "\nLast jump: %.2f m high, %.1f s" % [_character.jump_height, _character.jump_time]
	text += "\nTargets stand behind where you came out, at 25, 50 and 100 m" + _gun_text()
	var away := Vector2(_character.position.x, _character.position.z).length()
	text += "\nShip %d m away" % roundi(away)
	if away > Surface.RANGE - 1.0:
		text += ": as far as you may go"
	return text


# Warns of a turn that will not stop by itself. Starts with a line break.
func _turning_text() -> String:
	var state := _ship.get_state()
	var rate := rad_to_deg(state.turn_speed())
	if _ship.assisted or _ship.cruising or state.drive_active or rate < TURN_SHOWN:
		return ""
	var how := "hold" if _seated else "sit down and hold"
	return "\nTurning %d deg/s: %s %s to stop" % [ceili(rate), how, _key_name(KEY_C)]


# Whether the speeds follow the turning ground of the planet below.
func _frame_text() -> String:
	var state := _ship.get_state()
	var planet := state.nearest_planet(_planets)
	if planet == null:
		return ""
	var share := planet.corotation(state.x, state.y, state.z)
	if share >= 1.0:
		return "'s turning ground"
	if share > 0.0:
		return " (%d%% following its spin)" % ceili(share * 100.0)
	return ""


# What a pilot needs to fly by hand around the planet pulling hardest.
func _gravity_text() -> String:
	var text := "Assist %s" % ("ON" if _ship.assisted else "OFF")
	var data := _ship.get_state().flight_data(_planets)
	if data.is_empty():
		return text
	var planet: Planet = data["planet"]
	text = "%s   %s gravity %.1f m/s2   For orbit: vertical %+d m/s, horizontal %d of %d m/s" % [
		text, planet.name, data["gravity"], roundi(data["vertical"]), roundi(data["horizontal"]),
		roundi(data["orbital"]),
	]
	var state := _ship.get_state()
	var density := planet.air_density(state.x, state.y, state.z)
	if density > 0.0:
		text += "   Air %d%%" % ceili(density * 100.0)
	return text


# Height over the nearest planet, and what a touchdown needs.
func _landing_text() -> String:
	var state := _ship.get_state()
	var planet := state.nearest_planet(_planets)
	if planet == null:
		return ""
	var limits := _ship.get_limits()
	var height := state.height_above(planet, limits)
	var text := "Height above %s %s" % [planet.name, _distance_text(maxf(height, 0.0))]
	if planet.surface_gravity > limits.acceleration and height < planet.radius:
		text += "\n%s pulls harder than the engines: Space cruises away" % planet.name
	if state.landed_on != null:
		text += "   LANDED (Shift to take off)"
	elif height < LANDING_HELP_BELOW:
		text += "   Tilt %d deg   Touchdown: %d m/s down, %d m/s sideways, %d deg tilt at most" % [
			roundi(rad_to_deg(state.tilt(planet))), roundi(limits.touchdown_speed),
			roundi(limits.touchdown_drift), roundi(rad_to_deg(limits.touchdown_tilt)),
		]
	match state.landing_fault:
		Ship.Fault.TOO_FAST:
			text += "\nHard landing: too fast downwards"
		Ship.Fault.SLIDING:
			text += "\nHard landing: too much sideways speed"
		Ship.Fault.TILTED:
			text += "\nNot landed: the ship is tilted too much"
	return text


# Where the ship points, where its path goes, and with assist off what to
# correct to reach orbit. Each line starts with a line break.
func _orbit_text() -> String:
	var state := _ship.get_state()
	var data := state.flight_data(_planets)
	if data.is_empty() or state.landed_on != null:
		return ""
	var planet: Planet = data["planet"]
	var orbit := OrbitGuide.read(state, planet, _ship.get_limits().acceleration)
	if orbit.is_empty():
		return ""
	var pitch := rad_to_deg(orbit["pitch"])
	var bank := rad_to_deg(orbit["bank"])
	var lowest: float = orbit["lowest"]
	var highest: float = orbit["highest"]
	var text := "\nAround %s: nose %+d deg, bank %+d deg   Engine off, path from %s to %s" % [
		planet.name, roundi(pitch), roundi(bank),
		_path_end(lowest, planet),
		"escape" if highest == INF else _path_end(highest, planet),
	]
	# The drive flies the ship, whatever the assist setting, until it has slowed.
	if _ship.cruising or state.drive_active:
		return text
	if _ship.assisted:
		if orbit["in_orbit"]:
			return text + "\nAssist is braking: press %s to keep this orbit" % _key_name(KEY_G)
		return text + "\nFor orbit guidance, press %s (assist off)" % _key_name(KEY_G)
	if orbit["in_orbit"] and (_throttle == 0.0 or orbit["horizontal"] >= orbit["needed"]):
		var cut := "" if _throttle == 0.0 else ": press %s to cut the engine" % _key_name(KEY_X)
		return text + "\nIN ORBIT" + cut
	if highest == INF:
		var danger := "Too fast: leaving %s" % planet.name
		if orbit["vertical"] < 0.0 and lowest <= planet.atmosphere_height:
			danger = "Heading into %s" % planet.name
		return text + "\n%s. Press %s (assist on) to brake" % [danger, _key_name(KEY_G)]
	var to_go: float = orbit["needed"] - orbit["horizontal"]
	var start_altitude := maxf(ORBIT_START_ALTITUDE, planet.atmosphere_height + 2000.0)
	if orbit["too_fast"]:
		return text + "\nThe path dips too low: press %s, climb above %s and try again" % [
			_key_name(KEY_G), _distance_text(start_altitude)]
	if state.height_above(planet, _ship.get_limits()) < 1.0:
		return text + "\nOn the ground: lift off first (Shift)"

	if to_go > 0.0:
		text += "\nORBIT GUIDE   %d m/s of sideways speed to go" % ceili(to_go)
	else:
		text += "\nORBIT GUIDE   keep going until the whole path clears the air"
	if orbit["in_air"]:
		text += "\n  In the air: climb out first, above %s" % _distance_text(planet.atmosphere_height)
	elif planet.altitude(state.x, state.y, state.z) < start_altitude:
		text += "\n  Low: safer to start above %s" % _distance_text(start_altitude)
	# Wings first: S, W, A and D turn the ship about its own axes, so their
	# advice only holds with the wings roughly level.
	var power := "full, ok"
	if _throttle < 1.0:
		power = "%d%%, raise to 100%% (Up arrow)" % roundi(_throttle * 100.0)
	if absf(bank) > BANK_MARGIN:
		var roll := "roll %s %d deg (%s), then %s" % ["right" if bank > 0.0 else "left", roundi(absf(bank)),
				_key_name(KEY_E if bank > 0.0 else KEY_Q), _key_name(KEY_C)]
		if absf(bank) > 170.0:
			roll = "upside down, roll over either way (%s or %s), then %s" % [
				_key_name(KEY_Q), _key_name(KEY_E), _key_name(KEY_C)]
		return text + "\n  Wings: %s\n  Nose and heading: level the wings first\n  Throttle: %s" % [
			roll, power]
	var aim := rad_to_deg(orbit["aim"])
	var error := aim - pitch
	var nose := "ok"
	if absf(error) > PITCH_MARGIN:
		nose = "tap nose %s %d deg (%s), then %s" % ["up" if error > 0.0 else "down", roundi(absf(error)),
				_key_name(KEY_S if error > 0.0 else KEY_W), _key_name(KEY_C)]
	var drift := rad_to_deg(orbit["drift"])
	var heading := "ok"
	if absf(drift) > DRIFT_MARGIN:
		heading = "yaw %s %d deg (%s), then %s" % ["right" if drift > 0.0 else "left", roundi(absf(drift)),
				_key_name(KEY_D if drift > 0.0 else KEY_A), _key_name(KEY_C)]
	if absf(drift) > DRIFT_MARGIN and orbit["eastward"]:
		heading += " to head east, with the spin"
	text += "\n  Wings: level, ok\n  Nose: hold %+d deg, now %+d: %s\n  Heading: %s\n  Throttle: %s" % [
		roundi(aim), roundi(pitch), nose, heading, power]
	return text


# One end of a predicted path. Below the top of the air, drag would change it.
func _path_end(altitude: float, planet: Planet) -> String:
	if altitude <= 0.0:
		return "the ground"
	if altitude < planet.atmosphere_height:
		return "%s (in the air)" % _distance_text(altitude)
	return _distance_text(altitude)


# Tells the player when they can dock, or why not yet.
func _draw_prompt() -> void:
	var state := _ship.get_state()
	_prompt.text = ""
	if _on_planet != null:
		var lines := PackedStringArray()
		var thing := _loose.aimed(_character)
		if _loose.held != null:
			lines.append("Press %s to put down, click to throw" % _key_name(KEY_E)
					if _loose.has_room(_character) else "No room to let go here: step back or turn")
		elif thing != null:
			var verb := "pick up the" if thing is LooseBody else "take a"
			lines.append("Press %s to %s %s" % [_key_name(KEY_E), verb, _loose.kind_of(thing).name])
		if Surface.can_get_in(_character.position.x, _character.position.z):
			lines.append("Press %s to get back in" % _key_name(KEY_F))
		_prompt.text = "
".join(lines)
	elif not _seated:
		var thing := _aboard.aimed(_character)
		if _aboard.held != null:
			_prompt.text = "Press %s to put down, click to throw" % _key_name(KEY_E)
		elif thing != null:
			_prompt.text = "Press %s to pick up the %s" % [_key_name(KEY_E), _aboard.kind_of(thing).name]
		elif _interior.can_sit(_character.position):
			_prompt.text = "Press %s to sit down" % _key_name(KEY_R)
		elif _interior.can_exit(_character.position) and Surface.can_go_out(state):
			_prompt.text = "Press %s to go outside" % _key_name(KEY_F)
	elif _ship.docked_at != null:
		_prompt.text = "Docked at %s. Press %s to undock" % [_ship.docked_at.name, _key_name(KEY_F)]
	else:
		for station in _stations:
			if station.distance(state.x, state.y, state.z) > Station.DOCK_RANGE:
				continue
			if _ship.dockable_station() == station:
				_prompt.text = "Press %s to dock at %s" % [_key_name(KEY_F), station.name]
			else:
				_prompt.text = "Slow below %d m/s to dock at %s" % [int(Station.DOCK_SPEED), station.name]
	var screen := get_viewport().get_visible_rect().size
	_prompt.position = Vector2((screen.x - _prompt.get_minimum_size().x) / 2.0, screen.y * 0.7)


# Name, distance and rough time left, placed over the target.
func _draw_marker(speed: float) -> void:
	var state := _ship.get_state()
	_marker.visible = _planets.size() + _stations.size() > 0 \
			and not (_target < _planets.size() and state.landed_on == _planets[_target])
	if not _marker.visible:
		return
	var target_name: String
	var offset: Vector3
	var remaining: float  # distance to show
	var travel: float     # the same, as an altitude, for the time estimate
	if _target < _planets.size():
		var planet := _planets[_target]
		target_name = planet.name
		offset = _offset_to(planet)
		remaining = planet.altitude(state.x, state.y, state.z)
		travel = remaining
	else:
		var station := _stations[_target - _planets.size()]
		target_name = station.name
		offset = Vector3(station.x - state.x, station.y - state.y, station.z - state.z)
		remaining = station.distance(state.x, state.y, state.z)
		travel = remaining + _ship.min_altitude
	# A time only makes sense when heading roughly at the target, and not while
	# gravity is bending the path.
	var eta := "--"
	var v := state.relative_velocity(_planets)
	var heading := Vector3(v[0], v[1], v[2]).normalized()
	# Above top speed with assist on, the ship is braking: no estimate then.
	var steady: bool = _ship.cruising or (_ship.assisted and speed <= _ship.get_limits().max_speed * 1.001)
	# A target's own movement only matters little in cruise or close to it.
	var moving := _planets[_target] if _target < _planets.size() \
			else _stations[_target - _planets.size()].body
	if moving != null and moving.parent != null:
		steady = steady and (_ship.cruising or state.reference_body(_planets) == moving)
	if _target >= _planets.size() and moving != null and not _ship.cruising:
		steady = steady and moving.corotation(state.x, state.y, state.z) == 0.0
	if speed > 1.0 and steady and heading.dot(offset.normalized()) > 0.95:
		var seconds := ceili(Ship.seconds_to_arrive(travel, speed, _ship.get_limits()))
		eta = "~%d:%02d" % [floori(seconds / 60.0), seconds % 60]
	var details := "%s  %s  %s" % [target_name, _distance_text(remaining), eta]

	var screen := get_viewport().get_visible_rect().size
	var camera := get_viewport().get_camera_3d()
	# Where the target is drawn in the scene.
	var point := _world.basis * (offset.normalized() * ViewMath.drawn_distance(offset.length()))
	if not camera.is_position_behind(point):
		var place := camera.unproject_position(point)
		if Rect2(Vector2.ZERO, screen).has_point(place):
			_marker.text = "+ " + details
			_marker.position = place - Vector2(6.0, _marker.size.y / 2.0)
			return
	# Off screen: say which way to steer, at the bottom of the screen.
	var local := camera.global_basis.inverse() * (point - camera.global_position)
	var hint := "Turn right" if local.x >= 0.0 else "Turn left"
	if absf(local.y) > absf(local.x):
		hint = "Nose up" if local.y >= 0.0 else "Nose down"
	_marker.text = "%s: %s" % [hint, details]
	_marker.position = Vector2(screen.x / 2.0 - 150.0, screen.y - 40.0)


func _distance_text(metres: float) -> String:
	if absf(metres) >= 1.0e9:
		return "%.1f million km" % (metres / 1.0e9)
	if absf(metres) >= 1000.0:
		return "%.1f km" % (metres / 1000.0)
	return "%d m" % roundi(metres)
