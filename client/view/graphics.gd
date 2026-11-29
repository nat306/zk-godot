extends RefCounted
# Graphics tier of this prototype, "--graphics=low|medium|high|hero" (default high). It is not a quality menu:
# low keeps the procedural ground and no dynamic lights, medium adds the textured ground and a few lights,
# high is meant for play, hero is the most expensive one and made for still pictures (shots.gd).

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

# Anti-aliasing on top of the 4x MSAA of project.godot: from "high" on SMAA, which keeps edges and textures sharper
# than FXAA and, unlike TAA, does not smear moving units; hero also renders the 3D picture 1.5 times as wide and
# high and scales it down (2.25 times the pixels).
static func apply(viewport: Viewport) -> void:
	if tier() >= 2:
		viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_SMAA
	if tier() == 3:
		viewport.scaling_3d_scale = 1.5
