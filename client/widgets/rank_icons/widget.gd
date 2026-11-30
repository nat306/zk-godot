extends "res://widgets/host/api_widget.gd"
# Experience rank above own and allied units (ZK unit_rank_icons.lua): one of six pictures for the ranks 1..10,
# first in the row of icons.

const Pictures := preload("res://widgets/shared/badge_pictures.gd")
const NAME := "rank"
const FILES := ["rank1", "rank2", "rank3", "star", "star", "star", "goldstar", "goldstar", "goldstar",
	"goldeverything"]

var textures := {}  # file name -> picture
var shown := {}     # unit id -> rank passed on: most reported changes do not touch it

func start() -> void:
	api.unit_icons.set_order(NAME, 1)
	api.state.unit_added.connect(update_unit)
	api.state.unit_changed.connect(update_unit)
	api.state.unit_removed.connect(_forget)
	for id in api.state.unit_ids():
		update_unit(id)

func stop() -> void:
	api.unit_icons.clear_name(NAME)
	shown.clear()

func _forget(id: int) -> void:
	shown.erase(id)
	api.unit_icons.set_icon(id, NAME, null)

func update_unit(id: int) -> void:
	var rank: int = api.state.number_of(id, "rank")
	if rank == shown.get(id, -1):
		return
	shown[id] = rank
	api.unit_icons.set_icon(id, NAME, picture(FILES[mini(rank, FILES.size()) - 1]) if rank >= 1 else null)

# The original picture from the foreign assets, else an own drawing.
func picture(file: String) -> Texture2D:
	if not textures.has(file):
		var original: Texture2D = null if api.pictures == null else api.pictures.rank_icon(file)
		textures[file] = original if original != null else Pictures.rank(file)
	return textures[file]
