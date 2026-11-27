extends RefCounted
# Reads game.start (PROTOCOL.md): the start phase before the match as the bridge reports it.

const STAGES := ["choose", "waiting", "starting", "countdown"]
const STATES := ["notready", "missing"]
const MAX_SECONDS := 86400

# {"stage", "countdown" (int, -1 outside "countdown"), "waiting" ([{"name", "state"}])}; empty if invalid.
# Invalid entries of "waiting" are left out.
static func read(value) -> Dictionary:
	if not value is Dictionary or not value.get("stage") is String or not value["stage"] in STAGES:
		return {}
	var countdown := -1
	if value["stage"] == "countdown":
		var seconds = value.get("countdown")
		if not (seconds is float or seconds is int) or seconds != floorf(seconds) or seconds < 0 \
				or seconds > MAX_SECONDS:
			return {}
		countdown = int(seconds)
	var waiting := []
	var list = value.get("waiting")
	if list is Array:
		for entry in list:
			if entry is Dictionary and entry.get("name") is String and entry.get("state") is String \
					and entry["state"] in STATES:
				waiting.append({"name": entry["name"], "state": entry["state"]})
	return {"stage": value["stage"], "countdown": countdown, "waiting": waiting}
