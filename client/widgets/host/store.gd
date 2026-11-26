extends RefCounted
# Gemeinsames Laden und Speichern der Nutzerdateien (user://keys.cfg, user://widgets.cfg).

# Datei lesen; fehlt sie, ist das Ergebnis leer. Eine unlesbare Datei wird nach <path>.bad kopiert.
static func read(path: String) -> ConfigFile:
	var file := ConfigFile.new()
	if not FileAccess.file_exists(path):
		return file
	var err := file.load(path)
	if err == OK:
		return file
	DirAccess.copy_absolute(path, path + ".bad")
	push_warning("%s unlesbar (%s), Standard gilt; Kopie: %s.bad" % [path, error_string(err), path])
	return ConfigFile.new()

# Erst daneben schreiben, dann umbenennen: ein Abbruch laesst die alte Datei stehen.
static func write(file: ConfigFile, path: String) -> Error:
	var err := file.save(path + ".tmp")
	if err != OK:
		return err
	return DirAccess.rename_absolute(path + ".tmp", path)
