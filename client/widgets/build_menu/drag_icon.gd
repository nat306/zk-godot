extends Control
# Icon and count at the pointer while a queue tile is dragged (ZK api_draw_mouse_build.lua): half transparent, the
# size of the tile, hidden while the pointer is still over the tile it came from.

const Style := preload("res://widgets/shared/style.gd")
const Tile := preload("res://widgets/shared/tile.gd")

var picture: Texture2D = null
var short := ""
var count := 0

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	top_level = true
	z_index = 100
	visible = false

# at: pointer on the screen; tile: the pressed tile (its picture and count).
func follow(tile: Control, at: Vector2) -> void:
	if tile.get("short") == "..." or tile.get_global_rect().has_point(at):
		drop()
		return
	picture = tile.get("picture")
	short = tile.get("short")
	count = tile.get("count")
	size = tile.size
	global_position = at - size / 2.0
	visible = true
	queue_redraw()

func drop() -> void:
	visible = false

func _draw() -> void:
	var all := Rect2(Vector2.ZERO, size)
	Style.box(self, all, Color(Style.TILE_ACTIVE, 0.5), Style.TILE_RADIUS, Color(Style.ACCENT, 0.7))
	if picture != null:
		draw_texture_rect(picture, Tile.fit(picture, all.grow(-2.0)), false, Color(1, 1, 1, 0.55))
	else:
		Style.text(self, Vector2(0, size.y * 0.62), short, int(size.y * 0.28), Style.TEXT,
			HORIZONTAL_ALIGNMENT_CENTER, size.x, true)
	if count > 1:
		var label := str(count)
		var wide := maxf(17.0, Style.text_width(label, 14, true) + 9.0)
		Style.box(self, Rect2(2, 2, wide, 18), Style.ACCENT, 5)
		Style.text(self, Vector2(2, 16.0), label, 14, Color(Style.BADGE, 1.0), HORIZONTAL_ALIGNMENT_CENTER, wide, true)
