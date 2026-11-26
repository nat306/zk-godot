extends SceneTree
# Baut Vergleichsbilder (links Zero-K, rechts Godot), nur mit Godot, ohne weitere Pakete:
#   godot --headless --script <Pfad>/nebeneinander.gd -- <zk> <godot> <ausgabe> [--labels=ZERO-K,GODOT]
# <zk> ist der Ordner zkg_aufnahme mit <Ansicht>.json; deren Feld image zeigt auf den Screenshot
# (relativ zum Schreibordner der Engine, dem Elternordner von <zk>). <godot> ist die Ausgabe von --state-shots.

const GAP := 8
const DOT := 6  # Pixel je Schriftpunkt
const FONT := {"A": "01110 10001 10001 11111 10001 10001 10001", "B": "11110 10001 11110 10001 10001 10001 11110",
	"D": "11110 10001 10001 10001 10001 10001 11110", "E": "11111 10000 11110 10000 10000 10000 11111",
	"G": "01111 10000 10000 10111 10001 10001 01110", "K": "10001 10010 11100 10010 10001 10001 10001",
	"O": "01110 10001 10001 10001 10001 10001 01110", "R": "11110 10001 10001 11110 10010 10001 10001",
	"S": "01111 10000 01110 00001 00001 00001 11110", "T": "11111 00100 00100 00100 00100 00100 00100",
	"Z": "11111 00001 00010 00100 01000 10000 11111", "-": "00000 00000 00000 11111 00000 00000 00000"}

func _init() -> void:
	var paths := []
	var labels := ["ZERO-K", "GODOT"]
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--labels="):
			labels = Array(a.substr(9).split(","))
		else:
			paths.append(a)
	if paths.size() != 3 or labels.size() != 2:
		print("Aufruf: -- <zk> <godot> <ausgabe> [--labels=A,B]")
		quit(2)
		return
	var zk: String = paths[0].trim_suffix("/")
	DirAccess.make_dir_recursive_absolute(paths[2])
	var done := 0
	var skipped := 0
	var files: Array = Array(DirAccess.get_files_at(zk)).filter(func(f): return f.ends_with(".json") and f != "ergebnis.json")
	files.sort()
	for file in files:
		var name: String = file.get_basename()
		var data = JSON.parse_string(FileAccess.get_file_as_string(zk.path_join(file)))
		var shot := str(data.get("image", "")) if data is Dictionary else ""
		var left := _load(zk.get_base_dir().path_join(shot)) if shot != "" else null
		var right := _load(str(paths[1]).path_join(name + ".png"))
		if left == null or right == null:
			print("PAAR FEHLT %s: zero-k=%s godot=%s" % [name, left != null, right != null])
			skipped += 1
			continue
		if left.get_size() != right.get_size():
			print("PAAR %s: Groessen verschieden %s / %s, nicht skaliert" % [name, left.get_size(), right.get_size()])
			skipped += 1
			continue
		var w := left.get_width()
		var out := Image.create_empty(w * 2 + GAP, left.get_height(), false, Image.FORMAT_RGB8)
		out.fill(Color(1, 1, 1))
		out.blit_rect(left, Rect2i(Vector2i.ZERO, left.get_size()), Vector2i.ZERO)
		out.blit_rect(right, Rect2i(Vector2i.ZERO, right.get_size()), Vector2i(w + GAP, 0))
		_label(out, labels[0], 0)
		_label(out, labels[1], w + GAP)
		if out.save_png(str(paths[2]).path_join(name + ".png")) == OK:
			done += 1
			print("PAAR %s %dx%d" % [name, out.get_width(), out.get_height()])
	print("VERGLEICH %d gebaut, %d ausgelassen" % [done, skipped])
	quit(0 if done > 0 and skipped == 0 else 1)

static func _load(path: String) -> Image:
	if not FileAccess.file_exists(path):
		return null
	var image := Image.load_from_file(path)
	if image != null:
		image.convert(Image.FORMAT_RGB8)
	return image

static func _label(image: Image, text: String, left: int) -> void:
	image.fill_rect(Rect2i(left, 0, (text.length() * 6 + 3) * DOT, 11 * DOT), Color(0, 0, 0))
	for i in text.length():
		var rows: PackedStringArray = str(FONT.get(text[i], "")).split(" ", false)
		for y in rows.size():
			for x in 5:
				if rows[y][x] == "1":
					image.fill_rect(Rect2i(left + (2 + i * 6 + x) * DOT, (2 + y) * DOT, DOT, DOT), Color(1, 1, 1))
