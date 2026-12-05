# Reads weapons from a JSON file.
extends RefCounted

const Weapon := preload("res://core/weapon.gd")


# Invalid entries are reported and left out.
static func load_file(path: String) -> Array[Weapon]:
	var weapons: Array[Weapon] = []
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Array:
		push_error("%s: expected a JSON list of weapons" % path)
		return weapons
	for entry: Variant in data:
		if not _is_valid(entry):
			push_error("%s: invalid weapon %s" % [path, entry])
			continue
		var weapon := Weapon.new()
		weapon.name = entry["name"]
		weapon.projectile_mass = entry["projectile_mass"]
		weapon.muzzle_speed = entry["muzzle_speed"]
		weapon.drag_area = entry["drag_area"]
		weapon.interval = entry["interval"]
		weapons.append(weapon)
	return weapons


static func _is_valid(entry: Variant) -> bool:
	if not entry is Dictionary or not entry.get("name") is String:
		return false
	for key: String in ["projectile_mass", "muzzle_speed", "drag_area", "interval"]:
		var value: Variant = entry.get(key)
		if not value is float or not is_finite(value) or value < 0.0:
			return false
	return entry["projectile_mass"] > 0.0
