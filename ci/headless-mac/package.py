"""ZKG-80: package.py <bundle-libraries.py> <Binary> <Zielordner> <libSDL3.dylib>
Kopiert das Binary samt Nicht-System-Bibliotheken. sdl2-compat laedt SDL3 erst zur Laufzeit (dlopen), deshalb
findet bundle-libraries.py es nicht: libSDL3.dylib wird zusaetzlich unveraendert neben libSDL2 gelegt."""
import importlib.util
import shutil
import subprocess
import sys
from pathlib import Path


def otool_lines(flag, path):
    out = subprocess.run(['otool', flag, str(path)], check=True, capture_output=True, text=True).stdout
    return [line for line in out.splitlines() if not line.endswith(':')]


def add_sdl3(lib, sdl3):
    """Nur noetig, wenn die gepackte libSDL2 sdl2-compat ist (sie nennt den Dateinamen, den sie oeffnet)."""
    if not any(b'@loader_path/libSDL3.dylib\0' in path.read_bytes() for path in lib.glob('libSDL2*.dylib')):
        return
    if not sdl3.is_file():
        sys.exit(f'sdl2-compat braucht SDL3, fehlt: {sdl3}')
    target = lib / 'libSDL3.dylib'
    shutil.copyfile(sdl3, target)
    target.chmod(0o700)
    # Unveraendert kopiert, die Signatur bleibt gueltig. Das gilt nur ohne weitere Nicht-System-Abhaengigkeit.
    own = {line.strip() for line in otool_lines('-D', target)}
    needed = [line.strip().split(' (compatibility ')[0] for line in otool_lines('-L', target)]
    foreign = [name for name in needed if name not in own and not name.startswith(('/usr/lib/', '/System/Library/'))]
    if not needed or foreign:
        sys.exit(f'libSDL3: unerwartete Abhaengigkeiten {foreign or "(keine Ausgabe von otool)"}')


def main():
    script, binary, target, sdl3 = map(Path, sys.argv[1:5])
    spec = importlib.util.spec_from_file_location('bundle_libraries', script)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    module.bundle([(binary, target / 'spring-headless')], target / 'lib', 'arm64')
    add_sdl3(target / 'lib', sdl3)


if __name__ == '__main__':
    main()
