extends RefCounted
# Retreat zones from "game.havens" (ZK cmd_retreat.lua keeps them as team rules params).

const MAX_ZONES := 64
const MAX_RADIUS := 2000.0

# v: the field as received; teams: id -> {"ally_team", "name"} from hello. Returns, per valid zone,
# {"team", "pos" (Vector3, height 0), "radius", "visibility" ("own", "ally", "enemy"), "name"}.
static func read(v: Variant, teams: Dictionary, my_team: int, my_ally_team: int, map_size: Vector2) -> Array:
	var zones := []
	if not v is Dictionary or not v.get("zones") is Array:
		return zones
	var radius = v.get("radius")
	if not _number(radius) or radius <= 0 or radius > MAX_RADIUS:
		return zones
	for zone in v["zones"].slice(0, MAX_ZONES):
		if not zone is Dictionary or not _number(zone.get("team")) or not zone.get("pos") is Array:
			continue
		var at: Array = zone["pos"]
		if at.size() != 2 or not _number(at[0]) or not _number(at[1]) \
				or at[0] < 0 or at[1] < 0 or at[0] > map_size.x or at[1] > map_size.y:
			continue
		var team := int(zone["team"])
		var known: Dictionary = teams.get(team, {})
		var allied: bool = not known.is_empty() and known["ally_team"] == my_ally_team
		zones.append({"team": team, "pos": Vector3(at[0], 0.0, at[1]), "radius": float(radius),
			"visibility": "own" if team == my_team else "ally" if allied else "enemy",
			"name": known.get("name", "")})
	return zones

# hello.teams as id -> {"ally_team", "name"}; invalid entries are left out.
static func teams(v: Variant) -> Dictionary:
	var result := {}
	if v is Array:
		for team in v.slice(0, 256):
			if team is Dictionary and _number(team.get("id")) and _number(team.get("ally_team")):
				var name = team.get("name")
				result[int(team["id"])] = {"ally_team": int(team["ally_team"]),
					"name": name.left(40) if name is String else ""}
	return result

static func _number(v: Variant) -> bool:
	return (v is int or v is float) and is_finite(v)
