extends RefCounted
# Message "players" (protocol/PROTOCOL.md): one row per player, plus one per team without a player. The bridge
# names in "actions" what is possible with a row; names are foreign text and stay plain data.

const ACTIONS := ["units", "metal", "energy", "invite", "accept", "kick", "leave"]
const STATES := ["", "dead", "waiting", "lagging", "afk"]
const MAX_ROWS := 512
const NAME_LENGTH := 64

# Checked copy of the list; rows with a wrong form are dropped.
static func read(value) -> Array:
	var list := []
	if not value is Array:
		return list
	for entry in value.slice(0, MAX_ROWS):
		if not entry is Dictionary or not ["player", "team", "ally_team"].all(
				func(key): return _whole(entry.get(key))) or not entry.get("name") is String:
			continue
		var actions = entry.get("actions")
		var state = entry.get("state")
		var row := {"player": int(entry["player"]), "team": int(entry["team"]), "ally_team": int(entry["ally_team"]),
			"name": _plain(entry["name"]), "ai": entry.get("ai") == true, "me": entry.get("me") == true,
			"leader": entry.get("leader") == true, "state": state if state is String and state in STATES else "",
			"actions": ACTIONS.filter(func(a): return actions is Array and a in actions)}
		for key in ["ping", "cpu", "invite"]:
			if _whole(entry.get(key)) and entry[key] >= 0:
				row[key] = int(entry[key])
		list.append(row)
	return list

# The row of this player in this team, empty without one.
static func find(rows: Array, team: int, player: int) -> Dictionary:
	for row in rows:
		if row["team"] == team and row["player"] == player:
			return row
	return {}

static func _whole(v) -> bool:
	return (v is int or v is float) and is_finite(v) and v == floorf(v) and absf(v) < 1.0e9

static func _plain(text: String) -> String:
	var out := ""
	for i in mini(text.length(), NAME_LENGTH):
		var c := text.unicode_at(i)
		var hidden: bool = c < 32 or c >= 127 and c < 160 or c >= 0x2028 and c <= 0x202e or c >= 0x2066 and c <= 0x2069
		out += " " if hidden else text[i]
	return out
