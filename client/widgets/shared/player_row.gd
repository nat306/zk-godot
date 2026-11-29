extends Control
# One player: team colour, ally team number, name and state. Names are foreign text and drawn as plain data.

const Style := preload("res://widgets/shared/style.gd")
const Team := preload("res://widgets/shared/team.gd")
const STATE := {"dead": "dead", "waiting": "waiting", "lagging": "lag", "afk": "afk"}
const FONT := 13

var row := {}
var mine := -1  # own ally team
var health := false  # ping and load dots at the right end

func _init(wide: float, high := 24.0) -> void:
	custom_minimum_size = Vector2(wide, high)
	size = custom_minimum_size
	mouse_filter = Control.MOUSE_FILTER_PASS

func show_row(next: Dictionary, own_ally: int) -> void:
	if next == row and own_ally == mine:
		return
	row = next
	mine = own_ally
	var tips: Array = [title()]
	if row["state"] != "":
		tips.append(STATE[row["state"]])
	if row.has("ping"):
		tips.append("Ping %d ms, CPU %d %%" % [row["ping"], row.get("cpu", 0)])
	tooltip_text = "\n".join(tips)
	queue_redraw()

func title() -> String:
	return row["name"] + (" (AI)" if row["ai"] else "")

# 0 good to 1 bad.
static func load_color(part: float) -> Color:
	return Style.GOOD.lerp(Style.ENERGY, clampf(part * 2.0, 0.0, 1.0)).lerp(Style.BAD, clampf(part * 2.0 - 1.0, 0.0, 1.0))

func _draw() -> void:
	if row.is_empty():
		return
	var dead: bool = row["state"] == "dead"
	var visibility := "own" if row["me"] else ("ally" if row["ally_team"] == mine else "enemy")
	var color := Team.color({"visibility": visibility, "team": row["team"]})
	var middle := size.y / 2.0
	Style.text(self, Vector2(0, middle + 4), str(row["ally_team"] + 1), 11,
		Style.ACCENT if row["ally_team"] == mine else Style.BAD, HORIZONTAL_ALIGNMENT_CENTER, 14, true)
	draw_circle(Vector2(23, middle), 4.0, Color(color, 0.35 if dead else 1.0))
	var right := size.x - (26.0 if health else 0.0)
	var note: String = STATE.get(row["state"], "")
	if note != "":
		var wide := Style.text_width(note, 11)
		Style.text(self, Vector2(right - wide, middle + 4), note, 11, Style.DIM if dead else Style.ENERGY)
		right -= wide + 5.0
	draw_string(Style.bold_font() if row["me"] else ThemeDB.fallback_font, Vector2(32, middle + 5), title(),
		HORIZONTAL_ALIGNMENT_LEFT, maxf(1.0, right - 32.0), FONT, Style.DIM if dead else Style.TEXT)
	if health and row.has("ping"):
		draw_circle(Vector2(size.x - 18, middle), 3.5, load_color(row["ping"] / 1000.0))
		draw_circle(Vector2(size.x - 7, middle), 3.5, load_color(row.get("cpu", 0) / 100.0))
