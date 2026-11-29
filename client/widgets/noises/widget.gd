extends "res://widgets/host/api_widget.gd"
# Reply sounds of the units, ZK snd_noises.lua: selection, orders and "commander under attack". The sounds come
# from the foreign assets; without them the widget is silent.

signal played(sound: String, volume: float)

const DEFAULT_SELECT_COOLDOWN := 0.3  # the manifest value; ZK takes the engine's double click time instead

var last := {}     # sound name -> seconds when it was last played
var players := {}  # sound name -> AudioStreamPlayer
var clock := func() -> float: return Time.get_ticks_msec() / 1000.0

func start() -> void:
	api.state.selection_changed.connect(_selected)
	api.state.order_sent.connect(_ordered)
	api.state.units_damaged.connect(_damaged)

# The sounds of the first selected unit, {} without one.
func _first() -> Dictionary:
	var ids: Array = api.state.selected
	if ids.is_empty() or api.pictures == null:
		return {}
	return _sounds(api.state.unit(ids[0]).get("defid", ""))

func _sounds(def: String) -> Dictionary:
	return api.pictures.unit_sounds(def, api.state.info(def).get("commander", false))

func _selected() -> void:
	var sounds := _first()
	if sounds.has("select"):
		_play(sounds["select"][0], select_cooldown(), sounds["select"][1] * api.setting("select_volume"))

func select_cooldown() -> float:
	var chosen: float = api.setting("select_cooldown")
	if is_equal_approx(chosen, DEFAULT_SELECT_COOLDOWN) and api.state.double_click_ms >= 0:
		return minf(api.state.double_click_ms / 1000.0, 0.5)
	return chosen

# A construction order sounds at the order volume alone, any other order also at the unit's volume (ZK).
func _ordered(build: bool) -> void:
	var sounds := _first()
	var kind := "build" if build else "ok"
	if sounds.has(kind):
		var volume: float = api.setting("order_volume") * (1.0 if build else sounds[kind][1])
		_play(sounds[kind][0], api.setting("order_cooldown"), volume)

# Only commanders have this sound; it repeats the sooner the less health is left (ZK 20 * health + 2 seconds).
func _damaged(hits: Array) -> void:
	if api.state.spectator or api.pictures == null:
		return
	for hit in hits:
		if hit["damage"] < 1.0:
			continue
		var sounds := _sounds(hit["def"])
		if sounds.has("underattack"):
			_play(sounds["underattack"][0], 20.0 * hit.get("hp", 1.0) + 2.0,
				sounds["underattack"][1] * api.setting("attack_volume"))

# At most once per cooldown and sound name.
func _play(sound: String, cooldown: float, volume: float) -> void:
	var now: float = clock.call()
	if last.has(sound) and now - last[sound] <= cooldown:
		return
	var stream: AudioStream = api.pictures.sound(sound)
	if stream == null:
		return
	last[sound] = now
	if not players.has(sound):
		var player := AudioStreamPlayer.new()
		player.stream = stream
		player.max_polyphony = 4
		add_child(player)
		players[sound] = player
	players[sound].volume_db = linear_to_db(maxf(volume, 0.0001))
	if volume > 0.0:
		players[sound].play()
	played.emit(sound, volume)

func stop() -> void:
	for player in players.values():
		player.stop()
		player.stream = null
