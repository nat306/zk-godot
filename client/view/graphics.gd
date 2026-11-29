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

# Memory savings that are off unless asked for, so that their effect on the frame time can be compared on the target
# machine: "--texture-compression=on" (view/texture_pack.gd) and "--shadow-16bit=on" (directional shadow atlas).
# Anything else than "on" is off; the last occurrence counts.
static func switched_on(args: PackedStringArray, name: String) -> bool:
	var on := false
	for a in args:
		if a.begins_with("--%s=" % name):
			on = a == "--%s=on" % name
	return on

static func texture_compression() -> bool:
	return switched_on(OS.get_cmdline_user_args(), "texture-compression")

static func shadow_16bit() -> bool:
	return switched_on(OS.get_cmdline_user_args(), "shadow-16bit")

static func pick(low, medium, high, hero):
	return [low, medium, high, hero][tier()]

# Anti-aliasing on top of the 4x MSAA of project.godot: from "high" on SMAA, which keeps edges and textures sharper
# than FXAA and, unlike TAA, does not smear moving units; hero also renders the 3D picture 1.5 times as wide and
# high and scales it down (2.25 times the pixels).
static func apply(viewport: Viewport, set_shadow_atlas: Callable = RenderingServer.directional_shadow_atlas_set_size) -> void:
	if shadow_16bit():  # off: the settings of project.godot stay untouched
		set_shadow_atlas.call(ProjectSettings.get_setting("rendering/lights_and_shadows/directional_shadow/size"), true)
	if tier() >= 2:
		viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_SMAA
	if tier() == 3:
		viewport.scaling_3d_scale = 1.5
