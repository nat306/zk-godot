extends RefCounted
# Warnregeln der Wirtschaftsleiste ohne Zeichnung, nach dem Verhalten von gui_chili_economy_panel2.lua
# (Zero-K v1.14.10.3, Werkseinstellungen; Fundstellen in der README).

const WARN_METAL := 0.9      # Warnung: Metall ueber diesem Anteil des Speichers, Saldo positiv
const WARN_ENERGY := 0.1     # Warnung: Energie unter diesem Anteil des Speichers
const FLASH_METAL := 0.9     # Blinken ab diesem Anteil
const FLASH_ENERGY := 0.1    # Blinken bis zu diesem Anteil ...
const FLASH_ENERGY_CAP := 1000.0  # ... und nur unter diesem Vorrat
const MIN_STORAGE := 0.5
const NO_STORAGE := 1.0      # bis hierhin gilt: kein Lager
const STEP := 0.06           # Sekunden je Blinkschritt
const PERIOD := 24

enum {OFF, SLOW, FAST}

# metal/energy: {"current", "storage", "income", "expense", "pull"} aus dem Zustand.
# Ergebnis: warning "", "metal" oder "energy"; blink_* OFF/SLOW/FAST (nur mit Lager); no_*: kein Lager,
# flash_*: dessen Anzeige blinkt.
static func judge(metal: Dictionary, energy: Dictionary) -> Dictionary:
	var m_store := maxf(metal["storage"], MIN_STORAGE)
	var e_store := maxf(energy["storage"], MIN_STORAGE)
	var m_pull := pull(metal)
	var e_pull := pull(energy)
	var m_net: float = metal["income"] - m_pull
	var e_net: float = energy["income"] - e_pull
	var m_held := minf(metal["current"], m_store)
	var e_held := minf(energy["current"], e_store)
	var no_metal := m_store <= NO_STORAGE
	var no_energy := e_store <= NO_STORAGE

	var metal_blink := OFF
	if not no_metal and m_net > 0.0:
		if metal["current"] >= m_store:
			metal_blink = FAST
		elif metal["current"] >= m_store * FLASH_METAL:
			metal_blink = SLOW
	var energy_blink := OFF
	if not no_energy and e_held >= 0.0 and e_held <= e_store * FLASH_ENERGY and e_held < FLASH_ENERGY_CAP:
		energy_blink = FAST if e_net < 0.0 else SLOW

	var metal_warns: bool = m_net > 0.0 and (no_metal or m_held > m_store * WARN_METAL)
	var energy_warns: bool = (energy["income"] < metal["income"] and not metal_warns) if no_energy \
		else e_held < e_store * WARN_ENERGY
	return {"warning": "energy" if energy_warns else ("metal" if metal_warns else ""),
		"blink_metal": metal_blink, "blink_energy": energy_blink,
		"no_metal": no_metal, "no_energy": no_energy,
		"flash_metal": no_metal and metal_warns,
		"flash_energy": no_energy and _energy_is_bottleneck(coverage(metal["income"], m_pull),
			coverage(energy["income"], e_pull))}

# Bedarf je Sekunde; ohne gueltigen Wert zaehlt der Verbrauch.
static func pull(r: Dictionary) -> float:
	var v = r.get("pull")
	return float(v) if (v is float or v is int) and is_finite(v) else float(r["expense"])

# Anteil 0..1 des Bedarfs, den die Einnahmen decken; ohne Bedarf gilt er als gedeckt.
static func coverage(income: float, demand: float) -> float:
	return 1.0 if income >= demand else income / demand

# Linie ohne Energielager: Energie fehlt, waehrend Metall gedeckt ist oder zu einem kleineren Anteil gedeckt ist
# als Energie (so verhaelt sich die Vorlage).
static func _energy_is_bottleneck(metal_share: float, energy_share: float) -> bool:
	return energy_share < 1.0 and (metal_share >= 1.0 or energy_share > metal_share)

# Staerke 0..1 des Blinkens im Schritt index (0..PERIOD-1).
static func glow(status: int, index: int) -> float:
	if status == SLOW:
		var i := index % 12
		return 0.05 + (i if i < 6 else 11 - i) * 0.9 / 5.0
	if status == FAST:
		var i := index % 8
		return 0.2 + (i if i < 4 else 7 - i) * 0.8 / 3.0
	return 0.0

# Staerke der Linie bei "Kein Lager".
static func line_glow(index: int) -> float:
	var i := index % 12
	return (i if i < 6 else 11 - i) * 0.2

# Betrag in der Kurzschreibweise der Vorlage, sign_text steht davor (ausser bei null).
static func amount(value: float, sign_text := "") -> String:
	var v := absf(value)
	if v < 0.05:
		return "0"
	if v < 100.0:
		return sign_text + "%.1f" % v
	if v < 999.5:
		return sign_text + "%.0f" % v
	if v < 10000.0:
		return sign_text + "%.2fk" % (v / 1000.0)
	if v < 100000.0:
		return sign_text + "%.1fk" % (v / 1000.0)
	return sign_text + "%.0fk" % (v / 1000.0)

# Kurzinfo einer Zeile: nur, was der Zustand heute liefert.
static func tooltip(key: String, r: Dictionary) -> String:
	var metal := key == "metal"
	var lines := PackedStringArray(["Metall (eigen)" if metal else "Energie (eigen)",
		"Einkommen: " + amount(r["income"], "+"),
		"Nötig: " + amount(pull(r), "−"),
		("Bauarbeiten: " if metal else "Ausgaben: ") + amount(r["expense"], "−")])
	if maxf(r["storage"], MIN_STORAGE) <= NO_STORAGE:
		lines.append("Kein Lager")
	else:
		lines.append("Gelagert: %d / %d" % [int(minf(r["current"], r["storage"])), int(r["storage"])])
	return "\n".join(lines)
