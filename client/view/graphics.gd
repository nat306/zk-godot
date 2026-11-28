extends RefCounted
# Graphics tier of this prototype, "--graphics=low|medium|high|hero" (default high). It is not a quality menu:
# low keeps the procedural ground and no dynamic lights, medium adds the textured ground and a few lights,
# high is meant for play, hero only for still pictures (shots.gd).

const TIERS := ["low", "medium", "high", "hero"]

static var _tier := -1

static func tier() -> int:
	if _tier < 0:
		_tier = TIERS.find("high")
		for a in OS.get_cmdline_user_args():
			if a.begins_with("--graphics="):
				var at := TIERS.find(a.trim_prefix("--graphics="))
				if at >= 0:
					_tier = at
	return _tier

static func pick(low, medium, high, hero):
	return [low, medium, high, hero][tier()]
